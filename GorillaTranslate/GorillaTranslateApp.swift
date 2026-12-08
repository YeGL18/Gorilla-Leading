import SwiftUI
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // A visit can relaunch us while locked, before SwiftUI creates any foreground view.
        if !UIApplication.shared.isProtectedDataAvailable {
            // Locked background launches must still receive and queue native visits.
            _ = LocationManager.shared
        } else {
            _ = prepareAppStoresIfAvailable()
        }
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        CommunityPushCoordinator.shared.didRegister(deviceToken)
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        CommunityPushCoordinator.shared.didFail()
    }
    // 點通知開 App：必須用 completion-handler 變體並喺主線程完成。
    // async 變體會喺背景 cooperative thread 完成並調用 completion，
    // 令 UIKit 狀態還原（_updateSnapshotAndStateRestoration）喺非主線程觸發斷言而閃退。
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse,
                                           withCompletionHandler completionHandler: @escaping () -> Void) {
        let thread = response.notification.request.content.userInfo["threadId"] as? String
        Task { @MainActor in
            if let thread { CommunityPushCoordinator.shared.route(threadID: thread) }
            completionHandler()
        }
    }

    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
        prepareAppStoresIfAvailable()
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .all
    }

    /// App 在前台時都顯示通知 banner + 播放音效（completion 喺主線程完成）
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification,
                                           withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in completionHandler([.banner, .sound]) }
    }
}

/// Foreground UI and background location launches share the same protected-data gate.
@MainActor
func prepareAppStoresIfAvailable() -> Bool {
    guard UIApplication.shared.isProtectedDataAvailable else { return false }
    LanguageManager.refresh()
    do { try BackupController.transaction.recoverIfNeeded() }
    catch { return false }
    // Never interpret inaccessible preferences as a fresh installation, or start
    // location callbacks that could save empty stores before hydration finishes.
    LanguageManager.migrateLegacyOverride()
    let defaults = UserDefaults.standard
    let onboardingKey = "hasCompletedLeadingOnboarding"
    let bundleID = Bundle.main.bundleIdentifier ?? "com.gorilla.translation"
    let persistedDomain = defaults.persistentDomain(forName: bundleID) ?? [:]
    if persistedDomain[onboardingKey] == nil {
        defaults.set(!persistedDomain.isEmpty, forKey: onboardingKey)
    }
    GorillaColorGroup.applyMonochromeDefaultIfNeeded(defaults)
    DestinationManager.shared.prepare()
    ParkingFloorStore.shared.prepare()
    TripPredictor.shared.prepare()
    LocationManager.shared.prepare()
    return true
}

@main
struct GorillaTranslateApp: App {
    init() {
        UserDefaults.standard.register(defaults: [
            GorillaColorGroup.preferenceKey: GorillaColorGroup.defaultTheme.rawValue,
            "launchAnimationEnabled": false,
            SFXPreferences.launchKey: SFXPreferences.defaultLaunchVersion,
            SFXPreferences.movementKey: SFXPreferences.defaultMovementVersion,
            SFXPreferences.parkingStatusKey: SFXPreferences.defaultParkingStatusVersion,
            SFXPreferences.recognitionKey: SFXPreferences.defaultRecognitionVersion,
            TripReplayStore.enabledKey: false,
            GorillaActivityManager.enabledKey: false,
            LocationManager.backgroundRecordingKey: true,
            "capsuleAnimationStyle": 1,
            "mapTrackingAnimation": 1,
            "kalmanSmoothingEnabled": true,
            "sfxAccelerationEnabled": false,
            "orbCapsule": false,
            "orbExpanded": false,
            "orbParkingMemory": false,
            "orbCanvasDitherEnabled": true
        ])
    }

    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ProtectedStartupView(appDelegate: appDelegate)
                .background(AppHapticObserver().allowsHitTesting(false))
        }
    }
}

private struct ProtectedStartupView: View {
    let appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var ready = false
    @State private var recoveryFailed = false
    @State private var languageCode = "en"

    var body: some View {
        Group {
            if ready {
                GorillaRootView(appDelegate: appDelegate)
                    .environment(\.locale, Locale(identifier: languageCode))
                    .id(languageCode)
            } else {
                if recoveryFailed {
                    ContentUnavailableView {
                        Label("Restore Recovery", systemImage: "externaldrive.badge.exclamationmark")
                    } description: {
                        Text("Your records have not been opened. Retry recovery before using the app.")
                    } actions: { Button("Retry") { prepareIfAvailable() } }
                } else { Color(uiColor: .systemBackground).ignoresSafeArea() }
            }
        }
        .onAppear(perform: prepareIfAvailable)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            prepareIfAvailable()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { prepareIfAvailable() }
        }
    }

    private func prepareIfAvailable() {
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        if ready {
            LanguageManager.refresh()
            languageCode = LanguageManager.languageCode
            return
        }
        guard prepareAppStoresIfAvailable() else { recoveryFailed = true; return }
        languageCode = LanguageManager.languageCode
        ready = true
    }
}

private struct GorillaRootView: View {
    let appDelegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var loginStore = ParkingCommunityStore()
    @State private var showingLaunchLogin = false
    @State private var showingUpdateSummary = false
    @State private var offeredLoginThisActivation = false
    @StateObject private var destinationManager = DestinationManager.shared
    @StateObject private var locationManager = LocationManager.shared
    @StateObject private var parkingFloorStore = ParkingFloorStore.shared
    @ObservedObject private var backupController = BackupController.shared
    @State private var bootstrapped = false
    @State private var showSplash = LaunchAnimationStyle.isEnabled()
    @State private var hasRevealedInitialScreen = !LaunchAnimationStyle.isEnabled()
    @State private var returningFromBackground = false
    @State private var splashDone = false
    @State private var launchStyle = LaunchAnimationStyle.selected()
    @State private var classicLaunchStage = ClassicLaunchIcons.Stage.waiting
    @State private var launchStartedAt: Date?
    @State private var particlePresentation = ParticleLaunchPresentation()
    @State private var particleIsHosted = false
    @State private var forcedOnboardingDismissed = false
    @AppStorage("hasCompletedLeadingOnboarding") private var hasCompletedLeadingOnboarding = false
    @AppStorage("lastSeenUpdateSummary") private var lastSeenUpdateSummary = ""
    @AppStorage("appearanceMode") private var appearanceMode = 0
    private static let release: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }()

    private var forceOnboardingForDebug: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--show-onboarding")
#else
        false
#endif
    }

    private var shouldShowOnboarding: Bool {
        (!hasCompletedLeadingOnboarding || forceOnboardingForDebug) && !forcedOnboardingDismissed
    }

    private var canOfferStartupPresentation: Bool {
        scenePhase == .active && !returningFromBackground && !showSplash && !shouldShowOnboarding
            && !backupController.restoring && !backupController.recoveryRequired
    }

    private var launchUsesDarkPalette: Bool {
        if shouldShowOnboarding { return colorScheme == .dark }
        switch GorillaColorGroup.load() {
        case .darkKnight, .m3Concept, .fMode: return true
        default: break
        }
        if appearanceMode == 1 { return true }
        if appearanceMode == 2 { return false }
        return colorScheme == .dark
    }

    private var launchBackdropBlur: CGFloat {
        guard showSplash, !splashDone, !reduceMotion else { return 0 }
        switch launchStyle {
        case .expansion: return 7
        case .classic: return 30
        case .particles: return 0
        }
    }

    private var debugOnboardingPage: Int {
#if DEBUG
        let prefix = "--onboarding-page="
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else {
            return 0
        }
        return Int(argument.dropFirst(prefix.count)) ?? 0
#else
        return 0
#endif
    }

    var body: some View {
            ZStack {
                Group {
                    if backupController.recoveryRequired {
                        ContentUnavailableView {
                            Label("Restore Recovery", systemImage: "externaldrive.badge.exclamationmark")
                        } description: {
                            Text("Your records have not been opened. Retry recovery before using the app.")
                        } actions: { Button("Retry") { backupController.retryRecovery() } }
                    } else if backupController.restoring {
                        ProgressView("Restoring Backup")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if !shouldShowOnboarding {
                        ContentView()
                            .id(backupController.generation)
                            .environmentObject(destinationManager)
                            .environmentObject(locationManager)
                            .environmentObject(parkingFloorStore)
                            .transition(.opacity)
                    } else {
                        Color(uiColor: .systemGroupedBackground)
                            .ignoresSafeArea()
                    }
                }
                    .blur(radius: launchBackdropBlur)
                    .opacity(launchStyle == .classic && launchBackdropBlur > 0 ? 0.6 : 1)

                if hasRevealedInitialScreen && shouldShowOnboarding {
                    GorillaOnboardingView(initialPage: debugOnboardingPage) {
                        withAnimation(.easeOut(duration: 0.35)) {
                            hasCompletedLeadingOnboarding = true
                            forcedOnboardingDismissed = true
                        }
                    }
                    .environmentObject(locationManager)
                    .transition(.opacity)
                    .zIndex(2)
                }
            }
            .background { ParticleLaunchWindowAnchor(presentation: particlePresentation) }
            .overlayPreferenceValue(TrafficCameraWarningObstacles.self) { obstacles in
                TrafficCameraWarningView(obstacles: obstacles)
            }
            .overlay { TrafficCameraDetailOverlay() }
            .overlay {
                if showSplash && !particleIsHosted {
                    launchOverlay
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .task(id: scenePhase) {
                guard scenePhase == .active, !Task.isCancelled else { return }
                if returningFromBackground {
                    returningFromBackground = false
                    if LaunchAnimationStyle.isEnabled(), LaunchAnimationStyle.selected() == .particles {
                        launchStyle = .particles
                        splashDone = false
                        showSplash = true
                    }
                }
                await playLaunch()
            }
            .sheet(isPresented: $showingLaunchLogin) {
                CommunityLoginView(store: loginStore)
            }
            .sheet(isPresented: $showingUpdateSummary, onDismiss: {
                lastSeenUpdateSummary = Self.release
                offerStartupPresentation()
            }) {
                GorillaUpdateSummary(release: Self.release, changes: GorillaUpdateSummary.changes(for: Self.release))
                    .presentationDetents([.height(300), .large])
                    .presentationDragIndicator(.visible)
                    .presentationContentInteraction(.scrolls)
                    .preferredColorScheme(launchUsesDarkPalette ? .dark : .light)
            }
            .onChange(of: canOfferStartupPresentation, initial: true) { _, ready in
                if ready { offerStartupPresentation() }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    AirportMapPreloader.shared.prepareForForeground()
                    LocationManager.shared.retryRecentVisitNames()
                }
                if phase == .background {
                    returningFromBackground = true
                    offeredLoginThisActivation = false
                    AirportMapPreloader.shared.stopForBackground()
                }
                if phase != .active, launchStartedAt != nil {
                    finishLaunch(animated: false)
                }
            }
            .onDisappear { particlePresentation.dismiss() }
            .alert("Backup & Restore", isPresented: Binding(get: { backupController.restoreMessage != nil },
                set: { if !$0 { backupController.restoreMessage = nil } })) {
                    Button("確定", role: .cancel) { backupController.restoreMessage = nil }
                } message: { Text(backupController.restoreMessage ?? "") }
            .onAppear {
                guard !bootstrapped else { return }
                bootstrapped = true

                let center = UNUserNotificationCenter.current()
                center.delegate = appDelegate

                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    SFXPlayer().playLaunchSound()
                }
            }
    }

    private func offerStartupPresentation() {
        guard canOfferStartupPresentation, !showingLaunchLogin, !showingUpdateSummary else { return }
        if lastSeenUpdateSummary.isEmpty {
            lastSeenUpdateSummary = Self.release
        } else if Self.release.compare(lastSeenUpdateSummary, options: .numeric) == .orderedDescending,
                  !GorillaUpdateSummary.changes(for: Self.release).isEmpty {
            showingUpdateSummary = true
            return
        }
        if !offeredLoginThisActivation {
            offeredLoginThisActivation = true
            // Local credentials remain valid during temporary server outages.
            showingLaunchLogin = !loginStore.api.signedIn
        }
    }

    @ViewBuilder
    private var launchOverlay: some View {
        switch launchStyle {
        case .expansion:
            Color.clear.ignoresSafeArea(.container)
        case .classic:
            ClassicLaunchIcons(stage: classicLaunchStage, reduceMotion: reduceMotion)
                .environment(\.colorScheme, launchUsesDarkPalette ? .dark : .light)
        case .particles:
            ParticleLaunchOverlay(startedAt: launchStartedAt, snapshot: nil,
                                  dark: launchUsesDarkPalette, reduceMotion: reduceMotion)
        }
    }

    private func playLaunch() async {
        guard showSplash, launchStartedAt == nil else { return }
        do {
            if launchStyle == .particles {
                // Let the underlying screen settle before capturing the refraction source.
                try await Task.sleep(for: .milliseconds(60))
                try Task.checkCancellation()
                guard showSplash else { return }
                particleIsHosted = particlePresentation.present(dark: launchUsesDarkPalette,
                    reduceMotion: reduceMotion)
            }
            launchStartedAt = .now
            switch launchStyle {
            case .expansion:
                withAnimation(.easeOut(duration: 0.54)) { splashDone = true }
                try await Task.sleep(for: .seconds(reduceMotion ? 0.05 : 0.72))
            case .classic:
                try await playClassicLaunch()
            case .particles where reduceMotion:
                try await Task.sleep(for: .seconds(ParticleLaunchTiming.reducedDuration))
            case .particles:
                try await Task.sleep(for: .seconds(ParticleLaunchTiming.duration))
            }
            try Task.checkCancellation()
            finishLaunch()
        } catch { }
    }

    private func playClassicLaunch() async throws {
        if reduceMotion {
            try await Task.sleep(for: .seconds(0.42))
            withAnimation(.easeOut(duration: 0.16)) { classicLaunchStage = .fading }
            try await Task.sleep(for: .seconds(0.16))
            return
        }

        try await Task.sleep(for: .seconds(0.4))
        withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { classicLaunchStage = .car }
        let morph = Animation.interpolatingSpring(stiffness: 50, damping: 15)
        for stage in [ClassicLaunchIcons.Stage.arrow, .gorilla] {
            try await Task.sleep(for: .seconds(1.2))
            withAnimation(morph) { classicLaunchStage = stage }
        }
        try await Task.sleep(for: .seconds(1.4))
        withAnimation(.easeOut(duration: 0.8)) {
            classicLaunchStage = .fading
            splashDone = true
        }
        try await Task.sleep(for: .seconds(0.8))
    }

    private func finishLaunch(animated: Bool = true) {
        particlePresentation.dismiss()
        withAnimation(animated ? .easeOut(duration: 0.18) : nil) {
            particleIsHosted = false
            launchStartedAt = nil
            splashDone = true
            showSplash = false
            hasRevealedInitialScreen = true
        }
    }
}

private struct GorillaUpdateNote: Decodable {
    let symbol: String
    let text: String
}

private struct GorillaUpdateSummary: View {
    let release: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    let changes: [GorillaUpdateNote]

    static func changes(for release: String) -> [GorillaUpdateNote] {
        guard let changes = releaseNotes[release],
              changes.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                                  !$0.symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return [] }
        return changes
    }

    private static let releaseNotes: [String: [GorillaUpdateNote]] = {
        guard let url = Bundle.main.url(forResource: "AppUpdateNotes", withExtension: "plist"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? PropertyListDecoder().decode([String: [GorillaUpdateNote]].self, from: data)) ?? [:]
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("今次更新")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("appUpdateSummary")
                Text(release)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 8)
            .modifier(entrance(index: 0))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(changes.indices, id: \.self) { index in
                        let change = changes[index]
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Image(systemName: change.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(LocalizedStringKey(change.text))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 8)
                        .modifier(entrance(index: index + 1))
                        if index != changes.count - 1 { Divider() }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("appUpdateSummaryNotes")

            Button { dismiss() } label: {
                Text("知道喇")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.top, 12)
            .accessibilityIdentifier("dismissAppUpdateSummary")
            .accessibilityAction(.escape) { dismiss() }
            .modifier(entrance(index: changes.count + 1))
        }
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .task {
            guard !reduceMotion else { return }
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            revealed = true
        }
    }

    private func entrance(index: Int) -> UpdateSummaryEntrance {
        UpdateSummaryEntrance(revealed: revealed, reduceMotion: reduceMotion, index: index)
    }

    private struct UpdateSummaryEntrance: ViewModifier {
        let revealed: Bool
        let reduceMotion: Bool
        let index: Int

        func body(content: Content) -> some View {
            let visible = revealed || reduceMotion
            content
                .opacity(visible ? 1 : 0)
                .offset(y: visible ? 0 : 8)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.26).delay(Double(index) * 0.065), value: visible)
        }
    }
}
