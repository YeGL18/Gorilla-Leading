import SwiftUI
import UIKit
import UserNotifications
import Accelerate
import MapKit
import AVFoundation
import CoreImage
import WidgetKit
import Vision

private struct ParkingTimeRepeatControl: UIViewRepresentable {
    var symbol: String
    var iconSize: CGFloat
    var tint: UIColor
    var onStep: () -> Void
    var onFinish: () -> Void

    final class RepeatButton: UIButton {
        var activate: (() -> Void)?
        override func accessibilityActivate() -> Bool { activate?(); return true }
    }

    func makeUIView(context: Context) -> RepeatButton {
        let button = RepeatButton(type: .system)
        button.addTarget(context.coordinator, action: #selector(Coordinator.begin), for: .touchDown)
        button.addTarget(context.coordinator, action: #selector(Coordinator.finish), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        button.activate = { [weak coordinator = context.coordinator] in coordinator?.begin(); coordinator?.finish() }
        return button
    }

    func updateUIView(_ button: RepeatButton, context: Context) {
        context.coordinator.onStep = onStep
        context.coordinator.onFinish = onFinish
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: iconSize, weight: .bold)), for: .normal)
        button.tintColor = tint
        button.isEnabled = context.environment.isEnabled
        button.accessibilityLabel = symbol == "minus" ? String(localized: "減少一分鐘") : String(localized: "增加一分鐘")
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    static func dismantleUIView(_ view: RepeatButton, coordinator: Coordinator) { coordinator.finish() }

    final class Coordinator: NSObject {
        var onStep: (() -> Void)?
        var onFinish: (() -> Void)?
        private var timer: Timer?
        private var startedAt = 0.0
        private var active = false
        @objc func begin() {
            guard !active else { return }
            active = true
            startedAt = ProcessInfo.processInfo.systemUptime
            onStep?()
            schedule(after: 0.45)
        }
        private func schedule(after interval: TimeInterval) {
            let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
                guard let self, self.active else { return }
                self.onStep?()
                self.schedule(after: ParkingEntryClock.repeatInterval(heldFor: ProcessInfo.processInfo.systemUptime - self.startedAt))
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        @objc func finish() {
            timer?.invalidate()
            timer = nil
            guard active else { return }
            active = false
            onFinish?()
        }
    }
}


@available(iOS 27.1, *)
private struct DuoVerticalBarReader: View {
    @Environment(\.toolbarVerticalEdge) private var edge
    @Binding var isVertical: Bool
    @Binding var verticalEdge: HorizontalEdge?

    var body: some View {
        Color.clear
            .onAppear {
                isVertical = edge != nil
                verticalEdge = edge
            }
            .onChange(of: edge) { _, value in
                isVertical = value != nil
                verticalEdge = value
            }
    }
}

private final class WindowBoundsView: UIView {
    var onBoundsChange: ((CGRect) -> Void)?
    private var lastReportedBounds: CGRect = .zero

    override func didMoveToWindow() {
        super.didMoveToWindow()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--duo-landscape-screenshot"), let scene = window?.windowScene {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
                    NSLog("DuoCapture orientation: %@", error.localizedDescription)
                }
            }
        }
        #endif
        reportWindowBounds()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        reportWindowBounds()
    }

    func reportWindowBounds() {
        guard let bounds = window?.bounds, bounds != lastReportedBounds else { return }
        lastReportedBounds = bounds
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.bounds == bounds else { return }
            self.onBoundsChange?(bounds)
        }
    }
}

private struct WindowBoundsReader: UIViewRepresentable {
    @Binding var bounds: CGRect

    func makeUIView(context: Context) -> WindowBoundsView {
        WindowBoundsView(frame: .zero)
    }

    func updateUIView(_ view: WindowBoundsView, context: Context) {
        view.onBoundsChange = { windowBounds in
            if bounds != windowBounds { bounds = windowBounds }
        }
        view.reportWindowBounds()
    }
}

enum GorillaGlassStyle {
    static let blackTintOpacity = 0.55

    static func addressGlass(tint: Color, interactive: Bool = false) -> Glass {
        .regular.tint(tint).interactive(interactive)
    }

    // 玻璃樣式完全跟用戶設定；任何色組模式（包括黑武士／M3 Concept）都可以自由切換深色玻璃／透明。
    static func usesDarkGlass(preferredDark: Bool) -> Bool {
        preferredDark
    }
}

private struct GorillaCapsuleGlass: ViewModifier {
    @AppStorage("capsuleDarkGlassEnabled") private var darkGlassEnabled = true
    @AppStorage("colorGroupMode") private var colorGroupRaw = -1
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    private var usesDarkGlass: Bool {
        GorillaGlassStyle.usesDarkGlass(preferredDark: darkGlassEnabled)
    }

    func body(content: Content) -> some View {
        let fMode = colorGroupRaw == GorillaColorGroup.fMode.rawValue
        content
            .gorillaControlSurface(in: RoundedRectangle(cornerRadius: cornerRadius), fMode: fMode,
                glass: GorillaGlassStyle.addressGlass(tint: colorGroupRaw == GorillaColorGroup.m3Concept.rawValue
                    ? Color(hex: M3ConceptPalette.gray).opacity(0.25) : .clear))
            .foregroundStyle(fMode ? FModePalette.ink : usesDarkGlass
                ? (colorGroupRaw == GorillaColorGroup.m3Concept.rawValue ? Color(hex: M3ConceptPalette.paper) : Color.white)
                : Color.primary)
            .environment(\.colorScheme, fMode || usesDarkGlass ? .dark : colorScheme)
    }
}

struct GorillaMapControlAppearance: ViewModifier {
    var accent: Color? = nil
    @AppStorage("capsuleDarkGlassEnabled") private var darkGlassEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    private var usesDarkGlass: Bool {
        GorillaGlassStyle.usesDarkGlass(preferredDark: darkGlassEnabled)
    }

    @ViewBuilder func body(content: Content) -> some View {
        if let accent {
            content
                .symbolRenderingMode(.palette)
                .foregroundStyle(accent, usesDarkGlass ? Color.white : Color.primary)
                .tint(accent)
                .environment(\.colorScheme, usesDarkGlass ? .dark : colorScheme)
        } else {
            content
                .foregroundStyle(usesDarkGlass ? Color.white : Color.primary)
                .environment(\.colorScheme, usesDarkGlass ? .dark : colorScheme)
        }
    }
}

private struct GorillaTabBarStyle: ViewModifier {
    @AppStorage("capsuleDarkGlassEnabled") private var darkGlassEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    var fMode = false
    private var usesDarkGlass: Bool {
        GorillaGlassStyle.usesDarkGlass(preferredDark: darkGlassEnabled)
    }

    func body(content: Content) -> some View {
        content
            // Style the bar only; its content keeps the app's appearance and accent.
            .toolbarColorScheme(fMode || usesDarkGlass ? .dark : colorScheme, for: .tabBar)
            .toolbarBackground(fMode ? FModePalette.panel
                : usesDarkGlass ? Color.black.opacity(GorillaGlassStyle.blackTintOpacity) : .clear, for: .tabBar)
    }
}

private final class GorillaTabBarAppearanceView: UIView {
    var appearance: UITabBarAppearance?
    var prefersDarkGlass = false
    var stylesDuoToolbar = false
    var controlAccent = UIColor.systemOrange
    private var updateScheduled = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        scheduleUpdate()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scheduleUpdate()
    }

    func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            guard let appearance = self.appearance,
                  let root = self.window?.rootViewController,
                  let tabs = self.tabController(in: root) else { return }
            let tabBar = tabs.tabBar
            // UIAppearance does not update a bar that is already on screen.
            if !tabBar.standardAppearance.isEqual(appearance) {
                tabBar.standardAppearance = appearance
            }
            if tabBar.scrollEdgeAppearance?.isEqual(appearance) != true {
                tabBar.scrollEdgeAppearance = appearance
            }
            if #available(iOS 27.0, *) {
                if tabBar.overrideUserInterfaceStyle != appearance.overrideUserInterfaceStyle {
                    tabBar.overrideUserInterfaceStyle = appearance.overrideUserInterfaceStyle
                }
            }
            let barStyle: UIBarStyle = self.prefersDarkGlass ? .black : .default
            if tabBar.barStyle != barStyle { tabBar.barStyle = barStyle }
            // Duo hosts bottom toolbar items beside its tabs in the system side
            // area. UITabBarAppearance alone never styles those UIToolbars.
            if self.stylesDuoToolbar {
                let toolbarAppearance = UIToolbarAppearance(barAppearance: appearance)
                self.styleToolbars(in: tabs.view, appearance: toolbarAppearance)
            }
        }
    }

    private func styleToolbars(in view: UIView, appearance: UIToolbarAppearance) {
        if let toolbar = view as? UIToolbar {
            if !toolbar.standardAppearance.isEqual(appearance) { toolbar.standardAppearance = appearance }
            if toolbar.compactAppearance?.isEqual(appearance) != true { toolbar.compactAppearance = appearance }
            if toolbar.scrollEdgeAppearance?.isEqual(appearance) != true { toolbar.scrollEdgeAppearance = appearance }
            if toolbar.compactScrollEdgeAppearance?.isEqual(appearance) != true { toolbar.compactScrollEdgeAppearance = appearance }
            let barStyle: UIBarStyle = prefersDarkGlass ? .black : .default
            let style: UIUserInterfaceStyle = prefersDarkGlass ? .dark : .unspecified
            if toolbar.barStyle != barStyle { toolbar.barStyle = barStyle }
            if toolbar.overrideUserInterfaceStyle != style { toolbar.overrideUserInterfaceStyle = style }
            if !toolbar.tintColor.isEqual(controlAccent) { toolbar.tintColor = controlAccent }
        }
        for child in view.subviews { styleToolbars(in: child, appearance: appearance) }
    }

    private func tabController(in controller: UIViewController) -> UITabBarController? {
        if let tab = controller as? UITabBarController { return tab }
        for child in controller.children {
            if let tab = tabController(in: child) { return tab }
        }
        return nil
    }
}

private struct GorillaTabBarAppearanceReader: UIViewRepresentable {
    let appearance: UITabBarAppearance
    var prefersDarkGlass = false
    var stylesDuoToolbar = false
    var controlAccent = UIColor.systemOrange

    func makeUIView(context: Context) -> GorillaTabBarAppearanceView {
        GorillaTabBarAppearanceView(frame: .zero)
    }

    func updateUIView(_ view: GorillaTabBarAppearanceView, context: Context) {
        view.appearance = appearance
        view.prefersDarkGlass = prefersDarkGlass
        view.stylesDuoToolbar = stylesDuoToolbar
        view.controlAccent = controlAccent
        view.scheduleUpdate()
    }
}

private struct DuoHingeStateReader: ViewModifier {
    @Binding var isPartiallyOpen: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                isPartiallyOpen = context.hinge?.status == .partiallyOpen
            }
        } else {
            content
        }
    }
}

private struct ParkingRecognitionToggle: View {
    @Binding var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            enabled.toggle()
        } label: {
            ZStack {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .scaleEffect(enabled ? 1 : 0.82)
                    .rotationEffect(.degrees(enabled ? 0 : -12))
                Capsule()
                    .fill(Color.white)
                    .frame(width: 2, height: 17)
                    .rotationEffect(.degrees(-45))
                    .scaleEffect(enabled ? 0.2 : 1)
                    .opacity(enabled ? 0 : 1)
            }
            .frame(width: 30, height: 30)
            .glassEffect(.regular, in: .circle)
            .opacity(enabled ? 0.95 : 0.5)
            .scaleEffect(enabled ? 1 : 0.94)
            .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.68), value: enabled)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "VLM 車位識別"))
        .accessibilityValue(enabled ? String(localized: "已開啟") : String(localized: "已關閉"))
    }
}

private struct ParkingLotChangePanel: View {
    let stage: Int
    let nearbyLots: [(lot: ParkingLotRecord, distance: Double)]
    let onSelect: (UUID) -> Void
    let onCreate: () -> Void

    var body: some View {
        // 先量度最終尺寸，令彈窗一開始就有足夠空間，避免逐行出現時佈局抖動
        ZStack {
            // 隱形佔位：包含所有可能出現嘅內容，鎖定最終尺寸
            placeholderContent
                .hidden()

            // 實際顯示嘅內容，用 opacity 淡入
            visibleContent
        }
    }

    /// 隱形佔位，包含所有可能嘅行，用嚟鎖定最終高度
    @ViewBuilder
    private var placeholderContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("附近停車場")
                .font(.caption.weight(.semibold))

            if nearbyLots.isEmpty {
                Text("500 米內未有其他停車場")
                    .font(.caption)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(nearbyLots.prefix(3), id: \.lot.id) { candidate in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.lot.name ?? "未命名停車場")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(Int(candidate.distance.rounded())) \(String(localized: "米"))")
                                    .font(.caption2)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                        }
                    }
                }
                .frame(height: 54)
            }

            Label("新增停車場", systemImage: "plus")
                .frame(maxWidth: .infinity)
                .buttonStyle(.glass)
                .controlSize(.small)
        }
    }

    /// 實際顯示嘅內容，用 offset + opacity 上浮淡入
    @ViewBuilder
    private var visibleContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("附近停車場")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .offset(y: stage >= 1 ? 0 : 8)
                .opacity(stage >= 1 ? 1 : 0)

            nearbyLotContent
                .offset(y: stage >= 2 ? 0 : 8)
                .opacity(stage >= 2 ? 1 : 0)

            Button(action: onCreate) {
                Label("新增停車場", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .foregroundStyle(.tint)
            .offset(y: stage >= 3 ? 0 : 8)
            .opacity(stage >= 3 ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.22), value: stage)
    }

    @ViewBuilder
    private var nearbyLotContent: some View {
        if nearbyLots.isEmpty {
            Text("500 米內未有其他停車場")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(nearbyLots, id: \.lot.id) { candidate in
                        Button {
                            onSelect(candidate.lot.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(candidate.lot.name ?? "未命名停車場")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(Int(candidate.distance.rounded())) \(String(localized: "米"))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                        }
                        .buttonStyle(.bordered)
                        .foregroundStyle(.tint)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct ParkingStopConfirmationView: View {
    let onContinue: () -> Void
    let onConfirm: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var submitted = false

    var body: some View {
        VStack(spacing: 12) {
            Text(String(localized: "已泊好車？"))
                .font(.headline)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("parkingStopQuestion")
            HStack(spacing: 12) {
                Button { submitted = true; onContinue() } label: {
                    Text(String(localized: "未泊好"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(.glass)
                .accessibilityIdentifier("continueAltitudeSampling")
                Button { submitted = true; onConfirm() } label: {
                    Label(String(localized: "已泊好"), systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .buttonStyle(.glassProminent)
                .tint(.teal)
                .accessibilityIdentifier("confirmVehicleParked")
            }
        }
        .padding(.horizontal, 20)
        .task(id: scenePhase) {
            guard scenePhase == .active, !submitted else { return }
            do {
                try await Task.sleep(for: .seconds(10))
                try Task.checkCancellation()
                guard !submitted else { return }
                submitted = true
                onConfirm()
            } catch { }
        }
    }
}

struct ParkingPointEditControl: View {
    let canRenameFloor: Bool
    let canReset: Bool
    let onRename: () -> Void
    let onRenameFloor: () -> Void
    let onBoundary: () -> Void
    let onMerge: () -> Void
    let onReset: () -> Void
    @State private var showingOptions = false
    @State private var confirmingReset = false
    @State private var pendingReset = false
    @State private var resetPresentationTask: Task<Void, Never>?

    var body: some View {
        Button {
            confirmingReset = false
            pendingReset = false
            showingOptions = true
        } label: {
            Image(systemName: "pencil")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "編輯地點"))
        .accessibilityIdentifier("parkingPointEdit")
        .popover(isPresented: $showingOptions, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            Group {
            if !confirmingReset {
            VStack(alignment: .leading, spacing: 8) {
                action("地點改名", symbol: "pencil", perform: onRename)
                if canRenameFloor { action("命名此樓層", symbol: "square.3.layers.3d", perform: onRenameFloor) }
                Divider()
                action("調整停車場範圍", symbol: "point.topleft.down.to.point.bottomright.curvepath", perform: onBoundary)
                if canReset {
                    Button {
                        pendingReset = true
                        showingOptions = false
                    } label: {
                        Label("恢復自動圓形範圍", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    }
                }
                action("合併停車場", symbol: "arrow.triangle.merge", perform: onMerge)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .padding(20).frame(width: 280, alignment: .leading)
            } else {
            VStack(spacing: 8) {
                Text("恢復自動圓形範圍").font(.headline).padding(.bottom, 8)
                Button(role: .destructive) {
                    showingOptions = false
                    onReset()
                } label: {
                    Text("恢復").foregroundStyle(.white)
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .background(Color(red: 1, green: 0, blue: 0), in: Capsule())
                }
                .buttonStyle(.plain)
                Button(String(localized: "取消")) { showingOptions = false }
                    .foregroundStyle(.primary).padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("parkingResetConfirmation")
            .multilineTextAlignment(.center)
            .padding(20).frame(width: 220)
            }
            }
            .presentationCompactAdaptation(.popover)
            .onDisappear {
                guard pendingReset else { return }
                // Reopen only after the options popover has actually disappeared.
                resetPresentationTask = Task { @MainActor in
                    do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                    guard pendingReset else { return }
                    pendingReset = false
                    confirmingReset = true
                    showingOptions = true
                }
            }
        }
        .onDisappear {
            resetPresentationTask?.cancel()
            pendingReset = false
        }
    }

    private func action(_ title: LocalizedStringKey, symbol: String, perform: @escaping () -> Void) -> some View {
        Button {
            showingOptions = false
            perform()
        } label: {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
        }
    }
}

private struct AddressCapsuleTapPulse: ViewModifier {
    let trigger: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(1), trigger: trigger) { capsule, scale in
            capsule.scaleEffect(scale)
        } keyframes: { _ in
            SpringKeyframe(1.08, duration: 0.15, spring: Spring(response: 0.20, dampingRatio: 0.60))
            SpringKeyframe(1, duration: 0.38, spring: Spring(response: 0.30, dampingRatio: 0.72))
        }
    }
}

struct AddressCapsuleDragGeometry {
    static let compactHeight: CGFloat = 44
    static let expandedHeight: CGFloat = 182

    static func height(fromExpanded expanded: Bool, upwardDrag: CGFloat) -> CGFloat {
        let requested = (expanded ? expandedHeight : compactHeight) + upwardDrag
        return layoutHeight(for: requested)
            + rubberBand(requested - expandedHeight, limit: 15)
            - rubberBand(compactHeight - requested, limit: compactHeight / 6)
    }

    static func layoutHeight(for height: CGFloat) -> CGFloat {
        min(expandedHeight, max(compactHeight, height))
    }

    private static func rubberBand(_ excess: CGFloat, limit: CGFloat) -> CGFloat {
        // Ease into resistance so the wide, shallow compact face doesn't suddenly pinch.
        let distance = max(0, excess) * 0.30
        return limit * distance / (limit + distance)
    }

    static func expansion(at height: CGFloat) -> CGFloat {
        min(1, max(0, (height - compactHeight) / (expandedHeight - compactHeight)))
    }

    static func commitsSwipe(distance: CGFloat, projected: CGFloat) -> Bool {
        let threshold: CGFloat = 50
        return (distance >= threshold && projected > threshold / 2)
            || (distance >= 20 && projected - distance > 75)
    }
}

struct ParkingPreviewBreathingPhase {
    static let period = 3.0
    static func progress(at elapsed: TimeInterval) -> Double {
        (1 - cos(elapsed * 2 * .pi / period)) / 2
    }
    static func scale(at elapsed: TimeInterval) -> Double { 1.28 + 0.22 * progress(at: elapsed) }
    static func opacity(at elapsed: TimeInterval) -> Double { 0.45 + 0.25 * progress(at: elapsed) }
}

private struct ParkingPreviewBreathingIcon: View {
    let isBreathing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var epoch = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60,
                                paused: !isBreathing || reduceMotion || scenePhase != .active)) { context in
            let elapsed = isBreathing && !reduceMotion ? context.date.timeIntervalSince(epoch) : 0
            ZStack {
                Image(systemName: "viewfinder")
                    .font(.system(size: 36, weight: .light))
                    .scaleEffect(ParkingPreviewBreathingPhase.scale(at: elapsed))
                Image(systemName: "camera")
                    .font(.system(size: 22, weight: .regular))
            }
            .foregroundStyle(.white.opacity(0.6))
            .opacity(ParkingPreviewBreathingPhase.opacity(at: elapsed))
            .frame(width: 76, height: 68)
        }
        .transaction { $0.animation = nil }
        .onChange(of: isBreathing) { _, active in
            if active { epoch = Date() }
        }
    }
}

private struct ParkingFloorCorrectionSheet: View {
    let review: ParkingFloorReview
    let onSave: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var floor: Int

    init(review: ParkingFloorReview, onSave: @escaping (Int) -> Void) {
        self.review = review
        self.onSave = onSave
        _floor = State(initialValue: review.selectedFloor)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker(String(localized: "樓層"), selection: $floor) {
                    ForEach(-10...30, id: \.self) { index in
                        Text(ParkingFloorStore.formatFloor(index, coordinate: review.coordinate)).tag(index)
                    }
                }
                .pickerStyle(.wheel)
            }
            .navigationTitle(String(localized: "修正樓層"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "儲存")) {
                        onSave(floor)
                        dismiss()
                    }
                    .disabled(floor == review.selectedFloor)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct FloorCaptureConfirmationView: View {
    let confirmed: Bool
    let onChange: (Int) -> Void
    let onConfirm: (Bool) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var floor: Int
    @State private var revision = 0
    @State private var countdownProgress: CGFloat = 0
    @State private var countingDown = false
    @State private var interacting = false
    @State private var changed = false
    @State private var submitted = false

    init(initialFloor: Int, confirmed: Bool, onChange: @escaping (Int) -> Void,
         onConfirm: @escaping (Bool) -> Void) {
        _floor = State(initialValue: initialFloor)
        self.confirmed = confirmed
        self.onChange = onChange
        self.onConfirm = onConfirm
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(confirmed ? String(localized: "已鎖定樓層")
                 : changed ? String(localized: "已保存") : String(localized: "估算樓層"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 72)
                .multilineTextAlignment(.center)
            VStack(spacing: -5) {
                floorArrow("chevron.up", delta: 1, label: String(localized: "增加樓層"))
                Text(ParkingFloorStore.formatFloor(floor))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(width: 108, height: 32)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .accessibilityLabel(String(localized: "樓層"))
                    .accessibilityIdentifier("captureFloor")
                    .accessibilityValue(ParkingFloorStore.formatFloor(floor))
                    .accessibilityAdjustableAction { direction in
                        if direction == .increment { changeFloor(by: 1) }
                        if direction == .decrement { changeFloor(by: -1) }
                    }
                floorArrow("chevron.down", delta: -1, label: String(localized: "減少樓層"))
            }
            .frame(height: 110)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 12)
                .onChanged { _ in
                    guard !interacting, !submitted else { return }
                    interacting = true
                    resetCountdown()
                }
                .onEnded { value in
                    interacting = false
                    let steps = Int((-value.translation.height / 30).rounded())
                    changeFloor(by: steps)
                })
            Button {
                submit(manual: true)
            } label: {
                Image(systemName: confirmed ? "checkmark.circle.fill" : "checkmark")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.teal)
                    .frame(width: 44, height: 44)
                    .background(.thinMaterial, in: Circle())
                    .overlay {
                        Circle().trim(from: 0, to: countdownProgress)
                            .stroke(.teal, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .scaleEffect(countingDown && !reduceMotion ? 1.2 : 1)
                    .symbolEffect(.bounce, value: confirmed)
            }
            .buttonStyle(.plain)
            .frame(width: 64, height: 64)
            .accessibilityLabel(String(localized: "確認樓層"))
            .accessibilityIdentifier("confirmCaptureFloor")
            .disabled(submitted || confirmed)
        }
        .task(id: revision) {
            guard scenePhase == .active, !interacting, !submitted, !confirmed else { return }
            do {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { countingDown = true }
                withAnimation(.linear(duration: 2)) { countdownProgress = 1 }
                try await Task.sleep(for: .seconds(2))
                try Task.checkCancellation()
                submit(manual: false)
            } catch { /* User interaction or leaving the foreground cancels the countdown. */ }
        }
        .onChange(of: scenePhase) { _, _ in resetCountdown() }
    }

    private func floorArrow(_ symbol: String, delta: Int, label: String) -> some View {
        Button { changeFloor(by: delta) } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(delta > 0 ? "captureFloorUp" : "captureFloorDown")
        .disabled(submitted || confirmed || (delta > 0 ? floor >= 30 : floor <= -10))
    }

    private func changeFloor(by delta: Int) {
        guard !submitted, !confirmed else { return }
        let next = max(-10, min(30, floor + delta))
        if next != floor {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { floor = next }
            changed = true
            onChange(next)
        }
        resetCountdown()
    }

    private func resetCountdown() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { countdownProgress = 0; countingDown = false }
        revision += 1
    }

    private func submit(manual: Bool) {
        guard !submitted, !confirmed else { return }
        submitted = true
        revision += 1
        onConfirm(manual)
    }
}

private enum DestinationSearchCategory: String, Identifiable {
    case destinations, learned, lots
    var id: String { rawValue }
}

struct DestinationSearchMenuItems: View {
    struct Item: Identifiable {
        let id: String
        let name: String
        let symbol: String
        var color: Color = .accentColor
    }

    let items: [Item]
    let selectedID: String?
    var title: String = ""
    let onSelect: (String) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        VStack(spacing: 0) {
            if !title.isEmpty {
                Text(title).font(.headline).foregroundStyle(.primary)
                    .padding(16)
                Divider()
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { onSelect(item.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol).foregroundStyle(item.color).frame(width: 24)
                                Text(item.name).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                if selectedID == item.id { Image(systemName: "checkmark").foregroundStyle(.primary) }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("destinationSearch-\(item.id)")
                        Divider().padding(.leading, 52)
                    }
                }
            }
            .frame(height: min(CGFloat(items.count) * 49, verticalSizeClass == .compact ? 200 : 420))
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("destinationSearchList")
        }
        .frame(width: 320)
        .presentationCompactAdaptation(.popover)
    }

}

struct ContentView: View {
    private enum CapsuleSwipe: Equatable {
        case resize, hideFloor, ignored
    }
    
    private struct BlurSlideModifier: ViewModifier {
        var blur: CGFloat
        var y: CGFloat
        var scale: CGFloat
        
        func body(content: Content) -> some View {
            content
                .blur(radius: blur)
                .offset(y: y)
                .scaleEffect(scale)
        }
    }

    @State private var animationClock = AnimationClock()
    @State private var timePhaseManager = TimePhaseManager()
    @StateObject private var photoStorage = PhotoStorage()
    @StateObject private var sfxPlayer = SFXPlayer()
    // Keep the connection across tabs without observing physics packets in the root view.
    @State private var acTelemetry = ACTelemetry()
    @AppStorage("acAutoConnectEnabled") private var acAutoConnectEnabled = false
    @AppStorage("acComputerHost") private var acComputerHost = ""
    @ObservedObject private var tripPredictor = TripPredictor.shared
    @EnvironmentObject private var locationManager: LocationManager
    @EnvironmentObject private var destinationManager: DestinationManager
    @EnvironmentObject private var parkingFloorStore: ParkingFloorStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var meterManager = ParkingMeterManager.shared
    @AppStorage(GorillaActivityManager.enabledKey) private var liveActivitiesEnabled = false
    @AppStorage(GorillaLockScreenStyle.preferenceKey) private var liveActivityLockScreenStyle = GorillaLockScreenStyle.defaultStyle
    @AppStorage(LocationManager.backgroundRecordingKey) private var backgroundRecordingEnabled = true
    @State private var meterRouteTarget: ParkingMeter?
    @State private var meterRouteError: String?
    @State private var presentedMeterNotice: MeterNotice?
    @State private var isInForeground = true
    
    @State private var selectedTab: Int = 1
    @State private var showingGorillaPage = false
    @State private var showingParkingCommunity = false
    @State private var settingsSheetVisible = false
    @State private var showVehiclePicker: Bool = false
    @State private var selectedVehicleBrand: String = "BMW"
    @State private var selectedVehicleModel: String = "X5"
    @State private var selectedVehicleColor: Color = .blue
    @State private var hasPlayedEntrance = false
    @State private var hasCompletedInitialStatusHydration = false
    @State private var revealedCount = 0
    @State private var sparklePhase = false
    private enum MapPresentation {
        case orb, standard, satellite

        var next: Self {
            switch self {
            case .orb: return .standard
            case .standard: return .satellite
            case .satellite: return .orb
            }
        }

        var icon: String {
            switch self {
            case .orb: return "map"
            case .standard: return "map.fill"
            case .satellite: return "binoculars.fill"
            }
        }
    }

    @State private var homeMapPresentation: MapPresentation = .orb
    @State private var homeMapExpanded = false
    @State private var compactMapToolbarHidden = false
    @State private var limitsDecorativeRendering = Self.isRenderingConstrained
    private static var isRenderingConstrained: Bool {
        let power = ProcessInfo.processInfo
        return power.isLowPowerModeEnabled || power.thermalState == .serious || power.thermalState == .critical
    }
    private var showsHomeMap: Bool { homeMapPresentation != .orb }
    private var hasHomeMapSideToolbar: Bool { !hkDetailMode && !usesDuoToolbar }
    private var hidesCompactHomeMapToolbar: Bool {
        showsHomeMap && !homeMapExpanded && hasHomeMapSideToolbar && compactMapToolbarHidden
    }
    private var animatesHomeOrbs: Bool {
        !showingTripReplay && (selectedTab == 1 || (selectedTab == 2 && isDuoInnerDisplay))
    }
    private var isParkingCameraVisible: Bool {
        isParkingMemoryExpanded && isCameraActive && !showingExpandedPhotos && animatesHomeOrbs && scenePhase == .active
    }
    private var homeOrbFrameRate: Double {
        if isParkingCameraVisible { return limitsDecorativeRendering ? 20 : 24 }
        if showsHomeMap && animatesHomeOrbs { return limitsDecorativeRendering ? 20 : 30 }
        return limitsDecorativeRendering ? 24 : 60
    }
    private var showSatellite: Bool { homeMapPresentation == .satellite }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var duoBaseSafeTop: CGFloat = 0

    // 指南針 toolbar 項目（顯示地圖時加入 Duo 直立工具列）
    // 注意：必須用 .bottomBar placement（同其他 Duo 工具列掣一致），
    // 用預設 placement 會整出隱形 nav bar、脹大 safe area，令成個版面下移。
    @ToolbarContentBuilder
    private var mapCompassToolbarItem: some ToolbarContent {
        if #available(iOS 27.1, *), usesDuoToolbar, showsHomeMap {
            ToolbarItem(placement: .bottomBar) {
                MapCompassToolbarView(bridge: mapCompassBridge)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("指南針")
            }
            .visibilityPriority(.high)
            .axisBehavior(.verticalPreferred)
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.fixed, placement: .bottomBar)
        }
    }
    @StateObject private var mapCompassBridge = MapCompassBridge()
    @StateObject private var homeMapSession = HomeMapSession()
    @State private var firstMapFlyTrigger = 0
    @State private var routePriorityToken: UUID?
    @State private var routePriorityAnchor: CLLocationCoordinate2D?
    @State private var routeOverlayToken: UUID?
    @State private var routeOverlayAnimationToken: UUID?
    @State private var isRerouting = false
    @State private var lastRerouteRequestAt: Date?
    @State private var offRouteStrikeCount: Int = 0
    @State private var isCapsuleExpanded = true
    @AppStorage("capsuleAnimationStyle") private var capsuleAnimationStyle: Int = 1  // 0 = default, 1 = lift-scale
    @AppStorage("capsuleDarkGlassEnabled") private var capsuleDarkGlassEnabled = true
    private var usesDarkGlass: Bool {
        GorillaGlassStyle.usesDarkGlass(preferredDark: capsuleDarkGlassEnabled)
    }
    @State private var isParkingMemoryExpanded = false
    @State private var etaText: String?
    @State private var isLandscape = false
    @State private var hasDuoVerticalBar = false
    @State private var duoVerticalBarEdge: HorizontalEdge?
    @State private var appWindowBounds: CGRect = .zero
    @State private var duoInnerGeometryDetected = false
    @State private var isDuoPartiallyOpen = false
    private var isDuoInnerDisplay: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            && (horizontalSizeClass == .regular || duoInnerGeometryDetected)
    }

    private var isDuoInnerLandscape: Bool {
        isDuoInnerDisplay && isLandscape
    }

    private var showsGorillaTab: Bool {
        GorillaPageLayout.showsTab(
            isPhone: UIDevice.current.userInterfaceIdiom == .phone,
            windowSize: appWindowBounds.size
        )
    }

    private static func sheetCornerRadius() -> CGFloat {
#if DEBUG
        let r = (UIScreen.main.value(forKey: "displayCornerRadius") as? CGFloat) ?? 55
        return r > 12 ? r - 12 : 12
#else
        // Distribution builds must not query private UIScreen properties.
        return 43
#endif
    }

    private var isDuoSeatedMode: Bool {
        isDuoInnerDisplay && !isLandscape && isDuoPartiallyOpen
    }

    private var isDuoDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .phone && (isDuoInnerDisplay || hasDuoVerticalBar)
    }

    private var usesDuoToolbar: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return false }
        if isDuoInnerDisplay { return isLandscape }
        return hasDuoVerticalBar
    }

    /// 地址膠囊底部間距：普通手機用 Duo 適配前嘅 20（比 -9 高 29pt，直橫屏一致）；
    /// Duo 所有狀態保持原樣唔郁。
    private var capsuleBottomPadding: CGFloat {
        guard isDuoDevice else { return 20 }
        return (isDuoInnerDisplay && !isLandscape) ? 20 : -9
    }

    private var parkingMemoryUsesLandscapeLayout: Bool {
        isLandscape
    }
    @State private var drivingDistanceText: String?
    /// 離目的地距離（米）：米數顯示時用嚟做逐格滾動插值
    @State private var drivingDistanceMeters: Double?
    /// 距離回報時間（外推基準）
    @State private var drivingDistanceUpdatedAt: Date?
    @AppStorage("kalmanSmoothingEnabled") private var kalmanSmoothingEnabled: Bool = true
    @State private var capsuleTapPulse = 0
    @State private var capsuleOnRight: Bool = false
    @GestureState private var isDraggingAddressCapsule = false
    @State private var capsuleSwipe: CapsuleSwipe?
    @State private var capsuleUpwardDrag: CGFloat = 0
    @State private var capsuleTransitionID: UUID?
    private var isResizingAddressCapsule: Bool { capsuleSwipe == .resize }
    @State private var capsuleAppeared = false
    @State private var roseLoopSpeed: Double = 1.0
    @State private var roseOpacity: Double = 1.0
    @State private var roseBlurRadius: Double = 0.0
    @State private var addressRevealProgress: Double = 0.0
    // 地址輪播（POI名稱 ↔ 街道名）
    @State private var showPOIName: Bool = true
    @State private var addressAlternatingTimer: Timer?
    /// 輪播節奏指紋（見 startAddressAlternatingIfNeeded）
    @State private var addressCarouselState: Int = -1
    /// 輪播世代：重起時 +1，令舊嘅延遲切換自動作廢
    @State private var addressCarouselGeneration: Int = 0
    @State private var parkingEntryTime: Date = Date()
    @State private var elapsedDisplayTimer: Timer?
    @State private var parkingTimer: Timer?
    @State private var parkingElapsed: TimeInterval = 0
    @State private var parkingCountdown: Int?
    @State private var departureTimer: Timer?
    @State private var departureElapsedTimer: Timer?
    @State private var capsuleUpdateTimer: Timer?
    @State private var stationaryTimer: Timer?
    @State private var stationaryStartTime: Date?
    @State private var walkingStartTime: Date?
    @State private var cyclingStartTime: Date?
    @State private var stationaryElapsed: TimeInterval = 0
    @State private var showCheckmarkAnimation = false
    @State private var departureTimerID: UUID?
    @State private var departureElapsed: TimeInterval = 0
    @State private var manualDeparted = false
    @State private var parkingDeparted = false
    @State private var hasDeparted = false
    @State private var parkingStartTime: Date = Date()
    @State private var manualParkingStartedAt: Date?
    @State private var manualParkingPointRecorded = false
    @State private var parkingVisitsDismissedThrough: Date?
    @State private var backgroundStatusWorkItem: DispatchWorkItem?
    @State private var lastBackgroundStatusRefresh = Date.distantPast
    @State private var capsuleDuration: TimeInterval = 0
    @State private var lastKnownArrivalDate: Date?
    @State private var timerRunning = false
    @State private var parkingReminderTimer: Timer?
    @State private var parkingReminderAnchor: CLLocationCoordinate2D?
    @State private var lastReminderMinute: Int = -1  // 追蹤上次通知的分鐘數
    @State private var frozenCompactStatus: String? = nil  // 拖動時凍結的緊湊態文字
    @State private var animatingPhotoID: UUID?
    @State private var animatingPhotoImage: UIImage?
    @State private var animatingPhotoPhase: Int = 0  // 0 = full size, 1 = shrunk to thumbnail
    @State private var animatingPhotoOffsetX: CGFloat = 0
    @State private var animatingPhotoOffsetY: CGFloat = 0
    @State private var animatingPhotoRotation: Double = 0
    @State private var isCapturing = false
    @State private var isCameraActive = true
    @State private var cameraInactivityTimer: Timer?
    @State private var cameraFadeOpacity: Double = 0
    @State private var pausedCameraFrame: UIImage?
    @State private var cameraButtonBlurIn: Bool = false  // 拍照按鈕模糊入場動畫
    @State private var viewfinderBreathe: Bool = false   // viewfinder 呼吸動畫
    @State private var showingExpandedPhotos = false
    @State private var selectedPhotoIndex: Int?
    @State private var showDeleteButton = false
    @State private var isCapturePressed = false
    // Photo swipe gesture state
    @State private var photoSwipeOffset: CGFloat = 0
    @State private var photoSwipeIndex: Int? = nil
    @State private var isPhotoSwiping = false
    @State private var isPhotoAnimatingOut = false  // True when animating to bottom after release
    @State private var photoAnimatingOutIndex: Int? = nil  // Tracks which photo should stay at bottom z-index
    @State private var isSwipingPhoto = false        // true during slide-out + return
    @State private var swipePhotoScale: CGFloat = 1  // animated scale during swipe
    // TILT center-lift animation state (per photo index)
    @State private var tiltAngleX: [Int: Double] = [:]
    @State private var tiltAngleY: [Int: Double] = [:]
    // Smoky Dissolve delete animation state
    @State private var deletingPhotoID: UUID? = nil
    @State private var deletingIndex: Int? = nil       // tilt lookup only
    @State private var deletingImage: UIImage? = nil    // snapshot — survives disk/cache eviction
    @State private var deleteBlur: CGFloat = 0
    @State private var deleteOpacity: Double = 1.0
    @State private var deleteOffsetY: CGFloat = 0
    @State private var showingAddDestination = false
    @State private var showingOneTimeDestinationSearch = false
    @State private var pendingOneTimeDestination: Destination?
    @State private var oneTimeDestination: Destination?
    @State private var bestRouteRequestsAlternates = false
    @State private var routeGuidance: RouteGuidanceProgress?
    @State private var routeGuidanceCue: RouteGuidanceCue?
    @State private var routeGuidanceOrigin: RouteGuidanceOrigin?
    @State private var routeGuidanceHeaderBottom: CGFloat = 0
    @State private var routeGuidanceExpanded = false
    @State private var addressSideBeforeNavigation: Bool?
    @State private var addressSideBeforeRouteOverview: Bool?
    @State private var routeGuidanceRoadTask: Task<Void, Never>?
    private var routingDestination: Destination? { oneTimeDestination ?? destinationManager.selectedDestination }
    @State private var showingRoute = false
    @State private var routeArrivalSince: Date?
    @State private var routePolyline: MKPolyline?
    @State private var routeAnimationPolyline: MKPolyline?
    @State private var departureTime: Date?
    @State private var showDepartedLabel = false
    enum MapHeadingMode: Int {
        case north = 0           // 朝北：地圖永遠 north-up
        case follow = 1          // 跟隨：開車時跟隨朝向
        case continuousFollow = 2 // 持續跟隨：任何時候都跟隨手機朝向

        var iconName: String {
            switch self {
            case .north: return "location.north"
            case .follow: return "location.north.fill"
            case .continuousFollow: return "location.fill"
            }
        }

        var label: String {
            switch self {
            case .north: return String(localized: "朝北")
            case .follow: return String(localized: "跟隨")
            case .continuousFollow: return String(localized: "持續跟隨")
            }
        }

        var isActive: Bool {
            self != .north
        }

        var isContinuous: Bool {
            self == .continuousFollow
        }
    }

    @State private var mapHeadingMode: MapHeadingMode = .continuousFollow
    @State private var headingToastText: String?
    @State private var headingToastTimer: Timer?
    @ObservedObject private var markerOverview = MapMarkerOverviewState.shared
    private var hkDetailMode: Bool { markerOverview.mode != .nearby }
    @State private var showingMarkerOverviewChoices = false
    @State private var showingTripReplay = false
    @AppStorage(TripReplayStore.enabledKey) private var tripRecordingEnabled = false
    @State private var stationaryTrackingTrigger = 0
    @State private var northOverrideTrackingToken = 0
    // 緊湊態三格輪播：速度+ETA → 地址 → 狀態 循環
    @State private var compactSlot: CompactSlot = .speed
    @State private var compactSlotTimer: Timer?
    @State private var compactSlotGeneration: Int = 0
    @State private var lastGPSLocation: CLLocation?
    @State private var lastMovementTime: Date?
    private struct PendingVisitDeparture: Equatable {
        let visitID: UUID
        let startedAt: Date
        var lastMovingAt: Date
        var stopped = false
    }
    @State private var pendingVisitDeparture: PendingVisitDeparture?
    private var preDepartureDriving: Bool {
        pendingVisitDeparture?.stopped == false && pendingVisitDeparture?.visitID == locationManager.visits.first?.id
    }
    @State private var timeAdjustText: String?
    @State private var timeAdjustAccumulated: Int = 0
    // OCR Recognition state
    @State private var parkingRecognizedDisplayText: String? = nil
    @State private var pendingParkingRecognitionResults: [ParkingPhotoRecognitionResult] = []
    @State private var parkingOverwrite: ParkingPhotoOverwrite?
    @State private var showParkingOverwriteAlert = false
    @State private var parkingOverwriteIsDismissing = false
    @State private var isRecognizing = false
    // LLM Parking Recognition state
    @State private var llmSpotNumber: String? = nil
    @State private var llmAreaCode: String? = nil
    @State private var llmFloorText: String? = nil
    @State private var hasParkingSpotData: Bool = true  // 默認「泊車記憶」，非純開車時變為「逗留記憶」
    @State private var llmFloorIndex: Int? = nil
    @State private var llmRawResult: String? = nil
    @State private var llmPollTimer: Timer? = nil
    @State private var llmSoundStopTimer: Timer? = nil
    @State private var showLLMActionPrompt = false
    @State private var showNoDestinationAlert = false
    @AppStorage("llm_shortcut_name") private var storedLLMShortcutName = String(localized: "泊車辨識")
    private var llmShortcutName: String {
        let name = storedLLMShortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? String(localized: "泊車辨識") : name
    }
    @State private var parkingInfoDisplayMode: Bool = true
    @State private var parkingInfoSwitchTimer: Timer? = nil
    @State private var showRecognitionLogicAlert = false
    @State private var showSpotEditor = false
    @State private var findCarCard: FindCarCardSnapshot?
    @State private var preparingCarCard = false
    @State private var editSpotNumber: String = ""
    @State private var editAreaCode: String = ""
    @State private var editFloorText: String = ""
    @State private var editSpotNumberInitial: String = ""
    @State private var editAreaCodeInitial: String = ""
    @State private var editFloorTextInitial: String = ""  // 開檔時嘅樓層值：冇郁過就唔好保存樓層
    @State private var parkingPhotoContributions: [UUID: [String: String]] = [:]
    @State private var photoRecognitionStatuses: [UUID: ParkingPhotoRecognitionStatus] = [:]
    @State private var nativePhotoRecognitionTasks: [UUID: Task<Void, Never>] = [:]
    @State private var shortcutPhotoQueue: [UUID] = []
    @State private var shortcutRunID: UUID?
    @State private var shortcutClipboardBaseline = 0
    @State private var shortcutIsPolling = false
    @State private var manualParkingFields: [String: String] = [:]
    private var shortcutPhotoID: UUID? { shortcutPhotoQueue.first }
    @State private var parkingOrbMotion = ParkingOrbMotion()
    // Floor curve popup (auto-detect garage descent)
    @State private var showFloorCurvePopup = false
    @State private var floorCurveHistory: [CGFloat] = []
    @State private var floorCurveHorizontalPositions: [CGFloat] = []
    @State private var floorCurveBaseAltitude: Double = 0
    @State private var floorCurveLocked = false
    @State private var floorCurveLockedFloor: Int = 0
    @State private var floorCurveCaptureID: UUID?
    @State private var floorCurveConfirmed = false
    @State private var floorCurveLastSampleDate: Date?
    @State private var floorCurveGatePassUntil: Date?
    @State private var floorCurveGateTimer: Timer?
    @State private var floorCurveStopConfirmationID: UUID?
    @State private var showCaptureReferenceFloor = false
    @State private var correctingParkingFloorReview: ParkingFloorReview?
    @State private var floorCurveDismissTimer: Timer?
    @State private var floorCurveLockAnimating: Bool = false
    @State private var isFloorCurveInCapsule: Bool = false
    // 光效動畫
    @State private var lightEffectProgress: CGFloat = 0        // 0.0→1.0 光帶位置
    @State private var lightEffectIsFadingOut: Bool = false     // 是否正在自動消失
    @State private var lightEffectFadeProgress: CGFloat = 0    // 消失進度
    @State private var lightEffectDismissWorkItem: DispatchWorkItem?

    /// 光效高斯模糊強度（0→12pt）
    private var lightEffectBlur: CGFloat {
        let p = lightEffectIsFadingOut ? max(0, 1 - lightEffectFadeProgress) : lightEffectProgress
        let eased = p * p * p * (p * (p * 6 - 15) + 10)
        return eased * 12
    }

    /// 光效光學扭曲強度（0→1，純視覺效果，唔影響佈局）
    private var lightEffectDistortionStrength: CGFloat {
        let p = lightEffectIsFadingOut ? max(0, 1 - lightEffectFadeProgress) : lightEffectProgress
        let eased = p * p * p * (p * (p * 6 - 15) + 10)
        return eased
    }
    @State private var drivingETASeconds: TimeInterval?
    @State private var visitStatus: String = "已停留"
    @State private var visitSecondaryStatus: String?
    /// 開車音效：時速 0→5+ 觸發狀態（true = 時速已經回到 0，等緊再加速）
    @State private var speedBelowDrivingTrigger = true
    /// 開車音效冷卻：兩次播放之間至少隔 10 秒（避免塞車頻密起步太嘈）
    @State private var lastEnterDrivingSFXAt: Date = .distantPast
    /// 非開車到達時為 true（步行/跑步/騎行到達），控制 UI 標籤和靈動島狀態
    @State private var isNonAutomotiveArrival: Bool = false
    @State private var selectedParkingPointID: UUID?
    @State private var parkingPointFloorDraft: ParkingPointFloorDraft?
    @State private var parkingRecordsGroup: ParkingRecordGroup?
    @State private var editingParkingBoundary: ParkingLotRecord?
    /// 主地圖繪製停車場範圍模式（nil = 未啟用）：中心指針對位，「加點」逐點新增。
    @State private var destinationSearchCategory: DestinationSearchCategory?
    @State private var boundaryDrawLot: ParkingLotRecord?
    @State private var boundaryDrawVertices: [ParkingBoundaryVertex] = []
    @State private var boundaryDrawUndoHistory: [[ParkingBoundaryVertex]] = []
    @StateObject private var boundaryDrawBridge = BoundaryDrawMapBridge()
    @State private var mergingParkingLot: ParkingLotRecord?
    @State private var changingParkingLotPointID: UUID?
    @State private var parkingLotExpansionStage = 0
    @State private var newParkingLotName = ""
    @State private var showNewParkingLotAlert = false
    @State private var renamingPointName = ""
    @State private var renamingPointFloor: Int?
    @State private var showRenamePointAlert = false
    @State private var airportDirections = DestinationManager()
    @State private var airportRoute: DestinationManager.RouteResult?
    @State private var airportRouteMessage: String?
    @State private var airportRouteToken = UUID()
    @State private var airportGuideStage: AirportDropOffGuide.Stage = .button
    @State private var addressLayoutBeforeAirport: (expanded: Bool, onRight: Bool)?
    @State private var selectedHKLocation: (title: String, coordinate: CLLocationCoordinate2D)?
    @AppStorage("colorSchemeIndex") private var colorSchemeIndex: Int = 0
    @AppStorage("appearanceMode") private var appearanceMode: Int = 0
    @AppStorage("outputAnimationStyle") private var outputAnimationStyle: Int = 0
    @AppStorage("orbMasterEnabled") private var orbMasterEnabled: Bool = true
    @AppStorage("useTimeBasedOrb") private var useTimeBasedOrb: Bool = false
    @AppStorage("orbCapsule") private var orbCapsule: Bool = false
    @AppStorage("orbExpanded") private var orbExpanded: Bool = false
    @AppStorage("orbParkingMemory") private var orbParkingMemory: Bool = false
    @AppStorage("orbBackgroundHome") private var orbBackgroundHome: Bool = true
    @AppStorage("orbBackgroundSpeed") private var orbBackgroundSpeed: Bool = true
    @AppStorage("orbColorPreset") private var orbColorPreset: Int = 0  // 0=金黃, 1=動態橙, 2=#9BF783, 3=#99E695, 4=#97D5AB
    @AppStorage("orbOverlapGlowEnabled") private var orbOverlapGlowEnabled: Bool = true
    @AppStorage("darkKnightMode") private var legacyDarkKnightMode = false
    @AppStorage("colorGroupMode") private var colorGroupRaw = -1
    private var colorGroup: GorillaColorGroup {
        .resolve(raw: colorGroupRaw, legacyDarkKnight: legacyDarkKnightMode, legacyTimeBased: useTimeBasedOrb)
    }
    private var darkKnightMode: Bool { colorGroup.usesSpecialMap }
    private var fMode: Bool { colorGroup == .fMode }
    private var duoControlAccent: Color {
        let speed = acTelemetry.isReceiving ? (acTelemetry.sample?.speed ?? 0) : locationManager.speed
        return Color(hex: colorGroup.dotColorHex(speed: speed, preset: orbColorPreset))
    }
    @AppStorage("mapStyleIndex") private var mapStyleIndex: Int = 0
    @AppStorage("vlmRecognitionEnabled") private var vlmRecognitionEnabled: Bool = true
    @AppStorage("parkingRecognitionMethod") private var parkingRecognitionMethod = ParkingRecognitionMethod.shortcut.rawValue
    @AppStorage("parkingTimerColorHex") private var parkingTimerColorHex: String = "46ADB8"
    @AppStorage("bestRouteColorHex") private var bestRouteColorHex: String = "BCBA1E"

    // Trip Predictor UI state
    @State private var showDemoAnimation = false
    @AppStorage(SpeedUnit.preferenceKey) private var speedUnitRaw = SpeedUnit.kilometresPerHour.rawValue
    private var speedUnit: SpeedUnit { .resolve(speedUnitRaw) }
    @State private var tripConfirmPrediction: PendingTripPrediction? = nil
    @State private var tripPredictionPreview: PendingTripPrediction?
    @State private var tripPredictionUnavailable: String?
    @State private var tripPredictionActionsReady = false
    @State private var tripToastPrediction: PendingTripPrediction? = nil
    @State private var tripToastAutoDismiss: DispatchWorkItem? = nil

    init() {
        let darkGlassEnabled = GorillaGlassStyle.usesDarkGlass(
            preferredDark: UserDefaults.standard.object(forKey: "capsuleDarkGlassEnabled") as? Bool ?? true
        )
        let appearance = Self.tabBarAppearance(darkGlassEnabled: darkGlassEnabled,
            fMode: GorillaColorGroup.load() == .fMode)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        let defaults = UserDefaults(suiteName: "group.com.gorilla.translate") ?? .standard
        let now = Date()
        let observedPreference: (String) -> Date? = { key in
            guard let date = defaults.object(forKey: key) as? Date,
                  NativeVisitEvent.isObserved(date, by: now) else { return nil }
            return date
        }
        _manualParkingStartedAt = State(initialValue: observedPreference("manualParkingStartedAt"))
        _manualParkingPointRecorded = State(initialValue: defaults.bool(forKey: "manualParkingPointRecorded"))
        _parkingVisitsDismissedThrough = State(initialValue: observedPreference("parkingVisitsDismissedThrough"))
        if let savedTime = observedPreference("parkingStartTime") {
            let savedEntry = ParkingEntryClock.restoredEntry(for: savedTime, defaults: defaults)
            let adjustment = ParkingEntryClock.adjustmentMinutes(entry: savedEntry, arrival: savedTime)
            _parkingEntryTime = State(initialValue: savedEntry)
            _timeAdjustAccumulated = State(initialValue: adjustment)
            if adjustment != 0 {
                _timeAdjustText = State(initialValue: String(localized: "已調整") + "\(adjustment)" + String(localized: "分鐘"))
            }
            let departed = defaults.bool(forKey: "hasDeparted")
            let savedManualDeparted = defaults.bool(forKey: "manualDeparted")
            if departed && savedManualDeparted {
                // Restore manually-departed state — parked then left
                _hasDeparted = State(initialValue: true)
                _manualDeparted = State(initialValue: true)
                _timerRunning = State(initialValue: false)
                _parkingStartTime = State(initialValue: savedTime)
                if let savedDepTime = observedPreference("parkingDepartureTime") {
                    _departureTime = State(initialValue: savedDepTime)
                    _departureElapsed = State(initialValue: Date().timeIntervalSince(savedDepTime))
                }
            } else if !departed {
                _parkingStartTime = State(initialValue: savedTime)
                _hasDeparted = State(initialValue: false)
                _capsuleDuration = State(initialValue: Date().timeIntervalSince(savedEntry))
                _parkingElapsed = State(initialValue: Date().timeIntervalSince(savedEntry))
                _timerRunning = State(initialValue: false)
                _lastKnownArrivalDate = State(initialValue: observedPreference("lastKnownArrivalDate"))
                let savedNonAuto = defaults.bool(forKey: "isNonAutomotiveArrival")
                _isNonAutomotiveArrival = State(initialValue: savedNonAuto)
                _visitStatus = State(initialValue: "已泊車")
                // Load persisted parking photo contributions
                var loadedContributions: [UUID: [String: String]] = [:]
                if let data = defaults.data(forKey: "parkingPhotoContributions"),
                   let decoded = try? JSONDecoder().decode([UUID: [String: String]].self, from: data) {
                    loadedContributions = decoded
                }
                _parkingPhotoContributions = State(initialValue: loadedContributions)
                // Merge contributions into display fields
                var mSpot: String? = nil; var mArea: String? = nil; var mFloor: String? = nil; var mFloorIdx: Int? = nil
                for (_, c) in loadedContributions {
                    if let s = c["spot"], mSpot == nil { mSpot = s }
                    if let a = c["area"], mArea == nil { mArea = a }
                    if let f = c["floor"], mFloor == nil { mFloor = f; mFloorIdx = Self.parseFloorIndex(f) }
                }
                let savedEdits = defaults.data(forKey: "parkingRecognitionEdits")
                    .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
                _manualParkingFields = State(initialValue: savedEdits)
                let restoredSpot = savedEdits["spot"] ?? mSpot
                let restoredArea = savedEdits["area"] ?? mArea
                _llmSpotNumber = State(initialValue: restoredSpot?.isEmpty == false ? restoredSpot : nil)
                _llmAreaCode = State(initialValue: restoredArea?.isEmpty == false ? restoredArea : nil)
                _llmFloorText = State(initialValue: mFloor)
                _llmFloorIndex = State(initialValue: mFloorIdx)
                _llmRawResult = State(initialValue: loadedContributions.isEmpty ? nil : "multi-photo")
                _hasParkingSpotData = State(initialValue: !savedNonAuto || restoredSpot?.isEmpty == false ||
                                            restoredArea?.isEmpty == false || mFloor != nil)
            }
        }
    }

    private var resolvedColorScheme: ColorScheme? {
        switch appearanceMode {
        case 1: return .dark
        case 2: return .light
        default: return nil
        }
    }

    private var effectiveColorScheme: ColorScheme {
        if fMode { return .dark }
        switch appearanceMode {
        case 1: return .dark
        case 2: return .light
        default:
            let phase = UITraitCollection.current.userInterfaceStyle
            return phase == .dark ? .dark : .light
        }
    }

    private var mainTabView: some View {
        TabView(selection: Binding(
            get: { selectedTab },
            set: { newTab in
                if selectedTab == 2 && newTab != 2 && isDuoInnerDisplay {
                    // 退出動畫：先收起設置頁再切換 tab
                    withAnimation(.smooth(duration: 0.3)) {
                        settingsSheetVisible = false
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        selectedTab = newTab
                    }
                } else {
                    selectedTab = newTab
                }
            }
        )) {
            NavigationStack {
                SpeedView(
                    acTelemetry: acTelemetry,
                    isSelected: selectedTab == 0,
                    travelState: speedDashboardState,
                    parkingEntry: colorGroup == .fMode && speedDashboardState == .parking && !hasDeparted
                        ? parkingEntryTime : nil,
                    showMap: showsHomeMap,
                    showSatellite: showSatellite,
                    animationClock: animationClock,
                    isDuoDevice: isDuoDevice,
                    isDuoInnerDisplay: isDuoInnerDisplay,
                    isDuoPartiallyOpen: isDuoPartiallyOpen
                )
            }
                .environment(\.colorScheme, effectiveColorScheme)
                .tint(fMode ? FModePalette.orange : .accentColor)
                .tabItem {
                    Label(String(localized: "Speed"), systemImage: "speedometer")
                }
                .tag(0)
                .onAppear {
                    updateTabBarAppearance()
                }
                .onChange(of: colorGroup) { _, newValue in
                    updateTabBarAppearance()
                }

            NavigationStack {
                homeContent
                    .ignoresSafeArea(.keyboard, edges: markerOverview.mode == .airport ? .bottom : [])
                    .environment(\.homeMapContext, HomeMapContext(session: homeMapSession, isActive: selectedTab == 1,
                                                                 suspendsUpdates: showingTripReplay))
                    .background {
                        if #available(iOS 27.1, *) {
                            DuoVerticalBarReader(isVertical: $hasDuoVerticalBar, verticalEdge: $duoVerticalBarEdge)
                        }
                    }
                    .toolbar {
                            mapCompassToolbarItem
                            if usesDuoToolbar {
                                ToolbarItem(placement: .bottomBar) {
                                    Button { showingParkingCommunity = true } label: {
                                        Label("泊車互助", systemImage: "viewfinder")
                                    }
                                    .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                                }
                            }

                        if #available(iOS 27.1, *), usesDuoToolbar {
                            ToolbarItem(placement: .bottomBar) {
                                Button(action: cycleMapPresentation) {
                                    Label("切換地圖模式", systemImage: globeToggleIcon)
                                }
                                .accessibilityIdentifier("homeMapModeSwitch")
                                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                            }
                            .visibilityPriority(.high)
                            .axisBehavior(.verticalPreferred)
                            if #available(iOS 26.0, *) {
                                ToolbarSpacer(.fixed, placement: .bottomBar)
                            }
                            ToolbarItem(placement: .bottomBar) {
                                Button(action: cycleMapHeading) {
                                    Label(mapHeadingMode.label, systemImage: mapHeadingMode.iconName)
                                }
                                .disabled(!showsHomeMap)
                                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                            }
                            .visibilityPriority(.automatic)
                            .axisBehavior(.verticalPreferred)
                            if #available(iOS 26.0, *) {
                                ToolbarSpacer(.fixed, placement: .bottomBar)
                            }
                            ToolbarItem(placement: .bottomBar) {
                                duoSearchMenu
                            }
                            .visibilityPriority(.low)
                            .axisBehavior(.verticalPreferred)
                        } else if #available(iOS 27.0, *), usesDuoToolbar {
                            ToolbarItem(placement: .bottomBar) {
                                Button(action: cycleMapPresentation) {
                                    Label("切換地圖模式", systemImage: globeToggleIcon)
                                }
                                .accessibilityIdentifier("homeMapModeSwitch")
                                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                            }
                            .visibilityPriority(.high)
                            ToolbarItem(placement: .bottomBar) {
                                Button(action: cycleMapHeading) {
                                    Label(mapHeadingMode.label, systemImage: mapHeadingMode.iconName)
                                }
                                .disabled(!showsHomeMap)
                                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                            }
                            .visibilityPriority(.automatic)
                            ToolbarItem(placement: .bottomBar) { duoSearchMenu }
                                .visibilityPriority(.low)
                        }
                    }
                    .toolbar(usesDuoToolbar && !isParkingMemoryExpanded ? .visible : .hidden, for: .bottomBar)
                    .toolbarColorScheme(usesDarkGlass ? .dark : effectiveColorScheme, for: .bottomBar)
                    .toolbarBackground(usesDarkGlass ? Color.black.opacity(GorillaGlassStyle.blackTintOpacity) : .clear, for: .bottomBar)
                    .toolbarBackgroundVisibility(usesDarkGlass ? .visible : .automatic, for: .bottomBar)
            }
            .environment(\.colorScheme, effectiveColorScheme)
            .tint(fMode ? FModePalette.orange : .accentColor)
            .tabItem {
                Label(String(localized: "Home"), systemImage: "house.fill")
            }
            .tag(1)
            .onAppear {
                guard !hasPlayedEntrance else { return }
                hasPlayedEntrance = true
                let style = LaunchAnimationStyle.selected()
                if LaunchAnimationStyle.isEnabled() && !reduceMotion && style != .particles {
                    triggerEntranceEffect()
                    let usesExpansion = style == .expansion
                    DispatchQueue.main.asyncAfter(deadline: .now() + (usesExpansion ? 0.12 : 0.3)) {
                        withAnimation(.easeOut(duration: usesExpansion ? 0.55 : 1.2)) {
                            capsuleAppeared = true
                        }
                    }
                } else {
                    capsuleAppeared = true
                }
            }

            Group {
                        if isDuoInnerDisplay {
                    GeometryReader { geo in
                        let isLandscapeGeo = geo.size.width > geo.size.height
                        let fullW = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
                        let sheetW: CGFloat = isLandscapeGeo ? (fullW / 2 - 12) : (geo.size.width - 24)
                        let cornerR = Self.sheetCornerRadius()
                        ZStack(alignment: .trailing) {
                            homeContent
                                .environment(\.homeMapContext, HomeMapContext(session: homeMapSession, isActive: selectedTab == 2,
                                                                             suspendsUpdates: showingTripReplay))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            // Sheet overlay
                            ZStack(alignment: .trailing) {
                                Color.black.opacity(settingsSheetVisible ? 0.3 : 0)
                                NavigationStack {
                                    SettingsView()
                                }
                                    .frame(width: sheetW)
                                    .frame(maxHeight: .infinity)
                                    .background(.ultraThinMaterial)
                                    .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
                                    .shadow(color: .black.opacity(0.25), radius: 20, x: -6, y: 0)
                                    .padding(.top, 12)
                                    .padding(.bottom, 12)
                                    .padding(.trailing, 12)
                                    .opacity(settingsSheetVisible ? 1 : 0)
                                    .blur(radius: settingsSheetVisible ? 0 : 16)
                                    .offset(x: settingsSheetVisible ? 0 : (isLandscapeGeo ? 80 : 0))
                                    .scaleEffect(settingsSheetVisible ? 1 : 0.92, anchor: isLandscapeGeo ? .trailing : .center)
                            }
                            .ignoresSafeArea()
                        }
                    }
                } else {
                    SettingsView()
                }
            }
                .environment(\.colorScheme, colorGroup == .m3Concept ? .dark : effectiveColorScheme)
                .tint(fMode ? FModePalette.orange : colorGroup == .m3Concept ? Color(hex: M3ConceptPalette.orange) : .accentColor)
                .tabItem {
                    Label(String(localized: "Settings"), systemImage: "gearshape")
                }
                .tag(2)

            if showsGorillaTab {
                NavigationStack {
                    GorillaPageView()
                }
                .environment(\.colorScheme, effectiveColorScheme)
                .tint(.accentColor)
                .tabItem {
                    Label {
                        Text("Gorilla")
                    } icon: {
                        Image(uiImage: GorillaBrand.goldTabIcon)
                            .renderingMode(.original)
                    }
                }
                .tag(3)
            }
        }
        .modifier(GorillaTabBarStyle(fMode: fMode))
        .background {
            GorillaTabBarAppearanceReader(
                appearance: Self.tabBarAppearance(darkGlassEnabled: usesDarkGlass, fMode: fMode,
                    selectedIconColor: isDuoDevice ? UIColor(duoControlAccent) : nil),
                prefersDarkGlass: fMode || usesDarkGlass, stylesDuoToolbar: usesDuoToolbar,
                controlAccent: UIColor(duoControlAccent))
                .allowsHitTesting(false)
        }
        .onChange(of: usesDarkGlass) { _, _ in
            updateTabBarAppearance()
        }
        .onChange(of: speedUnitRaw) { _, _ in
            syncLiveActivity(forceRefresh: true)
        }
    }

    @ViewBuilder private var routeGuidanceOverlay: some View {
        if let cue = routeGuidanceCue, selectedTab == 1, markerOverview.mode != .airport {
            RouteGuidancePresentation(cue: cue, origin: routeGuidanceOrigin, expanded: routeGuidanceExpanded,
                                      onExpand: { setRouteGuidanceExpanded(true) },
                                      onCollapse: { setRouteGuidanceExpanded(false) })
                .onChange(of: routeGuidanceOrigin?.phoneLandscape) { _, phoneLandscape in
                    if routeGuidanceExpanded, let phoneLandscape { adjustAddressForRouteOverview(phoneLandscape: phoneLandscape) }
                }
        }
    }

    private var mainTabWithPresentations: some View {
        mainTabView
        .accessibilityHidden(routeGuidanceExpanded)
        .ignoresSafeArea(.keyboard, edges: markerOverview.mode == .airport ? .bottom : [])
        .background {
            if #available(iOS 27.1, *) {
                DuoVerticalBarReader(isVertical: $hasDuoVerticalBar, verticalEdge: $duoVerticalBarEdge)
            }
            WindowBoundsReader(bounds: $appWindowBounds)
        }
        .preferredColorScheme(resolvedColorScheme)
        .overlay { routeGuidanceOverlay }
        .onChange(of: markerOverview.mode) { _, mode in
            if mode == .airport {
                addressLayoutBeforeAirport = (isCapsuleExpanded, capsuleOnRight)
                settleAddressCapsule(expanded: false)
            } else if let layout = addressLayoutBeforeAirport {
                addressLayoutBeforeAirport = nil
                settleAddressCapsule(expanded: layout.expanded, onRight: layout.onRight)
            }
        }
        .onChange(of: showsGorillaTab) { _, visible in
            if !visible && selectedTab == 3 {
                selectedTab = 1
                showingGorillaPage = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: CommunityPushCoordinator.openThread)) { _ in
            showingParkingCommunity = true
        }
        .onAppear {
            isInForeground = scenePhase == .active
            destinationManager.setRouteUpdatesActive(isInForeground)
            if CommunityPushCoordinator.shared.pendingThreadID != nil { showingParkingCommunity = true }
        }
        .fullScreenCover(isPresented: $showingParkingCommunity) {
            ParkingCommunityView()
                .environment(\.colorScheme, effectiveColorScheme)
        }
        .sheet(isPresented: $showingGorillaPage) {
            NavigationStack {
                GorillaPageView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(role: .close) { showingGorillaPage = false }
                        }
                    }
            }
            .environment(\.colorScheme, effectiveColorScheme)
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == 2 && isDuoInnerDisplay {
                settingsSheetVisible = false
                withAnimation(.smooth(duration: 0.4)) {
                    settingsSheetVisible = true
                }
            }
        }
        .onChange(of: homeOrbFrameRate, initial: true) { _, rate in animationClock.setFrameRate(rate) }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            limitsDecorativeRendering = Self.isRenderingConstrained
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            limitsDecorativeRendering = Self.isRenderingConstrained
        }
        .modifier(DuoHingeStateReader(isPartiallyOpen: $isDuoPartiallyOpen))
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
            meterManager.tick(location: locationManager.lastLocation, speed: locationManager.speed,
                              destination: destinationManager.selectedDestination,
                              canPresentNotices: selectedTab == 1 && selectedParkingPointID == nil
                                && selectedHKLocation == nil && tripConfirmPrediction == nil && tripPredictionPreview == nil
                                && !meterManager.needsVehicleSelection && !meterManager.paymentHelpPresented)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
        .onChange(of: meterManager.notice?.id) { _, _ in
            if let notice = meterManager.notice, case .destination = notice.kind {
                sfxPlayer.playMeterDestinationNotice()
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                presentedMeterNotice = meterManager.notice
            }
        }
        .sheet(isPresented: $meterManager.needsVehicleSelection) { MeterVehiclePicker() }
        .sheet(item: $findCarCard) { FindCarShareView(snapshot: $0) }
        .modifier(MeterPaymentHelp(manager: meterManager))
        .alert("未能取得路線", isPresented: Binding<Bool>(get: { meterRouteError != nil }, set: { if !$0 { meterRouteError = nil } })) {
            Button("確定", role: .cancel) { meterRouteError = nil }
        } message: { Text(meterRouteError ?? "") }
    }

    private var mainTabWithLifecycle: some View {
        mainTabWithPresentations
        .onAppear {
            if LanguageManager.syncSharedLanguage() {
                WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
            }
            meterManager.prepare()
            meterManager.setActive(true)
            if meterManager.isEnabled && meterManager.vehicle == .unset { meterManager.needsVehicleSelection = true }
            UIApplication.shared.isIdleTimerDisabled = true
            DispatchQueue.main.async {
                locationManager.startLocationServicesIfNeeded()
                refreshVisitAndTimersForForeground()
                sfxPlayer.prepare()
                photoStorage.prepare()
                startFloorCurveDetection()
                startCapsuleUpdateTimer()
                refreshElapsedDisplayTimers()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        .onDisappear {
            airportDirections.invalidateRoute()
            elapsedDisplayTimer?.invalidate()
            elapsedDisplayTimer = nil
            cancelParkingImageRecognition()
            acTelemetry.disconnect()
            UIApplication.shared.isIdleTimerDisabled = false
            stopFloorCurveDetection()
            stopCapsuleUpdateTimer()
            backgroundStatusWorkItem?.cancel()
            backgroundStatusWorkItem = nil
            if BackupController.shared.restoring {
                [addressAlternatingTimer, elapsedDisplayTimer, parkingTimer, departureTimer, departureElapsedTimer,
                 stationaryTimer, parkingReminderTimer, cameraInactivityTimer,
                 headingToastTimer, compactSlotTimer, llmPollTimer,
                 llmSoundStopTimer, parkingInfoSwitchTimer, floorCurveGateTimer,
                 floorCurveDismissTimer].forEach { $0?.invalidate() }
                [lightEffectDismissWorkItem, tripToastAutoDismiss,
                 adjustHideWorkItem].forEach { $0?.cancel() }
                meterManager.setActive(false)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            meterManager.setActive(phase == .active)
            isInForeground = (phase == .active)
            destinationManager.setRouteUpdatesActive(isInForeground)
            airportDirections.setRouteUpdatesActive(isInForeground)
            if phase == .active {
                DispatchQueue.main.async {
                    guard isInForeground, scenePhase == .active else { return }
                    backgroundStatusWorkItem?.cancel()
                    backgroundStatusWorkItem = nil
                    if LanguageManager.syncSharedLanguage() {
                        WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
                    }
                    // 重置速度濾波器，避免殘留舊值
                    locationManager.resetSpeedFilter()
                    locationManager.restoreNavigationAccuracy()
                    locationManager.startLocationServicesIfNeeded()
                    refreshVisitAndTimersForForeground()
                    refreshElapsedDisplayTimers()
                    startCapsuleUpdateTimer()
                    startCompactRotation()
                    startAddressAlternatingIfNeeded(force: true)
                    if parkingInfoSwitchTimer == nil { resetParkingInfoSwitchTimer() }
                    // Force the Live Activity to re-render with the latest
                    // widget build — the system keeps the archived render of
                    // the previous build until the next content update.
                    // forceRefresh bumps the render nonce so the payload is
                    // guaranteed to differ from the archived render.
                    syncLiveActivity(forceRefresh: true)
                    // 重新啟動樓層探測（背景回來後 timer 可能已被系統回收）
                    startFloorCurveDetection()
                    if timerRunning && !hasDeparted { startParkingReminderForegroundCheck() }
                    if markerOverview.mode == .airport, let location = locationManager.lastLocation {
                        refreshAirportRoute(from: location, force: true)
                    } else { refreshETA() }
                }
            } else {
                commitParkingPointFloor()
                stopFloorCurveDetection()
                refreshElapsedDisplayTimers()
                stopCompactRotation()
                addressAlternatingTimer?.invalidate()
                addressAlternatingTimer = nil
                addressCarouselGeneration += 1
                parkingInfoSwitchTimer?.invalidate()
                parkingInfoSwitchTimer = nil
                parkingReminderTimer?.invalidate()
                parkingReminderTimer = nil
                routePriorityToken = nil
                routePriorityAnchor = nil
                if !showingRoute { stopBestRoute() }
                isRerouting = false
                stopCapsuleUpdateTimer()
                refreshBackgroundVisitStatus()
            }
        }
        .background { floorCaptureEvents }
        .background {
            if tripRecordingEnabled {
                TripReplayCapture(telemetry: acTelemetry, driving: isDrivingForSpeedDashboard)
            }
        }
        .onChange(of: tripRecordingEnabled) { _, enabled in
            if !enabled { showingTripReplay = false }
        }
        .onChange(of: liveActivitiesEnabled, initial: true) { _, enabled in
            if enabled { syncLiveActivity(forceRefresh: true) }
            else { GorillaActivityManager.shared.end() }
        }
        .onChange(of: liveActivityLockScreenStyle) { _, _ in
            if liveActivitiesEnabled { syncLiveActivity() }
        }
        .onChange(of: backgroundRecordingEnabled) { _, enabled in
            locationManager.applyBackgroundRecordingPreference(requestPermission: enabled)
        }
        .task(id: scenePhase == .active && acAutoConnectEnabled ? acComputerHost : nil) {
            if scenePhase == .active && acAutoConnectEnabled {
                acTelemetry.ensureConnected(host: acComputerHost)
            } else {
                acTelemetry.disconnect()
            }
        }
    }

    private var mainTabWithPrediction: some View {
        mainTabWithLifecycle
        .onChange(of: destinationPredictionTrigger, initial: true) { _, trigger in
            guard let trigger, let source = locationManager.visits.first, source.id == trigger.visitID else { return }
            let startedAt = pendingVisitDeparture.flatMap { $0.visitID == source.id ? $0.startedAt : nil }
            tripPredictor.predictDrivingDeparture(from: source, at: startedAt ?? source.departureDate ?? .now,
                previousVisit: source.isAutomotive ? locationManager.visits.dropFirst().first : nil,
                currentCoordinate: locationManager.mapReferenceLocation?.coordinate,
                presentsPrediction: tripPredictionPreview == nil)
        }
        // MARK: Trip Predictor bindings
        .onChange(of: tripPredictor.pendingConfirm) { (_: PendingTripPrediction?, newValue: PendingTripPrediction?) in
            if let p = newValue {
                tripPredictionActionsReady = false
                tripConfirmPrediction = p
                tripToastPrediction = nil
                sfxPlayer.playDestinationPredict()
            } else {
                tripConfirmPrediction = nil
            }
        }
        .onChange(of: tripPredictor.pendingToast) { (_: PendingTripPrediction?, newValue: PendingTripPrediction?) in
            if let p = newValue {
                tripToastAutoDismiss?.cancel()
                tripToastPrediction = p
                sfxPlayer.playDestinationPredict()
                // auto switch destination 即刻生效
                Task { @MainActor in
                    selectMapDestination(destinationManager.findOrCreateDestination(for: p.predicted))
                }
                // auto dismiss after 2.6s
                let work = DispatchWorkItem { [weak tripPredictor] in
                    if let cur = tripToastPrediction, cur.id == p.id {
                        tripToastPrediction = nil
                        tripPredictor?.pendingToast = nil
                    }
                }
                tripToastAutoDismiss = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.6, execute: work)
            }
        }
        .alert("目的地預測", isPresented: Binding(get: { tripPredictionUnavailable != nil },
                                           set: { if !$0 { tripPredictionUnavailable = nil } })) {
            Button("確定", role: .cancel) { tripPredictionUnavailable = nil }
        } message: {
            Text(tripPredictionUnavailable ?? "")
        }
    }

    var body: some View {
        ZStack {
        mainTabWithPrediction
        .onReceive(NotificationCenter.default.publisher(for: .parkingPhotoCaptured)) { notification in
            if let photo = notification.object as? UIImage {
                guard isParkingMemoryExpanded else { return }
                guard photoStorage.photos.count < PhotoStorage.maxPhotos else { return }
                startCaptureAnimation(photo: photo)
            }
        }
        .onReceive(locationManager.$lastLocation) { location in
            guard locationManager.canRecordTravel, let location else { return }
            ensureManualParkingPoint()
            if scenePhase == .active { timePhaseManager.fetchSunTimes(for: location.coordinate) }
            // 追蹤低速時的 GPS 位置（用於修正泊車位置）
            if (0...80).contains(location.horizontalAccuracy),
               parkingFloorStore.barometer.currentSpeedKmh >= 0,
               parkingFloorStore.barometer.currentSpeedKmh < BarometerSessionManager.captureSpeedThreshold {
                parkingFloorStore.lastStationaryFix = location
            }
            // 有目的地時自動刷新 ETA
            if markerOverview.mode == .airport {
                refreshAirportRoute(from: location)
            } else if scenePhase == .active, routingDestination != nil {
                refreshETA()
            }
            if scenePhase != .active {
                DispatchQueue.main.async {
                    // The first driving fix must bypass the stationary GPS throttle.
                    let startingDrive = manualParkingStartedAt == nil && !isDrivingForSpeedDashboard
                        && drivingFix(at: Date()) != nil
                    refreshBackgroundVisitStatus(force: startingDrive)
                }
            }
        }
        .onReceive(locationManager.$currentMotionActivity) { _ in
            if scenePhase != .active {
                DispatchQueue.main.async { refreshBackgroundVisitStatus() }
            }
        }
        .onReceive(locationManager.$lastLocation) { location in
            guard let location = location else { return }
            guard markerOverview.mode != .airport, showingRoute, let polyline = routePolyline else { return }
            if scenePhase == .active { updateRouteGuidance(from: location) }
            if finishRouteIfArrived(location, polyline: polyline) { return }
            guard scenePhase == .active else { return }
            guard locationManager.speed >= 15 else { return }
            if isRerouting { return }
            if let last = lastRerouteRequestAt, Date().timeIntervalSince(last) < 8 { return }
            let distance = distanceFromRoute(location: location, polyline: polyline)
            if distance > 40 {
                offRouteStrikeCount += 1
            } else {
                offRouteStrikeCount = 0
            }
            if offRouteStrikeCount >= 3 {
                offRouteStrikeCount = 0
                reroute(from: location.coordinate)
            }
        }
        .onReceive(locationManager.$visits) { _ in
            // @Published delivers before the new visit is stored. Reconcile
            // its dates and classification together before sending the widget.
            DispatchQueue.main.async {
                guard locationManager.canRecordTravel, locationManager.hasLoadedVisits,
                      !BackupController.shared.restoring else { return }
                handleVisitUpdates(locationManager.visits)
                if isInForeground {
                    refreshVisitAndTimersForForeground()
                } else {
                    refreshBackgroundVisitStatus()
                }
                if !hasCompletedInitialStatusHydration {
                    hasCompletedInitialStatusHydration = true
                }
            }
        }
        .onChange(of: hasDeparted) { _, _ in
            updateVisitStatus()
            syncLiveActivity()
        }
        .onChange(of: parkingFloorStore.lots) { _, _ in syncLiveActivity() }
        .onChange(of: parkingFloorStore.floorMode) { _, _ in syncLiveActivity() }
        .onChange(of: locationManager.resolvedAddressLocation) { _, _ in
            syncLiveActivity()
        }
        .onChange(of: showingRoute) { _, _ in routeArrivalSince = nil }
        .onChange(of: isNonAutomotiveArrival && !hasParkingSpotData) { _, isStay in
            guard isStay else { return }
            cancelParkingImageRecognition()
        }
        .onChange(of: vlmRecognitionEnabled) { _, enabled in
            if !enabled { cancelParkingImageRecognition() }
        }
        .onChange(of: isParkingMemoryExpanded) { _, expanded in
            if expanded {
                // Bug 2 修復：防禦性檢查，確保狀態穩定後再啟動相機
                isCameraActive = true
                cameraFadeOpacity = 0
                cameraButtonBlurIn = false  // 先重置
                viewfinderBreathe = false   // 先停止呼吸
                resetCameraInactivityTimer()
                // 拍照按鈕模糊入場動畫（延遲確保視圖已穩定）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                        cameraButtonBlurIn = true
                    }
                }
                let activeVisit = locationManager.visits.first.map {
                    $0.departureDate == nil && !ParkingEntryClock.ignoresVisit(arrival: $0.arrivalDate, dismissedThrough: parkingVisitsDismissedThrough)
                } ?? false
                if hasDeparted || (manualParkingStartedAt == nil && !activeVisit) {
                    beginManualParkingMemory()
                } else if !timerRunning {
                    lastKnownArrivalDate = parkingStartTime
                    capsuleDuration = 0
                    parkingElapsed = 0
                    startPersistentTimer()
                }
            } else {
                deactivateCamera()
            }
        }
        .onChange(of: selectedPhotoIndex) { _, newIndex in
            // Hide delete button on deselect — show is handled by tap/drag/dissolve handlers
            if newIndex == nil {
                showDeleteButton = false
            }
        }

        // MARK: - Demo Animation Overlay
        if showDemoAnimation {
            let overlayColor: Color = colorScheme == .dark ? .black : .white
            ZStack {
                overlayColor.opacity(0.85)
                    .ignoresSafeArea()
                LaunchIconDemoView(
                    onFinish: {
                        withAnimation(.easeInOut(duration: 0.5)) {
                            showDemoAnimation = false
                        }
                    }
                )
            }
            .transition(.opacity)
            .zIndex(100)
        }

        Color.clear.frame(width: 0, height: 0)
        .onChange(of: destinationManager.selectedDestination?.id) { _, _ in
            if oneTimeDestination != nil || destinationManager.selectedDestination == nil {
                stopBestRoute()
            } else if showingRoute, let destination = destinationManager.selectedDestination {
                stopBestRoute()
                startBestRoute(to: destination)
            } else if routePriorityToken != nil {
                stopBestRoute()
            }
            resetDestinationETA()
            refreshETA()
            syncLiveActivity()
        }

        } // ZStack
    }

    // MARK: - 地址輪播（POI名稱 ↔ 街道名）
    /// 輪播節奏指紋：只喺呢個值變咗先重起 Timer —— geocode 帶嚟嘅名字更新
    /// 唔可以重置輪播相位，唔係就會永遠輪唔到下一個。
    /// 0 = 停車輪播、1 = 開車輪播、2 = 高速釘死街道名、3 = 得一邊唔輪播。
    private var addressCarouselFingerprint: Int {
        let hasPOI = !locationManager.currentPOIName.isEmpty
        let street = locationManager.currentStreetName
        let canRotate = hasPOI && !street.isEmpty && street != locationManager.currentPOIName
        guard canRotate else { return 3 }
        let speed = locationManager.speed
        return speed >= 60 ? 2 : (speed >= 8 ? 1 : 0)
    }

    /// 啟動／重起 POI↔街道輪播相位。回傳相位有冇重起
    /// （地址格顯示緊時重起咗就要重計「一輪」長度）。
    /// force = 唔理指紋都重起相位：地址格入格時要由循環開頭開始數「一輪」。
    @discardableResult
    private func startAddressAlternatingIfNeeded(force: Bool = false) -> Bool {
        guard isInForeground else { return false }
        let fp = addressCarouselFingerprint
        if !force, fp == addressCarouselState { return false }
        addressCarouselState = fp
        addressCarouselGeneration += 1
        let gen = addressCarouselGeneration
        addressAlternatingTimer?.invalidate()
        addressAlternatingTimer = nil

        // 2 = 高速釘死街道名；3 = 得一邊 —— 兩個都唔輪播
        guard fp <= 1 else {
            showPOIName = false
            return true
        }

        let isDriving = fp == 1
        // 開車（8..<60）：街道名 3 秒 → POI 名 3 秒 → 循環（開場先街道名）
        // 停車（<8）：POI 名 8 秒 → 街道名 3 秒 → 循環（開場先 POI 名）
        showPOIName = !isDriving

        // 一個循環：開車 3+3=6 秒；停車 8+3=11 秒
        let cycle: TimeInterval = isDriving ? 6 : 11
        // 循環入面第二次切換嘅時點：開車 +3 秒；停車 +8 秒
        let secondFlip: TimeInterval = isDriving ? 3 : 8

        addressAlternatingTimer = Timer.scheduledTimer(withTimeInterval: cycle, repeats: true) { _ in
            DispatchQueue.main.async {
                guard self.addressCarouselGeneration == gen else { return }
                // 循環重啟只喺「地址連續顯示」嘅模式需要（展開態／泊車記憶／
                // 樓層曲線／冇輪播）。緊湊態三格輪播入面地址格每格只顯示一輪
                // （入格時 force 重起相位），格長 == 一輪長度，呢個重啟啱啱好
                // 同換格撞正：換去下一格之前會無端端閃一吓 POI（打斷式快閃，
                // 冇完整過渡）。輪播期間跳過循環重啟。
                let addressShownContinuously = self.isCapsuleExpanded
                    || self.isParkingMemoryExpanded
                    || self.isFloorCurveInCapsule
                    || self.compactSlotTimer == nil
                guard addressShownContinuously else { return }
                withAnimation(.easeInOut(duration: 2)) {
                    self.showPOIName = !isDriving
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + secondFlip) {
                    guard self.addressCarouselGeneration == gen else { return }
                    withAnimation(.easeInOut(duration: 2)) {
                        self.showPOIName = isDriving
                    }
                }
            }
        }

        // 第一個切換
        DispatchQueue.main.asyncAfter(deadline: .now() + secondFlip) {
            guard self.addressCarouselGeneration == gen else { return }
            withAnimation(.easeInOut(duration: 2)) {
                self.showPOIName = isDriving
            }
        }
        return true
    }

    /// 當前顯示嘅地址文字（考慮輪播）
    private var displayAddress: String {
        let hasPOI = !locationManager.currentPOIName.isEmpty
        let streetName = locationManager.currentStreetName

        if hasPOI && !streetName.isEmpty && streetName != locationManager.currentPOIName {
            return showPOIName ? locationManager.currentPOIName : streetName
        }
        return locationManager.currentAddress
    }

    private func cycleMapHeading() {
        withAnimation(.easeInOut(duration: 0.2)) {
            switch mapHeadingMode {
            case .north: mapHeadingMode = .follow
            case .follow: mapHeadingMode = .continuousFollow
            case .continuousFollow: mapHeadingMode = .north
            }
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            headingToastText = mapHeadingMode.label
        }
        headingToastTimer?.invalidate()
        headingToastTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { _ in
            withAnimation(.easeOut(duration: 0.35)) { headingToastText = nil }
        }
    }

    private func cycleMapPresentation() {
        if markerOverview.mode == .airport, homeMapPresentation.next == .orb { dismissAirportGuide() }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            homeMapPresentation = homeMapPresentation.next
            if homeMapPresentation != .satellite { homeMapExpanded = false }
            if !showsHomeMap { compactMapToolbarHidden = false }
        }
    }

    private func showInteractiveHomeMap() {
        guard !homeMapExpanded || !showsHomeMap else { return }
        withAnimation(reduceMotion ? nil : HomeMapSurfaceMotion.settle) {
            if !showsHomeMap { homeMapPresentation = .standard }
            homeMapExpanded = true
        }
    }

    private func selectMapDestination(_ destination: Destination) {
        if oneTimeDestination != nil { stopBestRoute() }
        destinationManager.selectDestination(destination)
        if isCapsuleExpanded { refreshETA() }
    }

    private func toggleBestRoute() {
        guard !isFloorCurveInCapsule else { return }
        if showingRoute || routePriorityToken != nil {
            stopBestRoute()
            refreshETA()
        } else if let destination = routingDestination {
            startBestRoute(to: destination)
        } else {
            showNoDestinationAlert = true
        }
    }

    private enum BestRouteSource {
        case saved, search
        case mapMarker(meter: ParkingMeter? = nil, requestsAlternateRoutes: Bool = false)
    }

    private func startBestRoute(to destination: Destination, source: BestRouteSource = .saved) {
        guard scenePhase == .active else { return }
        guard let origin = locationManager.lastLocation,
              (0...100).contains(origin.horizontalAccuracy),
              abs(origin.timestamp.timeIntervalSinceNow) <= 30 else {
            meterRouteError = String(localized: "尚未取得目前位置")
            return
        }
        if markerOverview.mode == .airport { dismissAirportGuide() }
        stopBestRoute()
        switch source {
        case .saved:
            break
        case .search:
            oneTimeDestination = destination
            resetDestinationETA()
        case let .mapMarker(meter, requestsAlternateRoutes):
            oneTimeDestination = destination
            meterRouteTarget = meter
            bestRouteRequestsAlternates = requestsAlternateRoutes
            resetDestinationETA()
            showInteractiveHomeMap()
        }
        let token = UUID()
        routePriorityToken = token
        routePriorityAnchor = origin.coordinate
        if !showsHomeMap { showInteractiveHomeMap() }
        destinationManager.requestRoute(from: origin.coordinate, to: destination.coordinate, force: true,
                                        requestsAlternateRoutes: bestRouteRequestsAlternates) { result in
            guard scenePhase == .active, routePriorityToken == token, routingDestination?.id == destination.id else { return }
            guard let result else {
                stopBestRoute()
                meterRouteError = String(localized: "暫時找不到可行駕駛路線")
                refreshETA()
                return
            }
            showBestRoute(result.route, token: token, animated: true)
            refreshETA()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) {
                guard routeOverlayToken == token else { return }
                routeOverlayAnimationToken = nil
                routeAnimationPolyline = nil
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard routePriorityToken == token else { return }
                routePriorityToken = nil
                routePriorityAnchor = nil
            }
        }
    }

    private func stopBestRoute() {
        let hadTemporaryDestination = oneTimeDestination != nil
        routePriorityToken = nil
        routePriorityAnchor = nil
        routeOverlayToken = nil
        routeOverlayAnimationToken = nil
        meterRouteTarget = nil
        bestRouteRequestsAlternates = false
        isRerouting = false
        lastRerouteRequestAt = nil
        offRouteStrikeCount = 0
        routeArrivalSince = nil
        oneTimeDestination = nil
        clearRouteGuidance()
        withAnimation(.easeOut(duration: 0.3)) {
            showingRoute = false
            routePolyline = nil
            routeAnimationPolyline = nil
        }
        if hadTemporaryDestination {
            destinationManager.invalidateRoute()
            resetDestinationETA()
        }
    }

    private func clearRouteGuidance() {
        guard routeGuidance != nil else { return }
        routeGuidance = nil
        routeGuidanceRoadTask?.cancel()
        routeGuidanceRoadTask = nil
        let restoreSide = addressSideBeforeRouteOverview ?? addressSideBeforeNavigation
        addressSideBeforeRouteOverview = nil
        addressSideBeforeNavigation = nil
        setRouteGuidanceExpanded(false)
        if let side = restoreSide {
            settleAddressCapsule(expanded: true, onRight: side)
        }
        TrafficCameraStore.shared.stopNavigationSpeech()
        withAnimation(.easeOut(duration: 0.20)) {
            routeGuidanceCue = nil
        }
    }

    private func showBestRoute(_ route: MKRoute, token: UUID, animated: Bool) {
        routeOverlayToken = token
        routeOverlayAnimationToken = animated ? token : nil
        routeArrivalSince = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            showingRoute = true
            routePolyline = route.polyline
            routeAnimationPolyline = animated ? simplifiedRoutePolyline(route.polyline, maxPoints: 220) : nil
        }
        installRouteGuidance(route)
    }

    private func installRouteGuidance(_ route: MKRoute) {
        guard routeGuidance?.route !== route else { return }
        routeGuidanceRoadTask?.cancel()
        let guidance = RouteGuidanceProgress(route: route)
        routeGuidance = guidance
        if isCapsuleExpanded, addressSideBeforeNavigation == nil, !isParkingMemoryExpanded, !isFloorCurveInCapsule {
            addressSideBeforeNavigation = capsuleOnRight
            settleAddressCapsule(expanded: false)
        }
        withAnimation(.easeOut(duration: 0.22)) { routeGuidanceCue = guidance.cue }
        if let location = locationManager.lastLocation { updateRouteGuidance(from: location) }
        routeGuidanceRoadTask = Task { @MainActor in
            let roads = try? await RouteJunctionRoads.load(near: guidance.junctionSteps)
            guard !Task.isCancelled, routeGuidance === guidance else { return }
            routeGuidanceRoadTask = nil
            guard let roads else { return }
            guidance.apply(roads)
            routeGuidanceCue = guidance.cue
        }
    }

    private func updateRouteGuidance(from location: CLLocation) {
        guard let routeGuidance, abs(location.timestamp.timeIntervalSinceNow) < 10,
              let cue = routeGuidance.update(at: MKMapPoint(location.coordinate.wgs84ToGCJ02),
                                             accuracy: location.horizontalAccuracy, time: location.timestamp,
                                             speed: location.speed,
                                             direction: RouteGuidanceDirection(location: location, heading: locationManager.navigationHeading))
        else { return }
        if cue != routeGuidanceCue { routeGuidanceCue = cue }
        routeGuidance.announce(cue, speed: location.speed)
    }

    private func setRouteGuidanceExpanded(_ expanded: Bool) {
        guard routeGuidanceExpanded != expanded else { return }
        if expanded {
            guard routeGuidanceCue != nil else { return }
            adjustAddressForRouteOverview(phoneLandscape: routeGuidanceOrigin?.phoneLandscape == true)
        }
        let animation: Animation = reduceMotion ? .easeInOut(duration: 0.16)
            : .spring(duration: expanded ? 0.52 : 0.40, bounce: expanded ? 0.17 : 0.08)
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            routeGuidanceExpanded = expanded
        } completion: {
            guard !expanded, !routeGuidanceExpanded, let onRight = addressSideBeforeRouteOverview else { return }
            addressSideBeforeRouteOverview = nil
            settleAddressCapsule(expanded: true, onRight: onRight)
        }
    }

    private func adjustAddressForRouteOverview(phoneLandscape: Bool) {
        if phoneLandscape {
            if let onRight = addressSideBeforeRouteOverview {
                addressSideBeforeRouteOverview = nil
                settleAddressCapsule(expanded: true, onRight: onRight)
            }
        } else if isCapsuleExpanded {
            addressSideBeforeRouteOverview = capsuleOnRight
            settleAddressCapsule(expanded: false)
        }
    }

    private func resetDestinationETA() {
        drivingDistanceUpdatedAt = nil
        drivingDistanceMeters = nil
        drivingDistanceText = nil
        drivingETASeconds = nil
        etaText = nil
        lastETASuccessLocation = nil
    }

    private func finishRouteIfArrived(_ location: CLLocation, polyline: MKPolyline) -> Bool {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 35,
              abs(location.timestamp.timeIntervalSinceNow) < 10, polyline.pointCount > 1 else {
            routeArrivalSince = nil
            return false
        }
        let endpoint = polyline.points()[polyline.pointCount - 1].coordinate
        let mapCoordinate = location.coordinate.wgs84ToGCJ02
        let distance = CLLocation(latitude: mapCoordinate.latitude, longitude: mapCoordinate.longitude)
            .distance(from: CLLocation(latitude: endpoint.latitude, longitude: endpoint.longitude))
        let remaining = routeGuidance?.remainingDistance
        let arrivalRadius: Double = remaining.map { $0 <= 105 } == true ? 65 : 22
        let slowEnough = (0...1.7).contains(location.speed) || (location.speed < 0 && locationManager.speed <= 4)
        guard distance <= arrivalRadius, slowEnough else {
            routeArrivalSince = nil
            return false
        }
        if routeArrivalSince == nil { routeArrivalSince = location.timestamp }
        guard let since = routeArrivalSince, location.timestamp.timeIntervalSince(since) >= 9 else { return false }
        stopBestRoute()
        refreshETA()
        return true
    }

    private var searchDestinations: [Destination] {
        let city = locationManager.currentLocality
        return destinationManager.destinations.filter { destination in
            if !city.isEmpty, let locality = destination.locality, !locality.isEmpty {
                return locality == city
            }
            guard let location = locationManager.lastLocation else { return true }
            return location.distance(from: CLLocation(latitude: destination.coordinate.latitude,
                                                       longitude: destination.coordinate.longitude)) < 30_000
        }.sorted { $0.name < $1.name }
    }

    private var searchParkingLots: [ParkingLotRecord] {
        let city = locationManager.currentLocality
        let candidates = parkingFloorStore.lots.filter { lot in
            guard lot.hasParkingRecords, VisitPlaceName.cleaned(lot.name) != nil else { return false }
            if !city.isEmpty, let locality = lot.locality, !locality.isEmpty, locality != city { return false }
            return !hasSearchDestination(near: lot.centerCoordinate)
        }.sorted { $0.updatedAt > $1.updatedAt }
        var distinct: [ParkingLotRecord] = []
        for lot in candidates where !distinct.contains(where: { lot.isNearbyDuplicate(of: $0) }) {
            distinct.append(lot)
        }
        return distinct.sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    private var searchLearnedPlaces: [PlaceInfo] {
        tripPredictor.placeCatalog.values.filter {
            $0.kind == .addressCluster && !hasSearchDestination(near: $0.coordinate)
        }.sorted { $0.displayName < $1.displayName }
    }

    private func hasSearchDestination(near coordinate: CLLocationCoordinate2D) -> Bool {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        return destinationManager.destinations.contains {
            location.distance(from: CLLocation(latitude: $0.coordinate.latitude,
                                                longitude: $0.coordinate.longitude)) < 200
        }
    }

    private func openTripPredictionPreview() {
        let now = Date()
        let location = locationManager.lastLocation.flatMap { fix in
            (0...100).contains(fix.horizontalAccuracy) && abs(fix.timestamp.timeIntervalSince(now)) <= 30 ? fix : nil
        }
        var origin: PlaceInfo?
        var previousPlaceKey: String?
        var date = now
        if let visit = locationManager.visits.first {
            let coordinate = CLLocationCoordinate2D(latitude: visit.latitude, longitude: visit.longitude)
            let visitLocation = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let nearVisit = location.map { $0.distance(from: visitLocation) <= 180 }
                ?? (!hasDeparted && visit.departureDate == nil)
            if isDrivingForSpeedDashboard || nearVisit {
                origin = parkingFloorStore.resolvePlace(coordinate: coordinate, address: visit.address)
                if visit.isAutomotive, let previous = locationManager.visits.dropFirst().first {
                    previousPlaceKey = parkingFloorStore.resolvePlace(coordinate: CLLocationCoordinate2D(
                        latitude: previous.latitude, longitude: previous.longitude), address: previous.address).key
                }
                if isDrivingForSpeedDashboard {
                    date = tripPredictor.observedDrivingDeparture(for: visit, before: now)
                        ?? visit.departureDate ?? now
                }
            }
        }
        guard origin != nil || location != nil else {
            tripPredictionUnavailable = String(localized: "尚未取得目前位置")
            return
        }
        guard let prediction = tripPredictor.previewNext(from: origin, at: date,
                currentCoordinate: location?.coordinate, previousPlaceKey: previousPlaceKey) else {
            tripPredictionUnavailable = String(localized: "樣本不足，無法預測")
            return
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
            tripPredictionPreview = prediction
        }
    }

    @ViewBuilder
    private var destinationSearchMenuContent: some View {
        Button { showingOneTimeDestinationSearch = true } label: {
            Label("搜尋並前往", systemImage: "location.circle")
        }
        .accessibilityIdentifier("homeOneTimeDestinationSearch")
        Button(action: openTripPredictionPreview) {
            Label("目的地預測", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
        }
        Button { showingAddDestination = true } label: {
            Label(String(localized: "新增目的地"), systemImage: "plus")
        }
        if !searchDestinations.isEmpty {
            Button { destinationSearchCategory = .destinations } label: {
                Label(String(format: String(localized: "我的目的地（%d）"), searchDestinations.count),
                      systemImage: "mappin.and.ellipse")
            }
        }
        if !searchLearnedPlaces.isEmpty {
            Button {
                tripPredictor.refineLearnedNames(with: parkingFloorStore.lots, visits: locationManager.visits,
                    resolvedName: locationManager.currentAddress, resolvedLocation: locationManager.resolvedAddressLocation,
                    localities: locationManager.resolvedLocalities)
                destinationSearchCategory = .learned
            } label: {
                Label(String(format: String(localized: "學習地點（%d）"), searchLearnedPlaces.count),
                      systemImage: "mappin.circle")
            }
        }
        if !searchParkingLots.isEmpty {
            Button { destinationSearchCategory = .lots } label: {
                Label("\(String(localized: "停車點")) (\(searchParkingLots.count))",
                      systemImage: "car.fill")
            }
        }
    }

    private func destinationSearchItems(for category: DestinationSearchCategory) -> some View {
        let items: [DestinationSearchMenuItems.Item]
        let title: String
        switch category {
        case .destinations:
            title = String(format: String(localized: "我的目的地（%d）"), searchDestinations.count)
            items = searchDestinations.map {
                .init(id: $0.id.uuidString, name: $0.name, symbol: "mappin.and.ellipse", color: $0.color)
            }
        case .learned:
            title = String(format: String(localized: "學習地點（%d）"), searchLearnedPlaces.count)
            items = searchLearnedPlaces.map { .init(id: $0.key, name: $0.displayName, symbol: "mappin.circle") }
        case .lots:
            title = "\(String(localized: "停車點")) (\(searchParkingLots.count))"
            items = searchParkingLots.map { .init(id: $0.id.uuidString, name: $0.name ?? "",
                                                 symbol: "car.fill", color: .orange) }
        }
        return DestinationSearchMenuItems(items: items,
            selectedID: category == .destinations ? destinationManager.selectedDestination?.id.uuidString : nil,
            title: title) { id in
            destinationSearchCategory = nil
            switch category {
            case .destinations:
                if let destination = destinationManager.destinations.first(where: { $0.id.uuidString == id }) {
                    selectMapDestination(destination)
                }
            case .learned:
                if let place = tripPredictor.placeCatalog[id] {
                    selectMapDestination(destinationManager.findOrCreateDestination(for: place))
                }
            case .lots:
                guard let lot = parkingFloorStore.lots.first(where: { $0.id.uuidString == id }) else { return }
                var destination = destinationManager.findOrCreateDestination(for:
                    PlaceInfo(key: "lot:\(lot.id)", kind: .namedLot, displayName: lot.name ?? "",
                              latitude: lot.centerLatitude, longitude: lot.centerLongitude,
                              lotID: lot.id, updatedAt: lot.updatedAt))
                if destination.locality == nil, !locationManager.currentLocality.isEmpty {
                    destination.locality = locationManager.currentLocality
                    destinationManager.updateDestination(destination)
                }
                selectMapDestination(destination)
            }
        }
    }

    private var duoSearchMenu: some View {
        Menu { destinationSearchMenuContent } label: {
            Label("搜尋目的地", systemImage: "magnifyingglass")
        }
        .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
        .popover(item: $destinationSearchCategory) { category in destinationSearchItems(for: category) }
    }

    private var gorillaTitleView: some View {
        let titleText = Text(String(localized: "🦍 Gorilla")).font(.largeTitle.bold())
        let goldColor = Color(uiColor: GorillaBrand.darkKnightGold)
        let usesGoldTitle = darkKnightMode || colorGroup == .monochrome
        let titleWidth: CGFloat = !isDuoDevice && !isLandscape ? 170 : 220
        return ZStack {
            if fMode {
                titleText.foregroundStyle(FModePalette.ink)
                    .frame(width: titleWidth, height: 50)
            } else if colorGroup == .m3Concept {
                titleText.foregroundStyle(Color(hex: M3ConceptPalette.yellow))
                    .frame(width: titleWidth, height: 50)
            } else {
                (usesGoldTitle ? goldColor.opacity(0.15) : Color.white.opacity(0.01))
                    .frame(width: titleWidth, height: 50)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
                    .mask(titleText)
                if colorGroup == .monochrome {
                    titleText.foregroundStyle(goldColor)
                }
                let highlight = usesGoldTitle ? goldColor : Color.white
                titleText
                    .foregroundStyle(LinearGradient(colors: [highlight.opacity(0.9), .clear],
                                                    startPoint: .top, endPoint: .bottom))
                    .blendMode(.overlay)
                    .opacity(0.8)
                titleText
                    .foregroundStyle(LinearGradient(colors: [highlight.opacity(0.7), .clear, highlight.opacity(0.35)],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                    .blendMode(.screen)
                    .opacity(0.6)

                // Mask the diagonal sweep to the title, including its emoji.
                if !showingTripReplay {
                    let schedule = SheenTimelineSchedule(frameRate: limitsDecorativeRendering ? 24 : showsHomeMap ? 30 : 60)
                    TimelineView(schedule) { context in
                        let state = schedule.state(at: context.date)
                        titleText
                            .foregroundStyle(.clear)
                            .overlay {
                                (usesGoldTitle ? Color.black : Color.white)
                                    .mask(titleText)
                                    .mask(Self.sheenSweepBand(phase: state.phase))
                            }
                            .blendMode(usesGoldTitle ? .multiply : .screen)
                            .opacity(state.sweeping ? (usesGoldTitle ? 0.8 : 0.45) : 0)
                    }
                }
            }
        }
        .compositingGroup()
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.5)) { showDemoAnimation = true }
        }
        // 留返回看入口嘅空間，同時將標題重心移返右少少。
        .offset(x: -6)
    }

    /// 標題掃過光帶（用嚟做 mask）：柔邊光帶沿對角線（左下→右上）由字外掃入、穿過字形、再掃出。
    /// 用實體移動（position）而唔係移動漸變 stops —— stops 出界會被 clamp，
    /// 光帶入界／出界嗰下會喺邊緣閃一閃。
    /// 光帶闊度 = 對角線 × 0.9（比舊版 0.6 闊一半，光掃落嚟更飽滿）。
    private static func sheenSweepBand(phase: Double) -> some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let h = Double(geo.size.height)
            let diag = max((w * w + h * h).squareRoot(), 1)
            let bandWidth = max(diag * 0.9, 1)
            // 沿對角線（左下角 → 右上角）行進；phase 0→1 由完全出界左下掃到完全出界右上
            let travel = diag + bandWidth
            let s = -bandWidth / 2 + phase * travel
            let ux = w / diag
            let uy = -h / diag
            let angle = Angle.radians(atan2(uy, ux))
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .white.opacity(0.28), location: 0.3),
                    .init(color: .white.opacity(0.65), location: 0.5),
                    .init(color: .white.opacity(0.28), location: 0.7),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: bandWidth, height: diag * 2)
            .rotationEffect(angle)
            .position(x: ux * s, y: h + uy * s)
        }
    }

    private func homeMapRenderer(landscape: Bool, centerOffsetX: CGFloat, centerOffsetY: CGFloat,
                                 routeOverviewLayout: MapCameraMotion.RouteOverviewLayout? = nil,
                                 previewToolbarSwipe: HomeMapPreviewToolbarSwipe? = nil) -> some View {
        let showingAirport = markerOverview.mode == .airport
        return VignetteMapView(
            firstFlyTrigger: $firstMapFlyTrigger,
            stationaryTrackingTrigger: stationaryTrackingTrigger, northOverrideTrackingToken: northOverrideTrackingToken,
            routeOverlay: showingAirport ? airportRoute?.route.polyline : routePolyline,
            routeAnimationOverlay: showingAirport ? nil : routeAnimationPolyline,
            followHeading: mapHeadingMode.isActive, continuousFollow: mapHeadingMode.isContinuous,
            drivingState: isDrivingForSpeedDashboard,
            parkingPoints: parkingFloorStore.mapPoints, parkingPointTitlePrefixesByID: parkingFloorStore.lotNameByPointID,
            parkingPointsRevision: parkingFloorStore.mapRevision, selectedParkingPointID: selectedParkingPointID,
            onSelectParkingPoint: { id in
                withAnimation(.easeOut(duration: 0.28)) { selectedParkingPointID = id }
            }, onMoveParkingPoint: { id, coordinate in
                parkingFloorStore.setPointCoordinate(pointID: id, coordinate: coordinate.gcj02ToWGS84)
            }, routePriorityToken: showingAirport ? nil : routePriorityToken,
            routePriorityAnchor: showingAirport ? nil : routePriorityAnchor,
            meterNavigationTargetID: showingAirport ? nil : meterRouteTarget?.id,
            meterNavigationTargetCoordinate: showingAirport ? nil : meterRouteTarget?.coordinate,
            routeOverlayToken: showingAirport ? airportRouteToken : routeOverlayToken,
            routeOverlayAnimationToken: showingAirport ? nil : routeOverlayAnimationToken,
            routeOverviewLayout: showingAirport ? nil : routeOverviewLayout,
            mapStyleIndex: mapStyleIndex, showSatellite: showSatellite,
            centerOffsetX: centerOffsetX, centerOffsetY: centerOffsetY,
            hideCompass: true, compassBridge: mapCompassBridge,
            radialVignetteOuterOpacity: darkKnightMode ? 1 : 0.75,
            screenIsLandscape: landscape,
            onMapBlankTap: {
                if markerOverview.mode == .airport { handleAirportBlankTap(); return }
                if !homeMapExpanded {
                    showInteractiveHomeMap()
                    return
                }
                guard isCapsuleExpanded || isParkingMemoryExpanded else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isCapsuleExpanded = false
                    isParkingMemoryExpanded = false
                    selectedPhotoIndex = nil
                    showDeleteButton = false
                    capsuleOnRight = false
                }
            }, previewToolbarSwipe: previewToolbarSwipe, onSelectHKLocation: { location in
                withAnimation(.easeOut(duration: 0.28)) { selectedHKLocation = location }
            }, boundaryDrawVertices: boundaryDrawLot != nil ? boundaryDrawVertices : nil,
            boundaryDrawBridge: boundaryDrawBridge
        )
    }

    private var homeMapHeadingControl: some View {
        Button(action: cycleMapHeading) {
            Image(systemName: mapHeadingMode.iconName)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(capsuleTextColor(opacity: mapHeadingMode.isActive ? 1 : 0.5))
                .frame(width: 44, height: 44)
                .id(mapHeadingMode)
                .transition(AnyTransition.blurFade)
                .animation(.easeInOut(duration: 0.25), value: mapHeadingMode)
        }
        .accessibilityLabel("地圖方向")
        .accessibilityIdentifier("homeMapHeadingSwitch")
        .gorillaControlStyle(fMode: fMode)
        .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
        .frame(width: HomeMapSurfaceMotion.toolbarButtonSize.width, height: HomeMapSurfaceMotion.toolbarButtonSize.height)
        .overlay(alignment: .trailing) {
            if let toast = headingToastText {
                Text(toast)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 72, height: 28)
                    .glassEffect(.regular, in: .capsule)
                    .offset(x: 78)
                    .transition(.blurReplace())
                    .allowsHitTesting(false)
            }
        }
        .opacity(showsHomeMap ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: showsHomeMap ? 0.14 : 0.09)
            .delay(showsHomeMap ? 0.18 : 0), value: showsHomeMap)
        .allowsHitTesting(showsHomeMap)
        .accessibilityHidden(!showsHomeMap)
    }

    @ViewBuilder
    private func homeMapControls(landscape: Bool, scale: CGFloat) -> some View {
        if hasHomeMapSideToolbar {
            let buttonSize = HomeMapSurfaceMotion.toolbarButtonSize
            let spacing = HomeMapSurfaceMotion.toolbarSpacing * scale
            VStack(spacing: 0) {
                Button { showingParkingCommunity = true } label: {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(capsuleTextColor())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("泊車互助：掃描車牌")
                .accessibilityIdentifier("homeMapScan")
                .gorillaControlStyle(fMode: fMode)
                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                .modifier(HomeMapToolbarSlot(scale: scale))
                .padding(.bottom, spacing)

                homeMapHeadingControl
                    .modifier(HomeMapToolbarSlot(scale: scale))
                    .padding(.bottom, spacing)
                    .frame(height: showsHomeMap ? HomeMapSurfaceMotion.toolbarStride * scale : 0, alignment: .bottom)

                Menu {
                    destinationSearchMenuContent
                } label: {
                    // Menu snapshots its source at layout size during dismissal.
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20 * scale, weight: .medium))
                        .foregroundStyle(capsuleTextColor())
                        .frame(width: buttonSize.width * scale, height: buttonSize.height * scale)
                        .gorillaControlSurface(in: Capsule(), fMode: fMode, glass: .regular.interactive())
                        .contentShape(Capsule())
                }
                .accessibilityLabel("搜尋目的地")
                .accessibilityIdentifier("homeMapSearch")
                .buttonStyle(.plain)
                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                .popover(item: $destinationSearchCategory) { category in destinationSearchItems(for: category) }
                .padding(.bottom, spacing)

                Button(action: cycleMapPresentation) {
                    Image(systemName: globeToggleIcon)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(capsuleTextColor())
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("切換地圖模式")
                .accessibilityIdentifier("homeMapModeSwitch")
                .gorillaControlStyle(fMode: fMode)
                .modifier(GorillaMapControlAppearance(accent: isDuoDevice ? duoControlAccent : nil))
                .modifier(HomeMapToolbarSlot(scale: scale))
            }
            // Keep the first landscape button anchored when the heading row opens below it.
            .frame(height: landscape ? (HomeMapSurfaceMotion.mapToolbarHeight - HomeMapSurfaceMotion.toolbarStride) * scale : nil,
                   alignment: .top)
        }
    }

    private struct HomeMapToolbarSlot: ViewModifier {
        let scale: CGFloat

        func body(content: Content) -> some View {
            let size = HomeMapSurfaceMotion.toolbarButtonSize
            content
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale)
                .frame(width: size.width * scale, height: size.height * scale)
        }
    }

    private func homeMapPreviewLeadingInset(landscape: Bool) -> CGFloat {
        guard hasHomeMapSideToolbar, !hidesCompactHomeMapToolbar else { return 16 }
        return 28 + (landscape ? HomeMapSurfaceMotion.toolbarButtonSize.width : HomeMapSurfaceMotion.previewToolbarWidth)
    }

    private func routeGuidanceFrames(in bounds: CGRect, landscape: Bool, compact: Bool,
                                     phoneLandscape: Bool, window: CGRect, address: CGRect,
                                     preview: CGRect) -> (capsule: CGRect?, preview: CGRect) {
        guard let cue = routeGuidanceCue, markerOverview.mode != .airport else { return (nil, preview) }
        let header = max(bounds.minY + 48, routeGuidanceHeaderBottom)
        if phoneLandscape {
            let extraTopSpacing: CGFloat = !isDuoDevice && (!showsHomeMap || homeMapExpanded) ? 40 : 0
            let followsExpandedAddress = !isDuoDevice && showsHomeMap && homeMapExpanded
                && isCapsuleExpanded && !isParkingMemoryExpanded && !isFloorCurveInCapsule
            return RouteGuidancePlacement.phoneLandscape(in: bounds, below: header, address: address, preview: preview,
                                                          mapVisible: showsHomeMap,
                                                          leadingInset: homeMapPreviewLeadingInset(landscape: true),
                                                          expandedAddressWidth: HomeMapSurfaceMotion.capsuleSize.width,
                                                          centerX: window.midX, extraTopSpacing: extraTopSpacing,
                                                          alignWithAddressWithin: followsExpandedAddress ? window : nil,
                                                          keepsPreviewCentered: isDuoDevice && !isDuoInnerDisplay && !homeMapExpanded)
        }
        var pane = bounds
        if isDuoInnerDisplay && isDuoPartiallyOpen {
            if landscape { pane.size.width = bounds.width / 2 - 8 }
            else { pane.size.height = bounds.height / 2 - 8 }
        }
        var obstacles = [address]
        if showsHomeMap && homeMapExpanded && (landscape || isDuoDevice || UIDevice.current.userInterfaceIdiom != .phone) {
            let compass = CGRect(x: bounds.maxX - 68, y: bounds.minY + (landscape ? 70 : 150),
                                 width: 58, height: 44)
            obstacles.append(compass)
        }
        let hidesPreview = !showsHomeMap || homeMapExpanded
        let occupied = hidesPreview ? obstacles : obstacles + [preview]
        let hasFollowingStep = !cue.upcoming.isEmpty
        if let frame = RouteGuidancePlacement.frame(in: pane, below: header, avoiding: occupied, compact: compact,
                                                   hasFollowingStep: hasFollowingStep) {
            return (frame, preview)
        }
        if !hidesPreview,
           let frame = RouteGuidancePlacement.frame(in: pane, below: header, avoiding: obstacles, compact: compact,
                                                   hasFollowingStep: hasFollowingStep) {
            let adjusted = RouteGuidancePlacement.mapPreview(preview, below: frame)
            if adjusted.width >= 128 { return (frame, adjusted) }
        }
        if landscape && compact {
            let toolbar = CGRect(x: bounds.minX, y: bounds.minY, width: usesDuoToolbar ? 0 : 84, height: bounds.height)
            let reserved = usesDuoToolbar ? occupied : occupied + [toolbar]
            if let frame = RouteGuidancePlacement.frame(in: pane, below: header, avoiding: reserved,
                                                       compact: true, narrow: true) {
                return (frame, preview)
            }
        }
        return (nil, preview)
    }

    // MARK: - Home Content
    var homeContent: some View {
        GeometryReader { geo in
            let newLandscape = geo.size.width > geo.size.height
            let geometryLooksLikeDuoInner = UIDevice.current.userInterfaceIdiom == .phone
                && min(geo.size.width, geo.size.height) >= 560
            let innerLandscape = isDuoInnerDisplay && newLandscape
            let duoCoverScreen = isDuoDevice && !isDuoInnerDisplay
            let outerLandscape = duoCoverScreen && newLandscape
            let globalFrame = geo.frame(in: .global)
            let window = appWindowBounds.isEmpty ? globalFrame : appWindowBounds
            let windowMidX = window.midX
            let physicalCenterShift = isDuoDevice
                ? windowMidX - globalFrame.midX : 0
            let isInnerPortraitDuo = isDuoInnerDisplay && !newLandscape
            let duoAnchorToBar = isDuoDevice && duoVerticalBarEdge != nil && !outerLandscape && !isInnerPortraitDuo
            let duoBarOffsetX: CGFloat = {
                guard duoAnchorToBar else { return 0 }
                let barInset = duoVerticalBarEdge == .trailing ? geo.safeAreaInsets.trailing : geo.safeAreaInsets.leading
                let gap: CGFloat = -34
                let compactHalfWidth: CGFloat = 135  // compact width 270 / 2
                if duoVerticalBarEdge == .trailing {
                    // 膠囊置中對齊（左右對稱擴展），整體 offset 去欄旁邊
                    let centeredRightEdge = geo.size.width / 2 + compactHalfWidth
                    let targetRightEdge = geo.size.width - barInset - gap
                    let original = targetRightEdge - centeredRightEdge
                    if innerLandscape && isParkingMemoryExpanded {
                        // Preserve the existing compact/address position. Only
                        // parking memory grows leftward, keeping the right edge.
                        return original - (525 - 370) / 2
                    }
                    return original
                } else {
                    let centeredLeftEdge = geo.size.width / 2 - compactHalfWidth
                    let targetLeftEdge = barInset + gap
                    let original = targetLeftEdge - centeredLeftEdge
                    if innerLandscape && isParkingMemoryExpanded {
                        return original + (525 - 370) / 2
                    }
                    return original
                }
            }()
            let capsuleRightShift: CGFloat = (newLandscape && capsuleOnRight && !duoAnchorToBar)
                ? (isParkingMemoryExpanded ? 135 : 210)
                : 0
            let originalCapsuleOffset = outerLandscape
                ? (geo.safeAreaInsets.trailing - geo.safeAreaInsets.leading) / 2
                : capsuleRightShift + duoBarOffsetX
            let capsuleBottom = globalFrame.maxY - capsuleBottomPadding
            let originalCapsuleWidth: CGFloat = isParkingMemoryExpanded && newLandscape ? 525
                : restingAddressCapsuleHeight > 44 ? HomeMapSurfaceMotion.capsuleSize.width
                : newLandscape ? 280 : 270
            let originalAddress = CGRect(x: globalFrame.midX + originalCapsuleOffset - originalCapsuleWidth / 2,
                                         y: capsuleBottom - restingAddressCapsuleHeight,
                                         width: originalCapsuleWidth, height: restingAddressCapsuleHeight)
            let allowsAdjacentMap = newLandscape && !duoCoverScreen && showsHomeMap && (isCapsuleExpanded || isFloorCurveInCapsule)
                && !isParkingMemoryExpanded && boundaryDrawLot == nil
            // Duo keeps its existing system-bar alignment. On other phones the
            // address can shift right, but its frame and contents keep their size.
            let adjacentAddress = isDuoDevice ? originalAddress : originalAddress.offsetBy(
                dx: globalFrame.maxX - 16 - originalAddress.maxX, dy: 0
            )
            let adjacentMap = allowsAdjacentMap
                ? HomeMapSurfaceMotion.adjacentPreview(in: globalFrame, beside: adjacentAddress,
                                                       leadingInset: homeMapPreviewLeadingInset(landscape: true))
                : nil
            let shiftsAddressForMap = !isDuoDevice && adjacentMap != nil && !homeMapExpanded
            let addressBounds = shiftsAddressForMap ? adjacentAddress : originalAddress
            let preferredPreview = adjacentMap ?? HomeMapSurfaceMotion.stackedPreview(
                in: globalFrame, above: originalAddress, landscape: newLandscape,
                leadingInset: homeMapPreviewLeadingInset(landscape: newLandscape), alignWithAddress: duoCoverScreen
            )
            let compactGuidance = newLandscape && (globalFrame.height < 460 || outerLandscape)
                || globalFrame.width < 350
            let guidancePhoneLandscape = newLandscape && UIDevice.current.userInterfaceIdiom == .phone
                && !(isDuoInnerDisplay && isDuoPartiallyOpen)
            let fullPhoneNavigationMap = guidancePhoneLandscape && !isDuoDevice && showsHomeMap && homeMapExpanded
            let currentAddress = CGRect(x: addressBounds.minX, y: addressBounds.maxY - addressCapsuleHeight,
                                        width: addressBounds.width, height: addressCapsuleHeight)
            let guidance = routeGuidanceFrames(in: globalFrame, landscape: newLandscape, compact: compactGuidance,
                                              phoneLandscape: guidancePhoneLandscape, window: window,
                                              address: addressBounds.union(currentAddress), preview: preferredPreview)
            let guidanceOrigin = guidance.capsule.map { frame in
                let overviewColumn = fullPhoneNavigationMap
                    ? frame.offsetBy(dx: max(0, globalFrame.maxX - 16 - frame.maxX), dy: 0) : nil
                return RouteGuidanceOrigin(frame: frame, compact: compactGuidance || guidancePhoneLandscape,
                                           phoneLandscape: guidancePhoneLandscape, overviewColumn: overviewColumn)
            }
            let previewBounds = guidance.preview
            let previewToolbarSwipe: HomeMapPreviewToolbarSwipe? = showsHomeMap && !homeMapExpanded && hasHomeMapSideToolbar
                ? HomeMapPreviewToolbarSwipe(width: previewBounds.width, isHidden: compactMapToolbarHidden) {
                    guard showsHomeMap && !homeMapExpanded && hasHomeMapSideToolbar else { return }
                    withAnimation(reduceMotion ? nil : HomeMapSurfaceMotion.toolbarSpring) {
                        compactMapToolbarHidden.toggle()
                    }
                } : nil
            let routeTopInset = min(newLandscape ? 72 : 92, globalFrame.height * 0.22)
            let routeLeadingInset = newLandscape ? homeMapPreviewLeadingInset(landscape: true) : 20
            let routeSafeBounds = CGRect(x: globalFrame.minX + routeLeadingInset, y: globalFrame.minY + routeTopInset,
                                         width: max(1, globalFrame.width - routeLeadingInset - 20),
                                         height: max(1, globalFrame.height - routeTopInset - 12))
            let routeOverviewLayout = homeMapExpanded
                ? MapCameraMotion.RouteOverviewLayout(bounds: routeSafeBounds, addressCapsule: addressBounds)
                : MapCameraMotion.RouteOverviewLayout(bounds: previewBounds.insetBy(dx: 14, dy: 14))
            let toolbarRestY = newLandscape
                ? (appWindowBounds.isEmpty ? globalFrame.midY : appWindowBounds.midY)
                : globalFrame.maxY - 72 + mapToolbarVerticalOffset
            let duoHeaderOffsetY: CGFloat = {
                if isDuoInnerLandscape { return 13 }
                if outerLandscape { return 11 }
                if isDuoDevice && !isDuoInnerDisplay { return 13 }
                return 0
            }()
            let duoSafeTopBase: CGFloat = duoBaseSafeTop > 0 ? duoBaseSafeTop : geo.safeAreaInsets.top
            let addressMapOffsetX: CGFloat = (newLandscape && capsuleOnRight
                ? (isParkingMemoryExpanded ? 420.0 : 300.0)
                : 0)
            // The renderer shifts its center left by half of the requested offset.
            let mapCenterOffsetX = fullPhoneNavigationMap && guidance.capsule != nil
                ? max(addressMapOffsetX, 2 * globalFrame.width * 0.14) + 2 * 20
                : addressMapOffsetX
            // The map capsule crops the full renderer around its center. Use
            // the same tracking offset in both sizes to keep the dot below it.
            let upperPaneOffset = homeMapExpanded && isDuoSeatedMode ? geo.size.height / 2 : 0
            let guidanceLookAhead: CGFloat = routeGuidanceCue != nil && homeMapExpanded && !isDuoSeatedMode
                ? (newLandscape ? 17 : 34) : 0
            let mapCenterOffsetY = upperPaneOffset - 2 * (MapCameraMotion.trackingPointDownshift + guidanceLookAhead)
            let guidanceCompassTop = !newLandscape && !isDuoDevice && UIDevice.current.userInterfaceIdiom == .phone
                ? guidance.capsule.map { $0.maxY - globalFrame.minY + 9 } : nil
            let hingeUpperOffsetY: CGFloat = isDuoSeatedMode ? -geo.size.height / 4 : 0
            let hingeLowerOffsetY: CGFloat = isDuoSeatedMode ? geo.size.height / 4 : 0
            let meterPopupRegion: MeterPopupRegion = isDuoInnerDisplay && isDuoPartiallyOpen
                ? (newLandscape ? .leftHalf : .upperHalf) : .full
            Color.clear.onAppear {
                if duoBaseSafeTop < 1 { duoBaseSafeTop = geo.safeAreaInsets.top }
                isLandscape = newLandscape
                if selectedTab != 2 {
                    duoInnerGeometryDetected = geometryLooksLikeDuoInner
                }
                addressRevealProgress = locationManager.currentAddress.isEmpty ? 0 : 1
            }
                .onChange(of: newLandscape) { _, v in isLandscape = v }
                .onChange(of: geo.size) { _, _ in
                    if selectedTab != 2 {
                        duoInnerGeometryDetected = geometryLooksLikeDuoInner
                    }
                }
                .onChange(of: locationManager.currentAddress) { _, newAddress in
                    if !newAddress.isEmpty {
                        roseLoopSpeed = 8.0
                        withAnimation(.easeInOut(duration: 0.45)) {
                            addressRevealProgress = 1
                        }
                    } else {
                        roseLoopSpeed = 1.0
                        roseOpacity = 1.0
                        roseBlurRadius = 0
                        withAnimation(.easeInOut(duration: 0.25)) {
                            addressRevealProgress = 0
                        }
                    }
                    refreshAddressCarousel()
                }
                .onChange(of: locationManager.currentPOIName) { oldPOI, newPOI in
                    refreshAddressCarousel()
                    // 只有「新 POI 出現」先打斷輪播：地址格顯示一輪，之後順序繼續
                    if !newPOI.isEmpty && newPOI != oldPOI {
                        interruptForNewPOI()
                    }
                }
                .onChange(of: locationManager.currentStreetName) { _, _ in
                    refreshAddressCarousel()
                }
                .onChange(of: locationManager.speed) { _, _ in
                    // 跨越 8 / 60 km/h 閾值會切換輪播節奏；
                    // 指紋保護咗相位，未跨檻就唔會白重啟
                    refreshAddressCarousel()
                }
            ZStack {
            if colorGroup == .monochrome {
                MonochromeBackground()
                    .transition(.opacity.animation(.easeInOut(duration: 0.3)))
            } else if fMode || darkKnightMode {
                Color.black.ignoresSafeArea()
                    .transition(.opacity.animation(.easeInOut(duration: 0.8)))
            } else if colorGroup == .m3Concept {
                AnimatedBackground(clock: animationClock, orbEnabled: colorGroup.orbsEnabled(master: orbMasterEnabled, surface: orbBackgroundHome),
                    orbSizeMultiplier: isDuoDevice ? 2.0 : 1.0, overlapGlowEnabled: orbOverlapGlowEnabled,
                    customOrbColors: M3ConceptPalette.homeOrbs, backgroundColorHex: M3ConceptPalette.black,
                    animatesOrbs: animatesHomeOrbs)
                    .ignoresSafeArea()
                    .transition(.opacity.animation(.easeInOut(duration: 0.5)))
            } else {
                AnimatedBackground(clock: animationClock, colorSchemeIndex: colorSchemeIndex,
                    orbEnabled: orbMasterEnabled && orbBackgroundHome,
                    useTimeBasedOrb: orbMasterEnabled && orbBackgroundHome && colorGroup == .timeBased,
                    phaseManager: timePhaseManager, orbSizeMultiplier: isDuoDevice ? 2.0 : 1.0,
                    orbColorPreset: orbColorPreset, overlapGlowEnabled: orbOverlapGlowEnabled,
                    animatesOrbs: animatesHomeOrbs, playsTimeEntrance: !showsHomeMap)
                    .ignoresSafeArea()
                    .transition(.opacity.animation(.easeInOut(duration: 0.5)))
            }

            // Only the backdrop receives this tap. The map capsule and the
            // expanded MKMapView handle their own taps.
            if (isCapsuleExpanded || isParkingMemoryExpanded || showingExpandedPhotos) && !homeMapExpanded {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            isCapsuleExpanded = false
                            isParkingMemoryExpanded = false
                            showingExpandedPhotos = false
                            selectedPhotoIndex = nil
                            showDeleteButton = false
                            capsuleOnRight = false
                            tiltAngleX = [:]
                            tiltAngleY = [:]
                        }
                    }
            }

            HomeMapSurface(
                visible: showsHomeMap,
                preview: previewBounds,
                safeBounds: globalFrame,
                addressBounds: addressBounds,
                toolbarRestY: toolbarRestY,
                landscape: newLandscape,
                compassBridge: isDuoDevice ? nil : mapCompassBridge,
                fullCompassTopOverride: guidanceCompassTop,
                glassTint: colorGroupRaw == GorillaColorGroup.m3Concept.rawValue
                    ? Color(hex: M3ConceptPalette.gray).opacity(0.25) : .clear,
                expanded: $homeMapExpanded,
                hidesSideToolbar: hidesCompactHomeMapToolbar,
                hidesMapControls: isParkingMemoryExpanded,
                satellite: showSatellite,
                allowCollapse: boundaryDrawLot == nil && markerOverview.mode != .airport,
                showsPreviewShadow: colorGroup == .monochrome && effectiveColorScheme == .light
            ) {
                homeMapRenderer(
                    landscape: newLandscape,
                    centerOffsetX: homeMapExpanded ? mapCenterOffsetX : 0,
                    centerOffsetY: mapCenterOffsetY,
                    routeOverviewLayout: routeOverviewLayout,
                    previewToolbarSwipe: previewToolbarSwipe
                )
            } toolbar: { scale in
                homeMapControls(landscape: newLandscape, scale: scale)
            } addressOverlay: {
                addressCapsule
                    .blur(radius: capsuleAppeared ? 0 : 30)
                    .opacity(capsuleAppeared ? 1 : 0)
                    .reservesTrafficCameraWarningSpace()
                    .scaleEffect(capsuleAppeared || reduceMotion ? 1 : 0.94, anchor: .bottom)
                    .padding(.bottom, capsuleBottomPadding)
                    .offset(x: addressBounds.midX - globalFrame.midX)
                    .animation(.spring(response: 0.4, dampingFraction: 0.85), value: capsuleOnRight)
                    .animation(reduceMotion ? nil : HomeMapSurfaceMotion.settle, value: shiftsAddressForMap)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 30)
                            .onEnded { value in
                                guard !shiftsAddressForMap, isLandscape,
                                      isCapsuleExpanded || isParkingMemoryExpanded || isFloorCurveInCapsule else { return }
                                let horizontal = value.translation.width
                                let vertical = value.translation.height
                                guard abs(horizontal) > abs(vertical) * 2 else { return }
                                if horizontal > 30 && !capsuleOnRight {
                                    withAnimation { capsuleOnRight = true }
                                } else if horizontal < -30 && capsuleOnRight {
                                    withAnimation { capsuleOnRight = false }
                                }
                            }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            ZStack {
                VStack(spacing: 0) {
                    if isDuoInnerDisplay && !isLandscape {
                        VStack(alignment: .leading, spacing: 0) {
                            gorillaTitleView
                                .offset(y: 4)
                            HStack {
                                Spacer()
                                homeStatusControls
                                    .overlay(alignment: .bottomTrailing) {
                                        if showsHomeMap {
                                            MapCompassToolbarView(bridge: mapCompassBridge)
                                                .frame(width: 44, height: 44)
                                                .accessibilityLabel("指南針")
                                                .offset(y: 56)
                                        }
                                    }
                            }
                            .offset(y: 20)
                        }
                        .reservesTrafficCameraWarningSpace()
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY + 20 } action: {
                            routeGuidanceHeaderBottom = $0
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .frame(height: 104, alignment: .top)
                        .offset(y: -max(duoSafeTopBase - 8, 24))
                    } else {
                        HStack(alignment: .center) {
                            gorillaTitleView
                            Spacer()
                            homeStatusControls
                        }
                        .reservesTrafficCameraWarningSpace()
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: {
                            routeGuidanceHeaderBottom = $0
                        }
                        .padding(.horizontal, isDuoDevice ? 20 : 16)
                        .padding(.top, isDuoDevice ? (duoSafeTopBase + 16) : (isLandscape ? 43 : 30))
                        .frame(height: 52)
                        .offset(y: duoHeaderOffsetY)
                    }

                    Spacer(minLength: 0)
                }

            }

            if showsHomeMap, let selected = selectedParkingPoint {
                parkingPointCapsule(point: selected)
                    .task(id: parkingPointFloorDraft) {
                        guard let draft = parkingPointFloorDraft, draft.pointID == selected.id else { return }
                        do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                        guard !Task.isCancelled, parkingPointFloorDraft == draft else { return }
                        commitParkingPointFloor()
                    }
                    .onDisappear { commitParkingPointFloor(pointID: selected.id) }
                    .onChange(of: selectedParkingPointID) { previous, next in
                        if previous != next, let previous { commitParkingPointFloor(pointID: previous) }
                    }
                    .offset(y: hingeLowerOffsetY)
                    .transition(
                        .asymmetric(
                            insertion: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 10, scale: 0.985),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            ),
                            removal: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 0, scale: 0.985),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            )
                        ).combined(with: .opacity)
                    )
                    .zIndex(20)
            }

            if showsHomeMap, let meter = meterManager.selectedMeter {
                MeterDetailOverlay(meter: meter, manager: meterManager,
                                   onClose: { dismissMeterDetail() },
                                   onNavigate: { startNavigationToMeter(meter) },
                                   onPay: {
                                       dismissMeterDetail()
                                       MeterPayment.open(manager: meterManager)
                                   },
                                   compactLayout: isDuoDevice && !isDuoInnerDisplay,
                                   region: meterPopupRegion)
                    .transition(MeterDetailOverlay.popupTransition)
                    .zIndex(23)
            } else if let notice = presentedMeterNotice, selectedParkingPointID == nil, selectedHKLocation == nil,
                      markerOverview.selectedLPGStation == nil {
                MeterNoticeOverlay(notice: notice, onCancel: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                        presentedMeterNotice = nil
                    }
                    meterManager.dismissNotice()
                }, onAction: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                        presentedMeterNotice = nil
                    }
                    meterManager.dismissNotice()
                    // 空置咪錶（附近／目的地）→ 導航去個錶位；旁邊咪錶 → 前往繳費
                    if notice.kind == .stationary { MeterPayment.open(manager: meterManager) }
                    else { startNavigationToMeter(notice.meter) }
                }, onPay: {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) {
                        presentedMeterNotice = nil
                    }
                    meterManager.dismissNotice()
                    MeterPayment.open(manager: meterManager)
                }, region: meterPopupRegion)
                .transition(
                    .asymmetric(
                        insertion: .modifier(
                            active: BlurSlideModifier(blur: 28, y: 10, scale: 0.985),
                            identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                        ),
                        removal: .modifier(
                            active: BlurSlideModifier(blur: 28, y: 0, scale: 0.985),
                            identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                        )
                    ).combined(with: .opacity)
                )
                .zIndex(23)
            }

            if showsHomeMap, markerOverview.mode == .airport {
                AirportDropOffGuide(maximumHeight: max(180, min(520, geo.size.height - 100)),
                    availableWidth: max(0, geo.size.width - 2 * abs(physicalCenterShift)),
                    entryVerticalOffset: newLandscape ? 24 : 44, onSearch: startAirportDropOffRoute,
                    routeDistanceMeters: airportRoute?.route.distance, routeMessage: airportRouteMessage, stage: $airportGuideStage)
                    .offset(x: physicalCenterShift,
                            y: appWindowBounds.isEmpty ? 0 : appWindowBounds.midY - globalFrame.midY)
                    .zIndex(26)
                    .onChange(of: airportGuideStage) { _, stage in
                        if stage == .button { clearAirportRoute() }
                    }
            }

            if showsHomeMap, markerOverview.mode == .lpg, let station = markerOverview.selectedLPGStation {
                LPGStationDetailOverlay(station: station, onClose: dismissLPGStation,
                    onNavigate: { startNavigationToLPGStation(station) }, region: meterPopupRegion)
                    .id(station.id)
                    .transition(MeterDetailOverlay.popupTransition)
                    .zIndex(23)
            }

            if showsHomeMap, let hkLoc = selectedHKLocation {
                hkLocationCapsule(title: hkLoc.title, coordinate: hkLoc.coordinate)
                    .offset(y: hingeLowerOffsetY)
                    .transition(
                        .asymmetric(
                            insertion: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 10, scale: 0.985),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            ),
                            removal: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 0, scale: 0.985),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            )
                        )
                    )
                    .zIndex(20)
            }

            if let p = tripPredictionPreview ?? tripConfirmPrediction {
                let isManual = tripPredictionPreview != nil
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .zIndex(24)
                    .onTapGesture {
                        guard isManual || tripPredictionActionsReady else { return }
                        dismissTripConfirm()
                    }

                tripConfirmCard(prediction: p, isManual: isManual)
                    .allowsHitTesting(isManual || tripPredictionActionsReady)
                    .task(id: p.id) {
                        guard !isManual else { return }
                        tripPredictionActionsReady = false
                        do {
                            try await Task.sleep(for: .seconds(1))
                            try Task.checkCancellation()
                            tripPredictionActionsReady = true
                        } catch { }
                    }
                    .frame(maxWidth: min(560, geo.size.width - 44), maxHeight: max(120, geo.size.height - 24))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .transition(
                        .asymmetric(
                            insertion: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 18, scale: 0.96),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            ),
                            removal: .modifier(
                                active: BlurSlideModifier(blur: 28, y: 8, scale: 0.96),
                                identity: BlurSlideModifier(blur: 0, y: 0, scale: 1)
                            )
                        )
                    )
                    .zIndex(25)
            }


        }
        .frame(width: geo.size.width, height: geo.size.height)
        .onChange(of: guidanceOrigin, initial: true) { _, origin in routeGuidanceOrigin = origin }
        }
        .ignoresSafeArea(.keyboard, edges: markerOverview.mode == .airport ? .bottom : [])
        .task(id: showsHomeMap) {
            guard showsHomeMap else { return }
            AirportMapPreloader.shared.cancelForVisibleMap()
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !hkDetailMode else { return }
            firstMapFlyTrigger += 1
        }
        .sheet(item: $editingParkingBoundary) { lot in
            ParkingBoundaryEditor(store: parkingFloorStore, lot: lot)
        }
        .sheet(item: $mergingParkingLot) { lot in
            ParkingLotMergeView(store: parkingFloorStore, sourceID: lot.id)
        }
        .sheet(item: $parkingRecordsGroup) { group in
            ParkingRecordListView(store: parkingFloorStore, lotID: group.id.lotID, groupID: group.id) { pointID in
                changingParkingLotPointID = nil
                parkingLotExpansionStage = 0
                withAnimation(.smooth) { selectedParkingPointID = pointID }
            }
        }
        .sheet(isPresented: $showingTripReplay) {
            NavigationStack {
                TripReplayLibraryView(onClose: { showingTripReplay = false })
            }
            .environment(\.colorScheme, effectiveColorScheme)
        }
        .sheet(isPresented: $showingAddDestination) {
            AddDestinationView()
                .environmentObject(destinationManager)
                .environmentObject(locationManager)
        }
        .sheet(isPresented: $showingOneTimeDestinationSearch, onDismiss: {
            guard let destination = pendingOneTimeDestination else { return }
            pendingOneTimeDestination = nil
            startBestRoute(to: destination, source: .search)
        }) {
            AddDestinationView(onNavigate: { name, coordinate in
                pendingOneTimeDestination = Destination(name: name, coordinate: coordinate, colorHex: bestRouteColorHex)
            })
            .environmentObject(destinationManager)
            .environmentObject(locationManager)
        }
        .sheet(isPresented: $showSpotEditor, onDismiss: { reviewParkingRecognitionResults() }) {
            SpotEditorSheet(
                spotNumber: $editSpotNumber,
                areaCode: $editAreaCode,
                floorText: $editFloorText,
                coordinate: activeParkingPoint?.coordinate,
                onSave: {
                    let current = currentParkingRecognitionFields
                    if editSpotNumber != editSpotNumberInitial {
                        manualParkingFields["spot"] = editSpotNumber
                    }
                    if editAreaCode != editAreaCodeInitial {
                        manualParkingFields["area"] = editAreaCode
                    }
                    let spot = manualParkingFields["spot"] ?? current["spot"]
                    let area = manualParkingFields["area"] ?? current["area"]
                    llmSpotNumber = spot?.isEmpty == false ? spot : nil
                    llmAreaCode = area?.isEmpty == false ? area : nil
                    // 樓層只喺**真係郁過**嗰陣先保存 —— 唔係嘅話，淨係改車位／區域，
                    // 一個默認 0 嘅樓層值會寫埋落去，B3 就咁變咗 G
                    if editFloorText != editFloorTextInitial {
                        let floorStr = ParkingFloorStore.cleanFloorText(editFloorText, coordinate: activeParkingPoint?.coordinate)
                        let idx = ParkingFloorStore.parseFloorIndex(editFloorText, coordinate: activeParkingPoint?.coordinate)
                        llmFloorText = floorStr
                        llmFloorIndex = idx ?? llmFloorIndex
                        parkingFloorStore.updateLLMData(
                            spotNumber: llmSpotNumber, areaCode: llmAreaCode,
                            floorText: llmFloorText, floorIndex: idx, userConfirmedFloor: true
                        )
                    } else {
                        if let point = activeParkingPoint { llmFloorText = point.llmFloorText }
                        parkingFloorStore.updateLLMData(
                            spotNumber: llmSpotNumber, areaCode: llmAreaCode,
                            floorText: llmFloorText, floorIndex: nil
                        )
                    }
                    saveParkingContributions()
                }
            )
        }
        .background {
            Color.clear.frame(width: 0, height: 0)
                .alert(String(localized: "確認覆蓋"), isPresented: $showParkingOverwriteAlert, presenting: parkingOverwrite) { proposal in
                    Button(String(localized: "保留原值"), role: .cancel) {
                        resolveParkingOverwrite(proposal, accepting: false)
                    }
                    Button(String(localized: "覆蓋"), role: .destructive) {
                        resolveParkingOverwrite(proposal, accepting: true)
                    }
                } message: { proposal in
                    let photoNumber = photoStorage.photos.firstIndex { $0.id == proposal.result.photoID }.map { $0 + 1 }
                    let heading = photoNumber.map { String(format: String(localized: "相片 %d"), $0) + "\n\n" } ?? ""
                    Text(heading + proposal.message)
                }
                .onChange(of: showParkingOverwriteAlert) { _, showing in
                    if !showing, let proposal = parkingOverwrite {
                        resolveParkingOverwrite(proposal, accepting: false)
                    }
                }
        }
        .overlay(alignment: .top) {
            if let p = tripToastPrediction {
                tripToast(prediction: p)
                    .padding(.top, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.spring(response: 0.4, dampingFraction: 0.8),
                               value: tripToastPrediction != nil)
            }
        }
    }

    // MARK: - Trip Predictor UI
    private func tripConfirmCard(prediction p: PendingTripPrediction, isManual: Bool) -> some View {
        let tint = Color(uiColor: .systemBlue)
        let content = VStack(alignment: .leading, spacing: 16) {
            Text("下一站").font(.title2.weight(.semibold))
            VStack(spacing: 8) {
                tripDestinationButton(p.predicted, primary: true, confidence: p.confidence, onward: p.twoStepAhead) {
                    dismissTripConfirm()
                    tripPredictor.applyUserFeedback(prediction: p, selected: p.primaryOption)
                    selectMapDestination(destinationManager.findOrCreateDestination(for: p.predicted))
                }
                ForEach(p.alternatives) { option in
                    tripDestinationButton(option.place) {
                        dismissTripConfirm()
                        tripPredictor.applyUserFeedback(prediction: p, selected: option)
                        selectMapDestination(destinationManager.findOrCreateDestination(for: option.place))
                    }
                }
            }

            Divider().overlay(.white.opacity(0.12))
            Button {
                dismissTripConfirm()
            } label: {
                Label("其他目的地", systemImage: "ellipsis.circle")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if !isManual { tripPredictor.postponeDeparturePrediction() }
                dismissTripConfirm()
            } label: {
                Label(isManual ? String(localized: "關閉") : String(localized: "暫未出發"),
                      systemImage: isManual ? "xmark.circle" : "pause.circle")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .foregroundStyle(.white.opacity(0.78))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(22)

        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .background(tint.opacity(0.16), in: .rect(cornerRadius: 30))
        .background(.black.opacity(0.65), in: .rect(cornerRadius: 30))
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
        .clipShape(.rect(cornerRadius: 30))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripPredictionCard")
    }

    private func tripDestinationButton(_ place: PlaceInfo, primary: Bool = false, confidence: Double? = nil,
                                       onward: PlaceInfo? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: primary ? "location.circle.fill" : "mappin.circle")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 5) {
                    Text(place.displayName).font(.body.weight(.semibold))
                    if let onward {
                        Text(String(localized: "之後可能去：") + onward.displayName)
                            .font(.footnote)
                            .foregroundStyle(primary ? .black.opacity(0.66) : .white.opacity(0.72))
                    }
                }
                Spacer(minLength: 4)
                if let confidence {
                    Text(confidence, format: .percent.precision(.fractionLength(0)))
                        .font(.footnote.monospacedDigit().weight(.semibold))
                        .accessibilityLabel(Text("信心度"))
                        .accessibilityValue(Text(confidence, format: .percent))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .foregroundStyle(primary ? .black : .white)
            .background(.white.opacity(primary ? 0.94 : 0.12), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private func dismissTripConfirm() {
        withAnimation(.easeInOut(duration: 0.18)) {
            tripConfirmPrediction = nil
            tripPredictionPreview = nil
        }
        tripPredictor.pendingConfirm = nil
    }

    // MARK: - Floor Curve Popup (Auto Garage Detection)

    private func handleVisitUpdates(_ visits: [LocationManager.VisitRecord]) {
        guard let lastVisit = visits.first?.validated(at: .now) else { return }
        guard !ParkingEntryClock.ignoresVisit(arrival: lastVisit.arrivalDate, dismissedThrough: parkingVisitsDismissedThrough) else { return }
        let placeName = VisitPlaceName.cleaned(lastVisit.address)

        if lastVisit.departureDate != nil {
            // 到訪結束：自動停止計時
            if timerRunning && lastKnownArrivalDate == lastVisit.arrivalDate {
                timerRunning = false
                parkingTimer?.invalidate()
                parkingTimer = nil
                stopParkingReminder()
                hasDeparted = true
                departureTime = lastVisit.departureDate
                showDepartedLabel = true
                clearParkingContributions()
                // 清理樓層曲線鎖定狀態
                parkingFloorStore.lastStationaryFix = nil
                // 系統自動偵測到離開 — 推送通知
                let content = UNMutableNotificationContent()
                if isNonAutomotiveArrival && !hasParkingSpotData {
                    content.title = String(localized: "Gorilla 記憶")
                    content.body = String(localized: "記憶已退出")
                } else {
                    content.title = String(localized: "Gorilla 記憶")
                    content.body = String(localized: "記憶已退出")
                }
                content.sound = UNNotificationSound(named: UNNotificationSoundName(SFXPreferences.parkingStatusFile(arrived: false)))
                let req = UNNotificationRequest(identifier: "parking-departed-\(UUID().uuidString)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showDepartedLabel = false
                    }
                }
                saveParkingState()
                WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
            }
            if hasDeparted, let dep = departureTime {
                departureElapsed = Date().timeIntervalSince(dep)
                departureElapsedTimer?.invalidate()
                refreshElapsedDisplayTimers()
            }
        } else {
            // 新的到訪：自動開始計時
            let newArrival = lastVisit.arrivalDate
            // Guard: if user manually departed, the old visit is still active — don't restart
            // unless this is genuinely a different arrival (new visit event)
            if manualDeparted && newArrival == parkingStartTime { return }
            if lastKnownArrivalDate != newArrival {
                manualParkingStartedAt = nil
                lastKnownArrivalDate = newArrival
                if parkingStartTime != newArrival {
                    parkingEntryTime = newArrival
                    resetParkingTimeAdjustment()
                }
                parkingStartTime = newArrival
                capsuleDuration = 0
                parkingElapsed = 0
                hasDeparted = false
                manualDeparted = false
                timerRunning = false
                departureElapsedTimer?.invalidate()
                departureElapsedTimer = nil
                startPersistentTimer()
                // 系統自動偵測到泊車 — 推送通知
                let content = UNMutableNotificationContent()
                if isNonAutomotiveArrival && !hasParkingSpotData {
                    content.title = String(localized: "Gorilla 記憶")
                    content.body = String(localized: "記憶已開啟")
                } else {
                    content.title = String(localized: "Gorilla 記憶")
                    content.body = String(localized: "記憶已開啟")
                }
                content.sound = UNNotificationSound(named: UNNotificationSoundName(SFXPreferences.parkingStatusFile(arrived: true)))
                let req = UNNotificationRequest(identifier: "parking-arrived-\(UUID().uuidString)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
                // 車藍牙斷聯：優化泊車點坐標 + 咪錶標注（每個斷聯事件只用一次）
                var carExitCoordinate: CLLocationCoordinate2D?
                if lastVisit.isAutomotive,
                   let exitEvent = locationManager.latestSettledCarExit(
                       near: CLLocationCoordinate2D(latitude: lastVisit.latitude, longitude: lastVisit.longitude),
                       around: lastVisit.arrivalDate
                   ) {
                    carExitCoordinate = exitEvent.coordinate
                    locationManager.markCarExitConsumed(exitEvent.id)
                }
                let meterAnnotation = meterManager.inferMeterAnnotation(
                    at: carExitCoordinate ?? CLLocationCoordinate2D(latitude: lastVisit.latitude, longitude: lastVisit.longitude),
                    navigationTargetID: meterRouteTarget?.id
                )
                parkingFloorStore.recordParkingPoint(from: lastVisit, defaultLotName: placeName,
                                                     preferredCoordinate: carExitCoordinate, meter: meterAnnotation)
                // Bug 1 修復：強制 SwiftUI 重新渲染地圖（確保停車點標記出現）
                parkingFloorStore.objectWillChange.send()
                // Show parking info on new arrival
                parkingInfoDisplayMode = true
                // 只有在用戶尚未手動拍照識別時才清除（避免覆蓋已有的泊車資訊）
                let hasExistingData = llmSpotNumber != nil || llmAreaCode != nil || llmFloorText != nil || llmFloorIndex != nil
                if !hasExistingData {
                    clearParkingContributions()
                }
            }
        }
    }

    private var floorCaptureEvents: some View {
        Color.clear.frame(width: 0, height: 0)
            .sheet(isPresented: $showCaptureReferenceFloor) { floorReferencePicker }
            .alert(String(localized: "樓層與上次不同"), isPresented: Binding(
                get: { parkingFloorStore.floorReview != nil },
                set: { _ in }
            )) {
                Button(String(localized: "這次停另一樓層"), role: .cancel) {
                    parkingFloorStore.resolveFloorReview(correctPrevious: false)
                }
                Button(String(localized: "上次記錯了，一併修正")) {
                    parkingFloorStore.resolveFloorReview(correctPrevious: true)
                }
                Button(String(localized: "這次選錯樓層")) {
                    correctingParkingFloorReview = parkingFloorStore.floorReview
                    parkingFloorStore.resolveFloorReview(correctPrevious: false)
                }
            } message: {
                if let review = parkingFloorStore.floorReview {
                    Text(String(format: String(localized: "上次是 %@，這次是 %@。"),
                        ParkingFloorStore.formatFloor(review.previousFloor, coordinate: review.coordinate),
                        ParkingFloorStore.formatFloor(review.selectedFloor, coordinate: review.coordinate)))
                }
            }
            .sheet(item: $correctingParkingFloorReview) { review in
                ParkingFloorCorrectionSheet(review: review) { floor in
                    parkingFloorStore.correctCurrentFloor(for: review, to: floor)
                    if floorCurveCaptureID == review.captureID {
                        floorCurveLockedFloor = floor
                    }
                }
            }
            .onReceive(parkingFloorStore.barometer.$stopConfirmationID.removeDuplicates()) { id in
                DispatchQueue.main.async {
                    guard parkingFloorStore.barometer.stopConfirmationID == id else { return }
                    withAnimation(.smooth(duration: 0.4)) { floorCurveStopConfirmationID = id }
                    if id != nil, !isFloorCurveInCapsule, !floorCurveLocked {
                        withAnimation(.smooth(duration: 0.4)) { isFloorCurveInCapsule = true }
                    }
                }
            }
            .onReceive(parkingFloorStore.barometer.$gatePassUntil.removeDuplicates()) { until in
                floorCurveGateTimer?.invalidate()
                withAnimation(.smooth(duration: 0.3)) { floorCurveGatePassUntil = until }
                if let until, until > Date() {
                    floorCurveGateTimer = Timer.scheduledTimer(withTimeInterval: until.timeIntervalSinceNow, repeats: false) { _ in
                        withAnimation(.smooth(duration: 0.3)) { floorCurveGatePassUntil = nil }
                    }
                }
            }
            .onReceive(parkingFloorStore.barometer.$captureID.removeDuplicates()) { id in
                DispatchQueue.main.async {
                    guard parkingFloorStore.barometer.captureID == id else { return }
                    if let id, parkingFloorStore.barometer.completedResult == nil, id != floorCurveCaptureID {
                        triggerFloorCurvePopup()
                    } else if id == nil, parkingFloorStore.barometer.completedResult == nil, isFloorCurveInCapsule {
                        if let until = parkingFloorStore.barometer.gatePassUntil, until > Date() {
                            let dismissedID = floorCurveCaptureID
                            floorCurveDismissTimer?.invalidate()
                            floorCurveDismissTimer = Timer.scheduledTimer(withTimeInterval: until.timeIntervalSinceNow, repeats: false) { _ in
                                guard floorCurveCaptureID == dismissedID else { return }
                                dismissFloorCurve()
                            }
                        } else {
                            dismissFloorCurve()
                        }
                    }
                }
            }
            .onReceive(parkingFloorStore.barometer.$samples.map { $0.last }.removeDuplicates()) { sample in
                if isInForeground, let sample { appendFloorCurveSample(sample) }
            }
            .onReceive(parkingFloorStore.barometer.$completedResult.map { $0?.id }.removeDuplicates()) { id in
                DispatchQueue.main.async {
                    guard parkingFloorStore.barometer.completedResult?.id == id else { return }
                    if let id, let result = parkingFloorStore.barometer.completedResult,
                       result.id == id, id == floorCurveCaptureID {
                        lockFloorCurve(result: result)
                    } else if id == nil, floorCurveLocked, isFloorCurveInCapsule {
                        dismissFloorCurve()
                    }
                }
            }
    }

    private func startFloorCurveDetection() {
        let barometer = parkingFloorStore.barometer
        if let id = barometer.captureID, id != floorCurveCaptureID, barometer.completedResult == nil {
            triggerFloorCurvePopup()
        }
        if let result = barometer.completedResult, result.id == floorCurveCaptureID, !floorCurveLocked {
            lockFloorCurve(result: result)
        }
    }

    private var floorReferencePicker: some View {
        ParkingReferenceFloorView(barometer: parkingFloorStore.barometer)
        .presentationDetents([.medium])
    }

    private func stopFloorCurveDetection() {
        floorCurveGateTimer?.invalidate()
        floorCurveGateTimer = nil
        floorCurveGatePassUntil = nil
        floorCurveDismissTimer?.invalidate()
        floorCurveDismissTimer = nil
    }

    @discardableResult
    private func triggerFloorCurvePopup() -> Bool {
        let barometer = parkingFloorStore.barometer
        guard let id = barometer.captureID else { return false }
        floorCurveDismissTimer?.invalidate()
        floorCurveCaptureID = id
        floorCurveLastSampleDate = nil
        floorCurveBaseAltitude = barometer.captureReferenceAltitude ?? barometer.samples.first?.relativeAltitude ?? 0
        floorCurveHistory = [0]
        floorCurveHorizontalPositions = [0]
        floorCurveLocked = false
        floorCurveConfirmed = false
        floorCurveLockedFloor = 0
        floorCurveStopConfirmationID = nil
        floorCurveLockAnimating = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            isFloorCurveInCapsule = true
        }
        sfxPlayer.playFloorCurveAppear()
        return true
    }

    private func appendFloorCurveSample(_ sample: BarometerSample) {
        guard !floorCurveLocked,
              floorCurveCaptureID == parkingFloorStore.barometer.captureID,
              floorCurveLastSampleDate.map({ sample.timestamp > $0 }) ?? true else { return }
        let interval = floorCurveLastSampleDate.map { sample.timestamp.timeIntervalSince($0) } ?? 0
        if floorCurveLastSampleDate == nil {
            floorCurveBaseAltitude = parkingFloorStore.barometer.captureReferenceAltitude ?? sample.relativeAltitude
        }
        floorCurveLastSampleDate = sample.timestamp
        let distance = max(0, sample.speedKmh) / 3.6 * min(2, interval)
        let x = (floorCurveHorizontalPositions.last ?? 0) + CGFloat(distance) * 0.95
        withAnimation(.easeInOut(duration: 0.2)) {
            floorCurveHistory.append(CGFloat(sample.relativeAltitude - floorCurveBaseAltitude))
            floorCurveHorizontalPositions.append(x)
            if floorCurveHistory.count > 900 {
                floorCurveHistory.removeFirst()
                floorCurveHorizontalPositions.removeFirst()
            }
        }
    }

    private func lockFloorCurve(result: ParkingAltitudeResult) {
        guard !floorCurveLocked else { return }
        let coordinate = result.latitude.flatMap { lat in result.longitude.map {
            CLLocationCoordinate2D(latitude: lat, longitude: $0)
        }} ?? locationManager.mapReferenceLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: 22.3, longitude: 114.17)
        let estimated = parkingFloorStore.estimatedFloor(near: coordinate, delta: result.deltaMeters,
                                                       referenceFloor: result.referenceFloorIndex ?? 0)
        floorCurveLockedFloor = result.selectedFloor ?? max(-10, min(30, estimated))
        floorCurveLocked = true
        floorCurveStopConfirmationID = nil
        parkingFloorStore.saveCapturedFloor(captureID: result.id, floor: floorCurveLockedFloor,
                                            userConfirmed: false)
        withAnimation(.easeInOut(duration: 0.5)) { floorCurveLockAnimating = true }
    }

    private func changeCapturedFloor(_ floor: Int) {
        guard let id = floorCurveCaptureID else { return }
        withAnimation(.smooth(duration: 0.25)) { floorCurveLockedFloor = floor }
        parkingFloorStore.saveCapturedFloor(captureID: id, floor: floor, userConfirmed: true)
    }

    private func confirmCapturedFloor(manual: Bool) {
        guard let id = floorCurveCaptureID, !floorCurveConfirmed else { return }
        parkingFloorStore.saveCapturedFloor(captureID: id, floor: floorCurveLockedFloor,
                                            userConfirmed: manual)
        if manual { sfxPlayer.playFloorCurveLocked() }
        parkingFloorStore.requestFloorReview(captureID: id)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { floorCurveConfirmed = true }
        floorCurveDismissTimer?.invalidate()
        floorCurveDismissTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in
            guard floorCurveCaptureID == id else { return }
            dismissFloorCurve()
        }
    }

    private func confirmVehicleParked(promptID: UUID) {
        guard let id = floorCurveCaptureID else { return }
        parkingFloorStore.barometer.confirmParking(captureID: id, promptID: promptID)
    }

    private func continueFloorSampling(promptID: UUID) {
        guard let id = floorCurveCaptureID else { return }
        parkingFloorStore.barometer.deferParkingConfirmation(captureID: id, promptID: promptID)
    }

    // MARK: - 光效動畫

    /// 光效完成動畫：上升 + 到頂後自動消失
    private func animateLightEffectToFull() {
        lightEffectDismissWorkItem?.cancel()
        lightEffectIsFadingOut = false
        lightEffectFadeProgress = 0
        lightEffectProgress = 0

        // 直接啟動上升動畫（2秒）
        withAnimation(.timingCurve(0.25, 0.1, 0.2, 1.0, duration: 2.0)) {
            lightEffectProgress = 1.0
        }

        // 到頂後 1 秒自動消失（淡出 0.8 秒）
        let workItem = DispatchWorkItem { [self] in
            withAnimation(.easeOut(duration: 0.8)) {
                lightEffectIsFadingOut = true
                lightEffectFadeProgress = 1.0
            }
            // 消失後重置
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [self] in
                lightEffectProgress = 0
                lightEffectIsFadingOut = false
                lightEffectFadeProgress = 0
            }
        }
        lightEffectDismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: workItem)
    }

    /// 光效收回動畫（下滑收回時，超慢柔和）
    private func animateLightEffectRetract() {
        lightEffectDismissWorkItem?.cancel()
        lightEffectIsFadingOut = false
        lightEffectFadeProgress = 0

        // 超慢收回：2.5 秒
        withAnimation(.timingCurve(0.08, 0.0, 0.15, 1.0, duration: 2.5)) {
            lightEffectProgress = 0
        }
    }

    /// 關閉彈窗
    private func dismissFloorCurve() {
        let dismissedID = floorCurveCaptureID
        floorCurveDismissTimer?.invalidate()
        floorCurveDismissTimer = nil
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            isFloorCurveInCapsule = false
            isCapsuleExpanded = true
        }
        // 光效收回（暫時移除）
        // animateLightEffectRetract()
        // 重置
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard floorCurveCaptureID == dismissedID, !isFloorCurveInCapsule else { return }
            if !parkingFloorStore.barometer.isUpdating || parkingFloorStore.barometer.captureID != dismissedID {
                floorCurveHistory = []
                floorCurveHorizontalPositions = []
            }
            floorCurveLocked = false
            floorCurveConfirmed = false
            floorCurveLockAnimating = false
        }
    }

    /// 膠囊內嘅樓層探測內容
    private var floorCaptureStopStatus: (title: String, seconds: Int?)? {
        let barometer = parkingFloorStore.barometer
        if let until = floorCurveGatePassUntil, until > Date() {
            return (String(localized: "經過閘機"), nil)
        }
        guard let since = barometer.stationarySince, let last = barometer.samples.last else { return nil }
        let elapsed = last.timestamp.timeIntervalSince(since)
        if elapsed < ParkingAltitudeCapture.briefStopSeconds {
            return (String(localized: "短暫停頓"), max(1, Int(ceil(ParkingAltitudeCapture.briefStopSeconds - elapsed))))
        }
        if elapsed < ParkingAltitudeCapture.stableStopSeconds {
            return (String(localized: "確認停泊"), max(1, Int(ceil(ParkingAltitudeCapture.stableStopSeconds - elapsed))))
        }
        if floorCurveStopConfirmationID != nil { return nil }
        return (String(localized: "繼續探測"), nil)
    }

    private var floorCurveAxisHeights: [(floor: Int, height: CGFloat)] {
        guard let coordinate = locationManager.mapReferenceLocation?.coordinate else { return [] }
        return parkingFloorStore.floorHeightProfiles(near: coordinate,
            referenceFloor: parkingFloorStore.barometer.referenceFloorIndex)
            .map { (floor: $0.floor, height: CGFloat($0.height)) }
    }

    private var floorCurveCapsuleContent: some View {
        let accentColor: Color = (floorCurveHistory.last ?? 0) < 0 ? .blue : .green
        let barometer = parkingFloorStore.barometer
        let currentAlt = barometer.samples.last?.relativeAltitude ?? 0
        let relativeAlt = currentAlt - floorCurveBaseAltitude

        return VStack(spacing: 4) {
            // 頂部：返回 + 樓層探測 + 車 icon + 樓層 + 方向
            HStack {
                Button(action: {
                    dismissFloorCurve()
                }) {
                    Image(systemName: "chevron.left.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(capsuleTextColor(opacity: 0.8))
                }
                Button { showCaptureReferenceFloor = true } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(localized: "樓層探測"))
                            .font(.system(size: 20, weight: .bold))
                        Text(String(format: String(localized: "起點 %@"),
                            ParkingFloorStore.formatFloor(barometer.referenceFloorIndex)))
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(capsuleTextColor())
                }
                .buttonStyle(.plain)
                .disabled(floorCurveLocked)
                Spacer()
                HStack(spacing: 6) {
                    if !floorCurveLocked, let status = floorCaptureStopStatus {
                        Text(status.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if let seconds = status.seconds {
                        Text("(\(seconds)s)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.smooth(duration: 0.3), value: seconds)
                        }
                    } else {
                    Text(floorCurveLocked ? ParkingFloorStore.formatFloor(floorCurveLockedFloor) : String(format: "%+.1fm", relativeAlt))
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.2), value: floorCurveLocked)
                        .scaleEffect(floorCurveLocked ? 1.05 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: floorCurveLocked)
                    }

                    if floorCurveConfirmed {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.teal)
                            .transition(.scale.combined(with: .opacity))
                            .blur(radius: floorCurveLockAnimating ? 0 : 6)
                            .opacity(floorCurveLockAnimating ? 1 : 0)
                        FloorConventionBadge(compact: true)
                    }
                }
                if floorCurveConfirmed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.teal)
                        .symbolEffect(.bounce, value: floorCurveLocked)
                        .blur(radius: floorCurveLockAnimating ? 0 : 6)
                        .opacity(floorCurveLockAnimating ? 1 : 0)
                } else if !floorCurveLocked {
                    Image(systemName: relativeAlt < 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            // 曲線區域
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                ZStack {
                    if floorCurveHistory.count <= 1 {
                        ZStack {
                            Circle()
                                .fill(accentColor.opacity(0.15))
                                .frame(width: 24, height: 24)
                            Image(systemName: "car.side.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(accentColor)
                                .scaleEffect(x: -1)
                        }
                        .position(x: 18, y: h / 2)
                    } else {
                        InlineCurveContent(
                            history: floorCurveHistory,
                            horizontalPositions: floorCurveHorizontalPositions,
                            w: w, h: h,
                            accentColor: accentColor,
                            carIconName: "car.side.fill",
                            floorHeights: floorCurveAxisHeights,
                            referenceFloor: barometer.referenceFloorIndex
                        )
                    }
                }
            }
            .frame(height: 110)
            .padding(.horizontal, 8)
            .background(accentColor.opacity(0.1))
            .cornerRadius(12)
            .blur(radius: floorCurveLocked ? (floorCurveLockAnimating ? 4 : 0)
                  : floorCurveStopConfirmationID != nil ? 4 : 0)
            .animation(.easeInOut(duration: 0.4), value: floorCurveLockAnimating)
            .animation(.smooth(duration: 0.4), value: floorCurveStopConfirmationID)
            .padding(.horizontal, 12)
            .overlay {
                if let promptID = floorCurveStopConfirmationID, !floorCurveLocked {
                    ParkingStopConfirmationView(
                        onContinue: { continueFloorSampling(promptID: promptID) },
                        onConfirm: { confirmVehicleParked(promptID: promptID) }
                    )
                    .id(promptID)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if floorCurveLocked {
                    FloorCaptureConfirmationView(
                        initialFloor: floorCurveLockedFloor,
                        confirmed: floorCurveConfirmed,
                        onChange: changeCapturedFloor,
                        onConfirm: confirmCapturedFloor
                    )
                    .id(floorCurveCaptureID)
                    .blur(radius: floorCurveLockAnimating ? 0 : 8)
                    .opacity(floorCurveLockAnimating ? 1 : 0)
                    .transition(.opacity)
                }
            }

            // 速度 + 地址 + 剩餘時間（同擴展態佈局）
            HStack(alignment: .lastTextBaseline) {
                Text("\(Int(speedUnit.value(fromKmh: locationManager.smoothedSpeed))) \(speedUnit.symbol)")
                    .font(.body.bold())
                    .foregroundStyle(capsuleTextColor(opacity: 0.6))
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.3), value: Int(locationManager.smoothedSpeed))
                    .monospacedDigit()
                    .padding(.leading, 5)
                Spacer()
                Text(displayAddress)
                    .font(.body.bold())
                    .foregroundStyle(capsuleTextColor())
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.4), value: displayAddress)
                Spacer()
                Text(etaText ?? "--")
                    .font(.body.bold())
                    .foregroundStyle(capsuleTextColor(opacity: 0.6))
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.15), value: etaText ?? "--")
                    .monospacedDigit()
                    .frame(minWidth: 60, alignment: .trailing)
                    .padding(.trailing, 5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

        }
    }

    /// 彈窗卡片
    private func floorCurvePopupCard(geoWidth: CGFloat) -> some View {
        let accentColor: Color = (floorCurveHistory.last ?? 0) < 0 ? .blue : .green
        let barometer = parkingFloorStore.barometer
        let currentAlt = barometer.samples.last?.relativeAltitude ?? 0
        let relativeAlt = currentAlt - floorCurveBaseAltitude

        return VStack(spacing: 10) {
            // 頂部：車 icon + 樓層 + 方向
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(accentColor.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(accentColor)
                        .scaleEffect(x: -1)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("樓層探測")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Text(floorCurveLocked ? ParkingFloorStore.formatFloor(floorCurveLockedFloor) : String(format: "%+.1fm", relativeAlt))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                            .contentTransition(.numericText())
                            .animation(.easeInOut(duration: 0.2), value: floorCurveLocked)
                            .scaleEffect(floorCurveLocked ? 1.05 : 1.0)
                            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: floorCurveLocked)

                        if floorCurveLocked {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.teal)
                                .transition(.scale.combined(with: .opacity))
                            FloorConventionBadge(compact: true)
                        }
                    }
                }

                Spacer()

                if floorCurveLocked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.teal)
                        .symbolEffect(.bounce, value: floorCurveLocked)
                } else {
                    Image(systemName: relativeAlt < 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(accentColor)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)

            // 曲線區域
            floorCurveArea(accentColor: accentColor)
                .frame(height: 100)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(accentColor.opacity(0.1))
                .cornerRadius(14)
                .padding(.horizontal, 14)

            // 鎖定後顯示確認訊息
            if floorCurveLocked {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.teal)
                    Text("已鎖定樓層")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            Spacer().frame(height: floorCurveLocked ? 0 : 4)
        }
        .frame(maxWidth: 340)
        .background(
            RoundedRectangle(cornerRadius: 28)
                .fill(Color(.secondarySystemBackground))
        )
        .cornerRadius(28)
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .overlay(
            RoundedRectangle(cornerRadius: 28)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    /// 曲線區域
    private func floorCurveArea(accentColor: Color) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                if floorCurveHistory.count <= 1 {
                    // 只有一個初始點：顯示車喺左邊
                    ZStack {
                        Circle()
                            .fill(accentColor.opacity(0.15))
                            .frame(width: 28, height: 28)
                        Image(systemName: "car.side.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accentColor)
                            .scaleEffect(x: -1)
                    }
                    .position(x: 20, y: h / 2)
                } else {
                    InlineCurveContent(
                        history: floorCurveHistory,
                        horizontalPositions: floorCurveHorizontalPositions,
                        w: w, h: h,
                        accentColor: accentColor,
                        carIconName: "car.side.fill"
                    )
                }
            }
        }
    }

    // MARK: - Recognized Info Overlay
    private func recognizedInfoOverlay(info: ParkingRecognizedInfo) -> some View {
        let items = info.relevantItems
        let hasContent = !items.isEmpty || info.floorText != nil
        return Group {
            if hasContent {
                VStack(spacing: 4) {
                    // Show each relevant item with appropriate icon
                    ForEach(Array(items.prefix(4).enumerated()), id: \.offset) { _, item in
                        HStack(spacing: 6) {
                            if Self.isFloorText(item) {
                                Image(systemName: "building.2.fill")
                                    .font(.system(size: 10))
                            } else if Self.isSpotNumberText(item) {
                                Image(systemName: "car.fill")
                                    .font(.system(size: 10))
                            } else {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: 10))
                            }
                            Text(item)
                                .font(.system(size: 14, weight: .bold))
                        }
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.black.opacity(0.55))
                )
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
            }
        }
    }

    private static func isFloorText(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasPrefix("b") || lower.hasPrefix("lg") || lower.hasPrefix("ug") ||
               lower.contains("樓") || lower.contains("層") || lower.contains("地下")
    }

    private static func isSpotNumberText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let regex = try? NSRegularExpression(pattern: "^\\d{1,5}$"),
           regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: trimmed.utf16.count)) != nil {
            return true
        }
        return false
    }

    // MARK: - Recognizing Loading Indicator
    private var recognizingIndicator: some View {
        HStack(spacing: 6) {
            ProgressView()
                .scaleEffect(0.7)
                .tint(.white)
            Text(String(localized: "識別中..."))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.5))
        )
    }

    @ViewBuilder
    private func tripToast(prediction p: PendingTripPrediction) -> some View {
        let confidencePct = Int((p.confidence * 100).rounded())
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 18).weight(.bold))
                .foregroundStyle(Color.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "自動切換目的地：") + "\(p.predicted.displayName)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                let extra = p.twoStepAhead.map { "  · " + String(localized: "之後可能去：") + $0.displayName } ?? ""
                Text(String(localized: "信心") + "\(confidencePct)%" + String(localized: " · 樣本 ") + "\(p.totalSamples)" + extra)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 520)
        .background(
            RoundedRectangle(cornerRadius: 22)
                .fill(Color.black.opacity(0.55))
        )
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .padding(.horizontal, 20)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }

    // MARK: - Address Capsule
    private var restingAddressCapsuleHeight: CGFloat {
        if boundaryDrawLot != nil { return boundaryToolbarHeight }
        if isParkingMemoryExpanded { return parkingMemoryUsesLandscapeLayout ? 296 : 495 }
        if isFloorCurveInCapsule { return 210 }
        return isCapsuleExpanded ? AddressCapsuleDragGeometry.expandedHeight : AddressCapsuleDragGeometry.compactHeight
    }

    private var addressCapsuleHeight: CGFloat {
        guard boundaryDrawLot == nil, !isParkingMemoryExpanded, !isFloorCurveInCapsule, !reduceMotion else {
            return restingAddressCapsuleHeight
        }
        guard isResizingAddressCapsule else { return restingAddressCapsuleHeight }
        return AddressCapsuleDragGeometry.height(fromExpanded: isCapsuleExpanded, upwardDrag: capsuleUpwardDrag)
    }

    private var addressCapsule: some View {
        let displayedHeight = addressCapsuleHeight
        let isAddressFace = boundaryDrawLot == nil && !isParkingMemoryExpanded && !isFloorCurveInCapsule
        let height = isAddressFace ? AddressCapsuleDragGeometry.layoutHeight(for: displayedHeight) : displayedHeight
        let progress = AddressCapsuleDragGeometry.expansion(at: height)
        let compactWidth: CGFloat = isLandscape ? 280 : 270
        let expandedWidth = HomeMapSurfaceMotion.capsuleSize.width
        let width: CGFloat = {
            if boundaryDrawLot != nil { return min(370, UIScreen.main.bounds.width - 32) }
            if isParkingMemoryExpanded { return parkingMemoryUsesLandscapeLayout ? 525 : 370 }
            return compactWidth + (expandedWidth - compactWidth) * progress
        }()
        let isDrawingBoundary = boundaryDrawLot != nil
        let cornerRadius = isDrawingBoundary ? 34 : 22 + 12 * progress
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let capsule = addressCapsuleContent(progress: progress, height: height, compactWidth: compactWidth)
        .frame(width: width, height: height, alignment: isDrawingBoundary || isParkingMemoryExpanded ? .center : .bottom)
        .background { orbBackground }
        .modifier(GorillaCapsuleGlass(cornerRadius: cornerRadius))
        .overlay {
            shape.fill(Color.black.opacity(darkKnightMode ? 0.3 : 0))
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("homeAddressCapsule")
        .scaleEffect(displayedHeight / height, anchor: .bottom)
        .modifier(AddressCapsuleTapPulse(trigger: capsuleTapPulse))
        .animation(.spring(response: 0.6, dampingFraction: 0.78), value: isParkingMemoryExpanded)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: isFloorCurveInCapsule)
        .animation(.spring(response: 0.6, dampingFraction: 0.78), value: boundaryDrawLot?.id)
        .animation(.smooth(duration: 0.25), value: boundaryToolbarHeight)
        .highPriorityGesture(
            addressCapsuleGesture,
            including: boundaryDrawLot == nil && !isParkingMemoryExpanded ? .all : .subviews
        )
        .onChange(of: isDraggingAddressCapsule) { _, dragging in
            if !dragging, capsuleSwipe != nil {
                settleAddressCapsule(expanded: isCapsuleExpanded)
            }
        }
        .onTapGesture {
            guard boundaryDrawLot == nil, !isParkingMemoryExpanded, !isFloorCurveInCapsule,
                  capsuleSwipe == nil, capsuleTransitionID == nil else { return }
            if !isCapsuleExpanded { advanceCompactSlot(manually: true) }
            if !reduceMotion { capsuleTapPulse &+= 1 }
        }

        return capsule
        .onChange(of: showDepartedLabel) { _, _ in
            if isCapsuleExpanded {
                updateVisitStatus()
            }
        }
        .onChange(of: visitStatus) { oldStatus, newStatus in
            guard hasCompletedInitialStatusHydration else { return }
            if newStatus == "已停留", oldStatus != "已停留" {
                sfxPlayer.playEnterStationary()
            } else if newStatus == "已開車", oldStatus != "已開車" {
                playEnterDrivingSFX()
            } else if newStatus == "已步行", oldStatus != "已步行" {
                playEnterDrivingSFX()  // 步行也用開車音效（移動狀態切換）
            } else if newStatus == "已騎車", oldStatus != "已騎車" {
                playEnterDrivingSFX()  // 騎車也用開車音效（移動狀態切換）
            }
            guard hasDeparted else {
                stopStationaryTimer()
                syncLiveActivity()
                return
            }
            if newStatus == "已停留", oldStatus != "已停留" {
                stationaryTrackingTrigger &+= 1
                northOverrideTrackingToken &+= 1
                startStationaryTimer()
            } else if newStatus != "已停留", oldStatus == "已停留" {
                stopStationaryTimer()
            }
            syncLiveActivity()
        }
        .onChange(of: preDepartureDriving) { _, driving in
            if driving { playEnterDrivingSFX() }
        }
        .onChange(of: locationManager.speed) { _, newSpeed in
            // 時速 0→5+ 觸發開車音效（平時變成開車中嘅識別邏輯），每次一下；
            // 要先回到 0 先會重新武裝，配合 10 秒冷卻避免塞車起步太嘈
            if newSpeed < 0.5 {
                speedBelowDrivingTrigger = true
            } else if newSpeed >= 5, speedBelowDrivingTrigger {
                speedBelowDrivingTrigger = false
                playEnterDrivingSFX()
            }
        }
        .onChange(of: hasDeparted) { _, departed in
            if !departed {
                stopStationaryTimer()
            }
        }
        .onChange(of: isCapsuleExpanded) { _, expanded in
            if expanded, markerOverview.mode == .airport {
                settleAddressCapsule(expanded: false)
                return
            }
            if expanded {
                stopCompactRotation()
            } else if !isParkingMemoryExpanded {
                startCompactRotation(openingByState: true)
            }
        }
        .onChange(of: isParkingMemoryExpanded) { _, expanded in
            if expanded {
                stopCompactRotation()
            } else if !isCapsuleExpanded {
                startCompactRotation(openingByState: true)
            }
        }
        .onAppear {
            startCompactRotation(openingByState: true)
        }
    }

    private var addressCapsuleGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($isDraggingAddressCapsule) { _, active, _ in active = true }
            .onChanged(updateAddressCapsuleSwipe)
            .onEnded(endAddressCapsuleSwipe)
    }

    private func updateAddressCapsuleSwipe(_ value: DragGesture.Value) {
        guard markerOverview.mode != .airport, boundaryDrawLot == nil, !isParkingMemoryExpanded else { return }
        let y = value.translation.height
        if capsuleSwipe == nil {
            if abs(y) <= abs(value.translation.width) {
                capsuleSwipe = .ignored
            } else if isFloorCurveInCapsule {
                capsuleSwipe = y > 0 ? .hideFloor : .ignored
            } else {
                capsuleSwipe = .resize
                frozenCompactStatus = compactStatusDuration
            }
        }
        if isResizingAddressCapsule, !reduceMotion {
            capsuleUpwardDrag = -y
        }
    }

    private func endAddressCapsuleSwipe(_ value: DragGesture.Value) {
        guard let swipe = capsuleSwipe, swipe != .ignored,
              markerOverview.mode != .airport, boundaryDrawLot == nil, !isParkingMemoryExpanded else {
            clearAddressCapsuleSwipe()
            return
        }
        let upward = AddressCapsuleDragGeometry.commitsSwipe(distance: -value.translation.height,
                                                             projected: -value.predictedEndTranslation.height)
        let downward = AddressCapsuleDragGeometry.commitsSwipe(distance: value.translation.height,
                                                               projected: value.predictedEndTranslation.height)
        if swipe == .hideFloor {
            clearAddressCapsuleSwipe()
            if downward { dismissFloorCurve() }
            return
        }
        if isCapsuleExpanded, upward, triggerFloorCurvePopup() {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                isCapsuleExpanded = false
                clearAddressCapsuleSwipe()
            }
            return
        }

        let expanded = isCapsuleExpanded ? !downward : upward
        settleAddressCapsule(expanded: expanded, velocity: value.velocity.height)
    }

    private func clearAddressCapsuleSwipe() {
        capsuleSwipe = nil
        capsuleUpwardDrag = 0
        frozenCompactStatus = nil
    }

    private func settleAddressCapsule(expanded: Bool, velocity: CGFloat = 0, onRight: Bool? = nil) {
        let opening = expanded && !isCapsuleExpanded
        let targetOnRight = expanded && (onRight ?? capsuleOnRight)
        guard expanded != isCapsuleExpanded || isResizingAddressCapsule || targetOnRight != capsuleOnRight else {
            clearAddressCapsuleSwipe()
            return
        }

        let targetHeight = expanded ? AddressCapsuleDragGeometry.expandedHeight : AddressCapsuleDragGeometry.compactHeight
        let remainingHeight = targetHeight - addressCapsuleHeight
        let springVelocity = isResizingAddressCapsule && abs(remainingHeight) > 8
            ? Double(min(2.5, max(-2.5, -velocity / remainingHeight))) : 0
        let animation: Animation? = reduceMotion ? nil : .interpolatingSpring(
            duration: opening ? 0.50 : 0.46,
            bounce: capsuleAnimationStyle == 1 ? 0.43 : 0.24,
            initialVelocity: springVelocity
        )
        let transition = UUID()
        capsuleTransitionID = transition
        withAnimation(animation, completionCriteria: .removed) {
            isCapsuleExpanded = expanded
            capsuleOnRight = targetOnRight
            clearAddressCapsuleSwipe()
        } completion: {
            guard capsuleTransitionID == transition else { return }
            capsuleTransitionID = nil
            if opening, isCapsuleExpanded {
                updateVisitStatus()
                refreshETA()
            }
        }
    }

    // Keep each face at its resting layout while the shell changes size.
    private func addressCapsuleContent(progress: CGFloat, height: CGFloat, compactWidth: CGFloat) -> some View {
        let showsBothFaces = !reduceMotion && (isResizingAddressCapsule || capsuleTransitionID != nil)
        let expandedHeight = AddressCapsuleDragGeometry.expandedHeight
        let contentScale = min(1, max(0.44, height / expandedHeight))
        return ZStack(alignment: .bottom) {
            if boundaryDrawLot != nil {
                AnyView(boundaryDrawCapsuleContent.transition(AnyTransition.blurFade))
            } else if isParkingMemoryExpanded {
                AnyView(addressCapsuleParkingMemory)
            } else if isFloorCurveInCapsule {
                AnyView(addressCapsuleFloorCurve)
            } else {
                if isCapsuleExpanded || showsBothFaces {
                    addressCapsuleExpanded
                        .frame(width: HomeMapSurfaceMotion.capsuleSize.width,
                               height: expandedHeight)
                        .scaleEffect(contentScale, anchor: .bottom)
                        .opacity(min(1, max(0, (progress - 0.33) / 0.67)))
                        .allowsHitTesting(isCapsuleExpanded && !isResizingAddressCapsule)
                        .accessibilityHidden(!isCapsuleExpanded)
                        .transition(.opacity)
                }
                if !isCapsuleExpanded || showsBothFaces {
                    addressCapsuleCompact
                        .frame(width: compactWidth, height: AddressCapsuleDragGeometry.compactHeight)
                        .opacity(min(1, max(0, (0.58 - progress) / 0.58)))
                        .allowsHitTesting(!isCapsuleExpanded && !isResizingAddressCapsule)
                        .accessibilityHidden(isCapsuleExpanded)
                        .transition(.opacity)
                }
            }
        }
    }

    private var addressCapsuleParkingMemory: some View {
        parkingMemoryContent
            .transition(.opacity)
            .modifier(ParkingRecognitionInfoAlert(
                isPresented: $showRecognitionLogicAlert,
                message: buildRecognitionLogicText() + (llmRawResult.map { "\n\n" + $0 } ?? ""),
                onEdit: { openSpotEditor() },
                onClear: {
                    withAnimation(.easeInOut(duration: 0.4)) { clearParkingContributions() }
                },
                onConfirm: {}
            ))
            .modifier(VLMActionPrompt(isPresented: $showLLMActionPrompt, shortcutName: llmShortcutName,
                photoNumber: photoStorage.photos.firstIndex(where: { $0.id == shortcutPhotoID }).map { $0 + 1 },
                onReady: { startLLMPollingAfterAction() }, onCancel: { skipShortcutPhoto() }))
    }

    private var addressCapsuleFloorCurve: some View {
        floorCurveCapsuleContent
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(AnyTransition.blurFade)
    }

    private var addressCapsuleExpanded: some View {
        expandedContent
            .id(parkingStartTime)
    }

    private var addressCapsuleCompact: some View {
        let addressReveal = locationManager.currentAddress.isEmpty ? 0 : addressRevealProgress
        return ZStack {
            RoseFourView(
                loop: roseLoopSpeed,
                opacity: roseOpacity * (1 - addressReveal),
                blurRadius: roseBlurRadius + 20 * addressReveal
            )
            .frame(width: 50, height: 50)
            .padding(.horizontal, 6)

            ZStack {
                if compactSlot == .status {
                    HStack(spacing: 8) {
                        Text(compactStatusTitle)
                            .font(.body.bold())
                            .foregroundStyle(capsuleTextColor(opacity: 0.85))
                        Text(frozenCompactStatus ?? compactStatusDuration)
                            .font(.body.bold())
                            .foregroundStyle(capsuleTextColor())
                            .contentTransition(.numericText())
                            .animation(isResizingAddressCapsule ? nil : .easeInOut(duration: 0.15), value: compactStatusTickValue)
                            .monospacedDigit()
                    }
                    .transition(.blurReplace())
                } else if compactSlot == .speed {
                    HStack(spacing: 16) {
                        Text("\(Int(speedUnit.value(fromKmh: locationManager.smoothedSpeed))) \(speedUnit.symbol)")
                            .font(.body.bold())
                            .foregroundStyle(capsuleTextColor())
                            .contentTransition(.numericText())
                            .monospacedDigit()
                            .animation(.easeInOut(duration: 0.3), value: Int(locationManager.smoothedSpeed))
                        if let eta = drivingETASeconds {
                            Text(formatCompactETA(eta))
                                .font(.body.bold())
                                .foregroundStyle(capsuleTextColor())
                                .contentTransition(.numericText())
                        }
                    }
                    .transition(.blurReplace())
                } else {
                    Text(displayAddress)
                        .font(.body.bold())
                        .foregroundStyle(capsuleTextColor())
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .transition(.blurReplace())
                        .id(showPOIName)  // 觸發 transition
                }
            }
            .opacity(addressReveal)
            .blur(radius: 20 * (1 - addressReveal))
        }
    }

    private var effectiveOrbOpacity: Double {
        if fMode { return 0 }
        let showCapsuleOrbs = orbMasterEnabled && orbCapsule
        if !orbMasterEnabled { return 0 }
        if isParkingMemoryExpanded { return orbParkingMemory ? 0.5 : 0 }
        if isCapsuleExpanded { return orbExpanded ? 0.5 : 0 }
        return showCapsuleOrbs ? 1.0 : 0
    }

    /// 根據 orbColorPreset 返回三顆圓球嘅 hex 顏色
    private func orbPresetColors() -> [(hex: String, opacity: Double)] {
        if colorGroup == .m3Concept {
            return [(M3ConceptPalette.orange, 0.35), (M3ConceptPalette.yellow, 0.2), (M3ConceptPalette.gray, 0.3)]
        }
        switch orbColorPreset {
        case 1: // 動態橙：隨時速變化，越快越橙紅
            let kmh = max(0, locationManager.speed)  // locationManager.speed 已係 km/h
            // 低速(0-60): 橙色 FF8C00 → 中速(60-120): 深橙 FF6B00 → 高速(120+): 紅橙 FF4500
            let t = min(max((kmh - 30) / 90, 0), 1)  // 30kmh=0, 120kmh=1
            let hex: String
            if t < 0.5 {
                // FF8C00 → FF6B00
                let u = t * 2
                let r = 255, g = Int(140 - 33 * u), b = 0
                hex = String(format: "%02X%02X%02X", r, g, b)
            } else {
                // FF6B00 → FF4500
                let u = (t - 0.5) * 2
                let r = 255, g = Int(107 - 38 * u), b = 0
                hex = String(format: "%02X%02X%02X", r, g, b)
            }
            return [(hex, 0.35), ("5CAEB7", 0.3), ("0098FF", 0.3)]
        case 2: // #9BF783
            return [("9BF783", 0.3), ("5CAEB7", 0.3), ("0098FF", 0.3)]
        case 3: // #99E695
            return [("99E695", 0.3), ("5CAEB7", 0.3), ("0098FF", 0.3)]
        case 4: // #97D5AB
            return [("97D5AB", 0.3), ("5CAEB7", 0.3), ("0098FF", 0.3)]
        default: // 0 = 金黃色（預設）
            return [("BEBC3F", 0.3), ("5CAEB7", 0.3), ("0098FF", 0.3)]
        }
    }

    private var orbBackgroundColor: Color {
        let opacity = effectiveOrbOpacity
        if opacity <= 0 { return Color.black.opacity(0.92) }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(Color.black.opacity(0.4)).getRed(&r, green: &g, blue: &b, alpha: nil)
        var rr = r, gg = g, bb = b
        let orbColors = orbPresetColors().map { (UIColor(hex: $0.hex), $0.opacity) }
        for (uc, baseOpacity) in orbColors {
            var or: CGFloat = 0, og: CGFloat = 0, ob: CGFloat = 0
            uc.getRed(&or, green: &og, blue: &ob, alpha: nil)
            let a = baseOpacity * opacity
            rr += or * a; gg += og * a; bb += ob * a
        }
        rr = min(rr, 1); gg = min(gg, 1); bb = min(bb, 1)
        var gr: CGFloat = 0, gg2: CGFloat = 0, gb: CGFloat = 0
        UIColor(Color.white).getRed(&gr, green: &gg2, blue: &gb, alpha: nil)
        rr += (gr - rr) * 0.2; gg += (gg2 - gg) * 0.2; bb += (gb - bb) * 0.2
        return Color(.sRGB, red: min(rr, 1), green: min(gg, 1), blue: min(bb, 1), opacity: 1)
    }

    private func adaptiveTextColor(opacity: Double = 1.0) -> Color {
        let color: Color = fMode ? FModePalette.ink : colorGroup == .m3Concept ? Color(hex: M3ConceptPalette.paper)
            : (colorScheme == .dark ? .white : .black)
        return opacity < 1.0 ? color.opacity(opacity) : color
    }

    private func capsuleTextColor(opacity: Double = 1.0) -> Color {
        (fMode ? FModePalette.ink : usesDarkGlass || effectiveColorScheme == .dark ? Color.white : Color.black).opacity(opacity)
    }

    /// 描邊/點綴顏色（黑武士模式用金色，否則用白色）
    private func accentStrokeColor(opacity: Double = 0.6) -> Color {
        if fMode { return FModePalette.orange.opacity(opacity) }
        if colorGroup == .m3Concept { return Color(hex: M3ConceptPalette.gray).opacity(opacity) }
        if darkKnightMode {
            return Color(hex: "FFC46D").opacity(opacity)
        }
        return Color.white.opacity(opacity)
    }

    /// 按鈕背景透明度（黑武士模式更暗）
    private func buttonBgOpacity(isActive: Bool) -> Double {
        let base = isActive
            ? (colorScheme == .dark ? 0.68 : 0.78)
            : (colorScheme == .dark ? 0.32 : 0.26)
        return darkKnightMode ? base * 0.5 : base
    }

    /// 黑武士模式半透明黑色覆蓋層
    private func darkKnightOverlay() -> some View {
        RoundedRectangle(cornerRadius: 34)
            .fill(Color.black.opacity(darkKnightMode ? 0.35 : 0))
            .allowsHitTesting(false)
    }

    /// 更新 TabBar 外觀
    private func updateTabBarAppearance() {
        let appearance = Self.tabBarAppearance(darkGlassEnabled: usesDarkGlass, fMode: fMode,
            selectedIconColor: isDuoDevice ? UIColor(duoControlAccent) : nil)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    private static func tabBarAppearance(darkGlassEnabled: Bool, fMode: Bool = false, selectedIconColor: UIColor? = nil) -> UITabBarAppearance {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        if fMode {
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(FModePalette.panel)
            appearance.shadowColor = UIColor(FModePalette.orange.opacity(0.55))
        } else if darkGlassEnabled {
            appearance.backgroundColor = UIColor.black.withAlphaComponent(GorillaGlassStyle.blackTintOpacity)
            appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        } else {
            appearance.backgroundColor = .clear
            appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterial)
        }
        if #available(iOS 27.0, *) {
            appearance.overrideUserInterfaceStyle = fMode || darkGlassEnabled ? .dark : .unspecified
        }
        let itemColor: UIColor = fMode ? UIColor(FModePalette.ink) : darkGlassEnabled ? .white : .label
        let selectionColor = fMode ? UIColor(FModePalette.orange) : selectedIconColor ?? itemColor
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance,
                       appearance.compactInlineLayoutAppearance] {
            layout.selected.iconColor = selectionColor
            layout.selected.titleTextAttributes = [.foregroundColor: fMode ? selectionColor : itemColor]
            layout.normal.iconColor = itemColor.withAlphaComponent(0.7)
            layout.normal.titleTextAttributes = [.foregroundColor: itemColor.withAlphaComponent(0.7)]
        }
        return appearance
    }

    @ViewBuilder
    private var orbBackground: some View {
        if fMode {
            Color.clear
        } else if effectiveOrbOpacity > 0 {
            let colors = orbPresetColors()
            let duoOrbMul: CGFloat = isDuoDevice ? 2.0 : 1.0
            ClockDrivenContent(clock: animationClock, running: animatesHomeOrbs) { elapsed in
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let t = elapsed
                let orbScale = sqrt(h / 44.0) * duoOrbMul

                ZStack {
                    Color.black.opacity(0.2)

                    Circle()
                        .fill(Color(hex: colors[0].hex).opacity(colors[0].opacity * effectiveOrbOpacity))
                        .blur(radius: 20)
                        .frame(width: 200 * orbScale, height: 200 * orbScale)
                        .offset(
                            x: w * 0.5 + CGFloat(sin(t * 0.5)) * w * 0.35 - 100 * orbScale,
                            y: h * 0.5 + CGFloat(cos(t * 0.4)) * h * 0.35 - 100 * orbScale
                        )
                    Circle()
                        .fill(Color(hex: colors[1].hex).opacity(colors[1].opacity * effectiveOrbOpacity))
                        .blur(radius: 20)
                        .frame(width: 220 * orbScale, height: 220 * orbScale)
                        .offset(
                            x: w * 0.5 + CGFloat(sin(t * 0.4 + 2)) * w * 0.3 - 110 * orbScale,
                            y: h * 0.5 + CGFloat(cos(t * 0.35 + 2)) * h * 0.3 - 110 * orbScale
                        )
                    Circle()
                        .fill(Color(hex: colors[2].hex).opacity(colors[2].opacity * effectiveOrbOpacity))
                        .blur(radius: 20)
                        .frame(width: 180 * orbScale, height: 180 * orbScale)
                        .offset(
                            x: w * 0.5 + CGFloat(sin(t * 0.6 + 4)) * w * 0.33 - 90 * orbScale,
                            y: h * 0.5 + CGFloat(cos(t * 0.45 + 4)) * h * 0.33 - 90 * orbScale
                        )
                }
            }
            .clipShape(.rect(cornerRadius: 34))
            }
        }
    }

    private var expandedContent: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 4) {
                        Text("\(distanceLabel):")
                            .font(.body.bold())
                            .foregroundStyle(capsuleTextColor(opacity: 0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .contentTransition(.opacity)
                            .animation(isResizingAddressCapsule ? nil : .easeInOut(duration: 0.3), value: distanceLabel)
                        // 米數時逐格連續滾動（兩次路線更新之間按車速倒數，同卡爾曼開關綁定），公里時直接顯示
                        RollingDistanceText(
                            targetMeters: drivingDistanceMeters,
                            updatedAt: drivingDistanceUpdatedAt,
                            speedKmh: { locationManager.speed },
                            displayText: drivingDistanceText,
                            rolling: kalmanSmoothingEnabled
                        )
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(capsuleTextColor())
                    }
                    HStack(spacing: 4) {
                        Text("\(compactStatusTitle):")
                            .font(.body.bold())
                            .foregroundStyle(capsuleTextColor(opacity: 0.8))
                        Text(frozenCompactStatus ?? (hasDeparted ? (visitStatus == "已停留" ? formatStationaryDuration() : formatDepartureDuration()) : formatParkingElapsed()))
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(capsuleTextColor())
                            .contentTransition(.numericText())
                            .animation(isResizingAddressCapsule ? nil : .easeInOut(duration: 0.15), value: hasDeparted ? (visitStatus == "已停留" ? stationaryElapsed : departureElapsed) : parkingElapsed)
                            .monospacedDigit()
                    }
                    if let secondary = visitSecondaryStatus {
                        Text(secondary)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(capsuleTextColor(opacity: 0.7))
                            .transition(.opacity)
                            .id(secondary)
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: visitSecondaryStatus)

                Spacer()

                VStack(spacing: 8) {
                    Button(action: {
                        guard !isFloorCurveInCapsule else { return }
                        let opening = !isParkingMemoryExpanded
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                            isParkingMemoryExpanded.toggle()
                            if !isParkingMemoryExpanded {
                                capsuleOnRight = false
                            }
                        }
                        if opening && hasDeparted {
                            beginManualParkingMemory()
                        }
                    }) {
                        Label((isNonAutomotiveArrival && !hasParkingSpotData) ? String(localized: "逗留記憶按鈕") : String(localized: "泊車記憶按鈕"), systemImage: (isNonAutomotiveArrival && !hasParkingSpotData) ? "mappin.and.ellipse" : "car.fill")
                            .font(.body.weight(.medium))
                            .foregroundStyle(fMode ? FModePalette.ink : (Color(hex: parkingTimerColorHex) ?? Color(hex: "46ADB8"))
                                .contrastingLabel(over: usesDarkGlass || effectiveColorScheme == .dark ? .black : .white,
                                                  opacity: buttonBgOpacity(isActive: timerRunning), scheme: effectiveColorScheme))
                            .frame(width: 126, height: 54)
                            .gorillaControlSurface(in: Capsule(), fMode: fMode, highlighted: timerRunning)
                            .background(
                                (Color(hex: parkingTimerColorHex) ?? Color(hex: "46ADB8")).opacity(
                                    fMode ? 0 : buttonBgOpacity(isActive: timerRunning)
                                )
                                    .clipShape(Capsule())
                                    .allowsHitTesting(false)
                            )
                    }
                    .opacity(timerRunning ? 1.0 : 0.7)

                    Button(action: toggleBestRoute) {
                        Label(String(localized: "最優路線按鈕"), systemImage: "map")
                            .font(.body.weight(.medium))
                            .foregroundStyle(fMode ? FModePalette.ink : (Color(hex: bestRouteColorHex) ?? Color(hex: "BCBA1E"))
                                .contrastingLabel(over: usesDarkGlass || effectiveColorScheme == .dark ? .black : .white,
                                                  opacity: buttonBgOpacity(isActive: showingRoute), scheme: effectiveColorScheme))
                            .frame(width: 126, height: 54)
                            .gorillaControlSurface(in: Capsule(), fMode: fMode, highlighted: showingRoute)
                            .background(
                                (Color(hex: bestRouteColorHex) ?? Color(hex: "BCBA1E")).opacity(
                                    fMode ? 0 : buttonBgOpacity(isActive: showingRoute)
                                )
                                    .clipShape(Capsule())
                                    .allowsHitTesting(false)
                            )
                    }
                    .opacity(showingRoute ? 1.0 : 0.7)
                    .alert(String(localized: "請選擇目的地"), isPresented: $showNoDestinationAlert) {
                        Button(String(localized: "確定"), role: .cancel) {}
                    } message: {
                        Text(String(localized: "請先選擇目的地，再計算最優路線"))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            Spacer(minLength: 0)

            HStack {
                HStack(spacing: 4) {
                    Text("\(Int(speedUnit.value(fromKmh: locationManager.smoothedSpeed)))")
                        .font(.body.bold())
                        .foregroundStyle(capsuleTextColor(opacity: 0.6))
                        .contentTransition(.numericText())
                        .animation(isResizingAddressCapsule ? nil : .easeInOut(duration: 0.3), value: Int(locationManager.smoothedSpeed))
                        .monospacedDigit()
                    Text(speedUnit.symbol)
                        .font(.body.bold())
                        .foregroundStyle(capsuleTextColor(opacity: 0.6))
                }
                Spacer()
                Text(displayAddress)
                    .font(.body.bold())
                    .foregroundStyle(capsuleTextColor())
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.4), value: displayAddress)
                Spacer()
                Text(etaText ?? "--")
                    .font(.body.bold())
                    .foregroundStyle(capsuleTextColor(opacity: 0.6))
                    .contentTransition(.numericText())
                    .animation(isResizingAddressCapsule ? nil : .easeInOut(duration: 0.15), value: etaText ?? "--")
                    .monospacedDigit()
                    .frame(minWidth: 60, alignment: .trailing)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private var statusDurationText: String {
        if hasDeparted {
            let interval = Date().timeIntervalSince(parkingStartTime)
            let hours = Int(interval / 3600)
            let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
            let secs = Int(interval.truncatingRemainder(dividingBy: 60))
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        guard let lastVisit = locationManager.visits.first else { return "--" }
        let date: Date
        if let departure = lastVisit.departureDate {
            date = departure
        } else {
            date = lastVisit.arrivalDate == parkingStartTime ? parkingEntryTime : lastVisit.arrivalDate
        }
        let interval = Date().timeIntervalSince(date)
        let hours = Int(interval / 3600)
        let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(interval.truncatingRemainder(dividingBy: 60))
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }

    private var parkingMemoryContent: some View {
        VStack(spacing: 0) {
            if parkingMemoryUsesLandscapeLayout {
                parkingMemoryLandscape
            } else {
                parkingMemoryPortrait
            }
        }
    }

    // MARK: - Parking Memory Landscape
    private var parkingMemoryLandscape: some View {
        VStack(spacing: 10) {
            // 顶部：返回 + 泊車記憶 + 入場時間 + 加减按钮（横跨全宽）
            parkingMemoryLandscapeHeader
            // 下方：左相机 + 右按钮
            HStack(alignment: .bottom, spacing: 20) {
                // 左边：相机预览
                VStack(spacing: 0) {
                    cameraSection
                }
                .padding(.bottom, 20)
                .frame(width: parkingMemoryUsesLandscapeLayout ? 304 : 370)
                .frame(maxHeight: .infinity, alignment: .bottom)
                // 右边：离场 + 入场计时
                parkingMemoryLandscapeButtons
            }
        }
        .padding(.horizontal, 20)
    }

    private var parkingMemoryLandscapeHeader: some View {
        HStack {
            parkingBackButton
            Text((isNonAutomotiveArrival && !hasParkingSpotData) ? String(localized: "逗留記憶") : String(localized: "泊車記憶"))
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(capsuleTextColor())
            Spacer()
            if let text = timeAdjustText {
                Text(text)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(capsuleTextColor(opacity: 0.8))
                    .transition(.opacity)
            }
            HStack(spacing: 4) {
                Text(String(localized: "入場時間"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(capsuleTextColor(opacity: 0.6))
                parkingEntryTimeDisplay(fontSize: 12)
            }
            parkingTimeAdjustButtons(buttonSize: 28, iconSize: 14)
            findCarShareButton
        }
        .padding(.top, 18)
    }

    private var parkingMemoryLandscapeButtons: some View {
        VStack(spacing: 16) {
            // 離場 button
            parkingDepartureButton(width: 161, height: 70, countdownSize: 40, labelSize: 22)
            // 入场计时
            parkingTimerOrb(width: 161, height: 70, orbBaseSize: 100, titleSize: 16, elapsedSize: 32, labelWidth: 40, labelSize: 11, onLongPress: {
                openSpotEditor()
            })
        }
        .padding(.bottom, 20)
        .frame(width: parkingMemoryUsesLandscapeLayout ? 161 : 190)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    // MARK: - Parking Memory Portrait
    private var parkingMemoryPortrait: some View {
        Group {
            // Back button + Title
            HStack {
                parkingBackButton
                Text((isNonAutomotiveArrival && !hasParkingSpotData) ? String(localized: "逗留記憶") : String(localized: "泊車記憶"))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(capsuleTextColor())
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .overlay(alignment: .trailing) { findCarShareButton.padding(.trailing, 20).padding(.top, 16) }

            // Entry time + adjustment
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(String(localized: "入場時間"))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(capsuleTextColor(opacity: 0.6))
                        if let text = timeAdjustText {
                            Text(text)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(capsuleTextColor(opacity: 0.8))
                                .transition(.opacity)
                        }
                    }
                    parkingEntryTimeDisplay(fontSize: 18)
                }
                Spacer()
                parkingTimeAdjustButtons(buttonSize: 32, iconSize: 16)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            // Camera preview + photo button + thumbnails
            cameraSection
                .padding(.top, 14)

            Spacer()
                .frame(height: 20)

            // Bottom: 離場 button + entry timer
            HStack(spacing: 14) {
                parkingDepartureButton(width: 161, height: 87, countdownSize: 48, labelSize: 24)
                parkingTimerOrb(width: 161, height: 87, orbBaseSize: 120, titleSize: 18, elapsedSize: 36, labelWidth: 44, labelSize: 13, onLongPress: { showRecognitionLogicAlert = true })
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    // MARK: - Parking Memory Shared Components
    private var findCarShareButton: some View {
        Button { prepareFindCarCard() } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 16, weight: .semibold))
                // Optically balance the symbol's heavier box below the arrow.
                .offset(y: -1)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .glassEffect(.regular.interactive(), in: .circle)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text("Share Car Card"))
        .disabled(preparingCarCard)
    }

    private func prepareFindCarCard() {
        guard !preparingCarCard else { return }
        preparingCarCard = true
        let point = parkingFloorStore.allPoints.first {
            $0.isAutomotive && abs($0.createdAt.timeIntervalSince(parkingStartTime)) < 1
        }
        let lot = point.flatMap { point in parkingFloorStore.lots.first { $0.points.contains(where: { $0.id == point.id }) } }
        let savedPlace = Self.appGroupDefaults?.string(forKey: "parkingEntryLocation")
        var snapshot = FindCarCardSnapshot(place: point.flatMap { lot?.displayName(for: $0, mode: parkingFloorStore.floorMode) }
                ?? point?.address ?? savedPlace ?? String(localized: "Unknown"),
            floor: llmFloorText ?? point?.displayFloor, spot: llmSpotNumber ?? point?.llmSpotNumber,
            area: llmAreaCode ?? point?.llmAreaCode, entry: parkingEntryTime,
            coordinate: point?.coordinate, photos: [], locationText: point?.address ?? savedPlace ?? "")
        let urls = photoStorage.photos.filter { $0.createdAt >= parkingStartTime.addingTimeInterval(-120) }
            .map { PhotoStorage.fileURL(for: $0.fileName) }
        Task {
            snapshot.photos = await Task.detached(priority: .userInitiated) { FindCarCardSnapshot.thumbnails(urls) }.value
            findCarCard = snapshot
            preparingCarCard = false
        }
    }

    private var parkingBackButton: some View {
        Button(action: {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                isParkingMemoryExpanded = false
                capsuleOnRight = false
                showingExpandedPhotos = false
                selectedPhotoIndex = nil
                tiltAngleX = [:]
                tiltAngleY = [:]
                deletingPhotoID = nil
                deletingIndex = nil
                deletingImage = nil
                parkingRecognizedDisplayText = nil
                parkingInfoSwitchTimer?.invalidate()
            }
        }) {
            Image(systemName: "chevron.left.circle.fill")
                .font(.system(size: parkingMemoryUsesLandscapeLayout ? 28 : 32))
                .foregroundStyle(capsuleTextColor(opacity: 0.8))
        }
    }

    @ViewBuilder
    private func parkingEntryTimeDisplay(fontSize: CGFloat) -> some View {
        let cal = Calendar.current
        let d = cal.component(.day, from: parkingEntryTime)
        let m = cal.component(.month, from: parkingEntryTime)
        let y = cal.component(.year, from: parkingEntryTime)
        let hr = cal.component(.hour, from: parkingEntryTime)
        let mi = cal.component(.minute, from: parkingEntryTime)
        Text(String(format: "%02d/%02d/%04d %02d:%02d", d, m, y, hr, mi))
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(capsuleTextColor())
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.easeInOut(duration: 0.15), value: parkingEntryTime)
    }

    @ViewBuilder
    private func parkingTimeAdjustButtons(buttonSize: CGFloat, iconSize: CGFloat) -> some View {
        HStack(spacing: parkingMemoryUsesLandscapeLayout ? 6 : 8) {
            ForEach([-1, 1], id: \.self) { direction in
                ParkingTimeRepeatControl(symbol: direction < 0 ? "minus" : "plus", iconSize: iconSize,
                                         tint: UIColor(capsuleTextColor()),
                                         onStep: { adjustParkingEntryTime(by: direction, persistChanges: false) },
                                         onFinish: commitParkingTimeAdjustment)
                    .frame(width: buttonSize, height: buttonSize)
                    .glassEffect(.regular, in: .rect(cornerRadius: 8))
            }
        }
    }

    @ViewBuilder
    private func parkingDepartureButton(width: CGFloat, height: CGFloat, countdownSize: CGFloat, labelSize: CGFloat) -> some View {
        Button(action: {
            startDepartureCountdown()
        }) {
            ZStack {
                RoundedRectangle(cornerRadius: 25)
                    .fill(Color(hex: "D2251F"))
                    .frame(width: width, height: height)
                    .overlay(
                        RoundedRectangle(cornerRadius: 25)
                            .stroke(Color.white.opacity(0.6), lineWidth: 4)
                    )
                if let countdown = parkingCountdown {
                    Text("\(countdown)")
                        .font(.system(size: countdownSize, weight: .bold))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.easeInOut(duration: 0.15), value: parkingCountdown)
                } else if parkingDeparted {
                    AnimatedCheckmarkView()
                } else {
                    Text(String(localized: "離場"))
                        .font(.system(size: labelSize, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
    }

    @ViewBuilder
    private func parkingTimerOrb(width: CGFloat, height: CGFloat, orbBaseSize: CGFloat, titleSize: CGFloat, elapsedSize: CGFloat, labelWidth: CGFloat, labelSize: CGFloat, onLongPress: @escaping () -> Void) -> some View {
        ZStack {
            parkingOrbBackground(width: width, height: height, orbBaseSize: orbBaseSize)
            parkingTimerOverlay(titleSize: titleSize, elapsedSize: elapsedSize, labelWidth: labelWidth, labelSize: labelSize, onLongPress: onLongPress)
        }
    }

    private func parkingOrbBackground(width: CGFloat, height: CGFloat, orbBaseSize: CGFloat) -> some View {
        parkingOrbCanvas(orbBaseSize: orbBaseSize)
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: 25))
            .overlay(
                RoundedRectangle(cornerRadius: 25)
                    .fill(Color.black.opacity(0.18))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 25)
                    .stroke(Color.white.opacity(0.6), lineWidth: 4)
            )
    }

    private func parkingOrbCanvas(orbBaseSize: CGFloat) -> some View {
        ClockDrivenContent(clock: animationClock) { elapsed in
            GeometryReader { geo in
                parkingOrbCircles(w: geo.size.width, h: geo.size.height, orbBaseSize: orbBaseSize, elapsed: elapsed)
            }
        }
    }

    private func parkingOrbCircles(w: CGFloat, h: CGFloat, orbBaseSize: CGFloat, elapsed: TimeInterval) -> some View {
        let motion = parkingOrbMotion.sample(at: elapsed)
        let t = motion.phase * 0.3
        let baseColor = Color(hex: parkingTimerColorHex) ?? Color(hex: "46ADB8")
        let teal = baseColor.mix(with: Color(hex: "F79B1C"), by: motion.colorMix)
        let blue = Color(hex: "0098FF").mix(with: Color(hex: "03AAF6"), by: motion.colorMix)
        let lavender = Color(hex: "BCBAE1").mix(with: Color(hex: "DB7FFB"), by: motion.colorMix)

        return ZStack {
            parkingSingleOrb(color: teal, size: orbBaseSize, w: w, h: h, t: t, freqX: 0.5, freqY: 0.4, ampX: 0.35, ampY: 0.35, phaseX: 0, phaseY: 0)
            parkingSingleOrb(color: blue, size: orbBaseSize + 10, w: w, h: h, t: t, freqX: 0.4, freqY: 0.35, ampX: 0.3, ampY: 0.3, phaseX: 2, phaseY: 2)
            parkingSingleOrb(color: lavender, size: orbBaseSize - 10, w: w, h: h, t: t, freqX: 0.6, freqY: 0.45, ampX: 0.33, ampY: 0.33, phaseX: 4, phaseY: 4)
        }
    }

    private func parkingSingleOrb(color: Color, size: CGFloat, w: CGFloat, h: CGFloat, t: Double, freqX: Double, freqY: Double, ampX: Double, ampY: Double, phaseX: Double, phaseY: Double) -> some View {
        Circle()
            .fill(color.opacity(0.5))
            .blur(radius: 16)
            .frame(width: size, height: size)
            .offset(
                x: w * 0.5 + CGFloat(sin(t * freqX + phaseX)) * w * ampX - size / 2,
                y: h * 0.5 + CGFloat(cos(t * freqY + phaseY)) * h * ampY - size / 2
            )
    }

    @ViewBuilder
    private func parkingTimerOverlay(titleSize: CGFloat, elapsedSize: CGFloat, labelWidth: CGFloat, labelSize: CGFloat, onLongPress: @escaping () -> Void) -> some View {
        VStack(spacing: 2) {
            let isLingering = isNonAutomotiveArrival && !hasParkingSpotData
            Text(isLingering ? String(localized: "計時") : (parkingInfoDisplayMode ? String(localized: "車位資訊") : String(localized: "入場計時")))
                .font(.system(size: titleSize, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, parkingMemoryUsesLandscapeLayout ? 28 : 18)
                .id("parkingTitle")
            if !isLingering && parkingInfoDisplayMode {
                let session = parkingFloorStore.currentSession
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(String(localized: "車位")).lineLimit(1).frame(width: labelWidth, alignment: .trailing)
                        Text(session?.spotNumber ?? "-")
                    }
                    HStack(spacing: 4) {
                        Text(String(localized: "區域")).lineLimit(1).frame(width: labelWidth, alignment: .trailing)
                        Text(session?.areaCode ?? "-")
                    }
                    HStack(spacing: 4) {
                        Text(String(localized: "樓層")).lineLimit(1).frame(width: labelWidth, alignment: .trailing)
                        Text(session?.floorDisplay ?? "-")
                        FloorConventionBadge(onDark: true, compact: true)
                    }
                }
                .font(.system(size: labelSize, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 6)
            } else {
                Text(formatParkingElapsed())
                    .font(.system(size: elapsedSize, weight: .bold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.15), value: parkingElapsed)
            }
        }
        .animation(.easeInOut(duration: 0.5), value: parkingInfoDisplayMode)
        .animation(.easeInOut(duration: 0.3), value: parkingFloorStore.lots)
        .onTapGesture {
            guard !(isNonAutomotiveArrival && !hasParkingSpotData) else { return }
            withAnimation(.easeInOut(duration: 0.5)) {
                parkingInfoDisplayMode.toggle()
            }
            resetParkingInfoSwitchTimer()
        }
        .onLongPressGesture { onLongPress() }
    }

    private func formatParkingElapsed() -> String {
        let interval = parkingElapsed
        let hours = Int(interval / 3600)
        let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(interval.truncatingRemainder(dividingBy: 60))
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }

    /// 開車音效：停留/泊車→開車狀態切換，或時速 0→5+ 觸發，每次一下；
    /// 10 秒冷卻（避免塞車頻密起步太嘈，亦避免狀態切換＋時速觸發同時雙響）
    private func playEnterDrivingSFX() {
        let now = Date()
        guard now.timeIntervalSince(lastEnterDrivingSFXAt) >= 10 else { return }
        lastEnterDrivingSFXAt = now
        sfxPlayer.playEnterDriving()
    }

    private func formatCapsuleDuration() -> String {
        let interval = capsuleDuration
        let hours = Int(interval / 3600)
        let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(interval.truncatingRemainder(dividingBy: 60))
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }

    private func formatDepartureDuration() -> String {
        let interval = departureElapsed
        let hours = Int(interval / 3600)
        let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(interval.truncatingRemainder(dividingBy: 60))
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }

    private func formatStationaryDuration() -> String {
        let interval = stationaryElapsed
        let hours = Int(interval / 3600)
        let mins = Int(interval.truncatingRemainder(dividingBy: 3600) / 60)
        let secs = Int(interval.truncatingRemainder(dividingBy: 60))
        return String(format: "%d:%02d:%02d", hours, mins, secs)
    }

    private func formatCompactETA(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds / 60)
        if mins < 60 {
            return "\(mins) mins"
        }
        let hrs = mins / 60
        let remainMins = mins % 60
        return remainMins > 0 ? "\(hrs)h\(remainMins)m" : "\(hrs)h"
    }

    /// Match the capsule's driving indication, including movement before visit departure is confirmed.
    private var isDrivingForSpeedDashboard: Bool {
        visitStatus == "已開車" || (!hasDeparted && preDepartureDriving)
    }

    private var speedDashboardState: GorillaActivityState {
        if isDrivingForSpeedDashboard { return .driving }
        switch visitStatus {
        case "已泊車": return isNonAutomotiveArrival && !hasParkingSpotData ? .nonAutomotiveParking : .parking
        case "已步行": return .walking
        case "已騎車": return .cycling
        default: return .stationary
        }
    }

    /// 泊車／停留狀態 —— 三格輪播「開場跟狀態」用嚟決定第一格
    /// （泊車／停留 → 狀態格先；開車／步行／騎車 → 速度+ETA 先）
    private var isParkedOrStationary: Bool {
        if !hasDeparted { return true }
        return visitStatus == "已停留"
    }

    private var compactStatusTitle: String {
        if !hasDeparted {
            // 有車位資訊時一律顯示「已泊車」
            if hasParkingSpotData { return String(localized: "已泊車") }
            if isNonAutomotiveArrival { return String(localized: "已逗留") }
            return String(localized: "已泊車")
        }
        if visitStatus == "已停留" { return String(localized: "已停留") }
        if visitStatus == "已開車" { return String(localized: "已開車") }
        if visitStatus == "已步行" { return String(localized: "已步行") }
        if visitStatus == "已騎車" { return String(localized: "已騎車") }
        if visitStatus == "已開車（未離場）" { return String(localized: "已開車（未離場）") }
        return visitStatus
    }

    private var compactStatusDuration: String {
        if !hasDeparted { return formatParkingElapsed() }
        if visitStatus == "已停留" { return formatStationaryDuration() }
        if hasDeparted { return formatDepartureDuration() }
        return formatCapsuleDuration()
    }

    private var compactStatusTickValue: TimeInterval {
        if !hasDeparted { return parkingElapsed }
        if visitStatus == "已停留" { return stationaryElapsed }
        if hasDeparted { return departureElapsed }
        return capsuleDuration
    }

    private func distanceFromRoute(location: CLLocation, polyline: MKPolyline) -> CLLocationDistance {
        let p = MKMapPoint(location.coordinate)
        let points = polyline.points()
        guard polyline.pointCount >= 2 else { return .greatestFiniteMagnitude }
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<(polyline.pointCount - 1) {
            let a = points[i]
            let b = points[i + 1]
            let abx = b.x - a.x
            let aby = b.y - a.y
            let apx = p.x - a.x
            let apy = p.y - a.y
            let ab2 = abx * abx + aby * aby
            let t = ab2 > 0 ? max(0, min(1, (apx * abx + apy * aby) / ab2)) : 0
            let proj = MKMapPoint(x: a.x + abx * t, y: a.y + aby * t)
            let d = p.distance(to: proj)
            if d < best { best = d }
        }
        return best
    }

    private func simplifiedRoutePolyline(_ polyline: MKPolyline, maxPoints: Int) -> MKPolyline {
        let count = polyline.pointCount
        guard count > maxPoints, maxPoints >= 2 else { return polyline }
        let pts = polyline.points()
        var mp: [MKMapPoint] = []
        mp.reserveCapacity(count)
        for i in 0..<count {
            mp.append(pts[i])
        }
        var cumulative: [Double] = Array(repeating: 0, count: count)
        if count > 1 {
            for i in 1..<count {
                cumulative[i] = cumulative[i - 1] + mp[i - 1].distance(to: mp[i])
            }
        }
        let total = cumulative.last ?? 0
        if total <= 0 { return polyline }

        let targetCount = maxPoints
        let step = total / Double(targetCount - 1)
        var sampled: [MKMapPoint] = []
        sampled.reserveCapacity(targetCount)
        sampled.append(mp[0])

        func pointAt(_ dist: Double) -> MKMapPoint {
            var lo = 0
            var hi = cumulative.count - 1
            while lo < hi {
                let mid = (lo + hi) / 2
                if cumulative[mid] < dist {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            let idx = lo
            if idx <= 0 { return mp[0] }
            if idx >= mp.count { return mp.last ?? mp[0] }
            let prev = idx - 1
            let prevLen = cumulative[prev]
            let segLen = max(0.000001, cumulative[idx] - prevLen)
            let t = max(0, min(1, (dist - prevLen) / segLen))
            let a = mp[prev]
            let b = mp[idx]
            return MKMapPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }

        for i in 1..<(targetCount - 1) {
            sampled.append(pointAt(Double(i) * step))
        }
        sampled.append(mp[count - 1])

        return MKPolyline(points: sampled, count: sampled.count)
    }

    private func reroute(from coordinate: CLLocationCoordinate2D) {
        guard scenePhase == .active, showingRoute, let token = routeOverlayToken,
              let destination = routingDestination else { return }
        isRerouting = true
        let requestedAt = Date()
        lastRerouteRequestAt = requestedAt
        destinationManager.requestRoute(from: coordinate, to: destination.coordinate, force: true,
                                        requestsAlternateRoutes: bestRouteRequestsAlternates) { result in
            guard routeOverlayToken == token, lastRerouteRequestAt == requestedAt else { return }
            isRerouting = false
            guard scenePhase == .active, showingRoute, routingDestination?.id == destination.id,
                  let route = result?.route else { return }
            showBestRoute(route, token: UUID(), animated: false)
        }
    }

    private static let appGroupDefaults = UserDefaults(suiteName: "group.com.gorilla.translate")

    private func saveParkingState() {
        let d = Self.appGroupDefaults ?? .standard
        d.set(manualParkingStartedAt, forKey: "manualParkingStartedAt")
        d.set(manualParkingPointRecorded, forKey: "manualParkingPointRecorded")
        d.set(parkingVisitsDismissedThrough, forKey: "parkingVisitsDismissedThrough")
        ParkingEntryClock.save(arrival: parkingStartTime, entry: parkingEntryTime, defaults: d)
        d.set(hasDeparted, forKey: "hasDeparted")
        d.set(manualDeparted, forKey: "manualDeparted")
        d.set(departureTime, forKey: "parkingDepartureTime")
        d.set(timerRunning, forKey: "timerRunning")
        d.set(lastKnownArrivalDate, forKey: "lastKnownArrivalDate")
        d.synchronize()
        WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
    }

    private func beginManualParkingMemory() {
        let now = Date()
        manualParkingStartedAt = now
        manualParkingPointRecorded = false
        parkingVisitsDismissedThrough = now
        hasDeparted = false
        manualDeparted = false
        parkingDeparted = false
        parkingEntryTime = now
        parkingStartTime = now
        lastKnownArrivalDate = now
        departureTime = nil
        departureElapsedTimer?.invalidate()
        departureElapsedTimer = nil
        resetParkingTimeAdjustment()
        clearParkingContributions()
        isNonAutomotiveArrival = false
        hasParkingSpotData = true
        (Self.appGroupDefaults ?? .standard).set(false, forKey: "isNonAutomotiveArrival")
        visitStatus = "已泊車"
        capsuleDuration = 0
        parkingElapsed = 0
        timerRunning = false
        ensureManualParkingPoint()
        startPersistentTimer()
    }

    private func ensureManualParkingPoint() {
        guard let started = manualParkingStartedAt, !hasDeparted, !manualParkingPointRecorded else { return }
        if parkingFloorStore.allPoints.contains(where: { $0.isManualEntry == true && abs($0.createdAt.timeIntervalSince(started)) < 1 }) {
            manualParkingPointRecorded = true
            saveParkingState()
            return
        }
        guard
              let location = locationManager.lastLocation,
              CLLocationCoordinate2DIsValid(location.coordinate), location.horizontalAccuracy >= 0,
              location.timestamp >= started.addingTimeInterval(-30),
              abs(location.timestamp.timeIntervalSinceNow) <= 30 else { return }
        let name = locationManager.resolvedName(near: location.coordinate)
        parkingFloorStore.recordParkingPoint(coordinate: location.coordinate, address: name ?? "",
            createdAt: started, predictedFloorIndex: nil, manualFloorIndex: nil, confidence: nil,
            isAutomotive: true, defaultLotName: name, isManualEntry: true)
        manualParkingPointRecorded = true
        saveParkingState()
    }


    private var globeToggleIcon: String { homeMapPresentation.icon }

    /// Restart the stationary timer + departure elapsed timer + sync Live Activity.
    /// Called after cold-launch when `manualDeparted` and visit data hasn't changed.
    private func ensureStationaryTimerRunning() {
        if let dep = departureTime {
            stationaryStartTime = dep
            stationaryElapsed = Date().timeIntervalSince(dep)
            departureElapsed = stationaryElapsed
        }
        refreshElapsedDisplayTimers()
        syncLiveActivity()
    }

    /// Elapsed time is derived from saved dates. No UI clock is needed off screen.
    private func refreshElapsedDisplayTimers() {
        [elapsedDisplayTimer, parkingTimer, stationaryTimer, departureElapsedTimer].forEach { $0?.invalidate() }
        elapsedDisplayTimer = nil
        parkingTimer = nil
        stationaryTimer = nil
        departureElapsedTimer = nil
        guard isInForeground else { return }
        updateElapsedDisplay()
        let timer = Timer(timeInterval: 1, repeats: true) { _ in updateElapsedDisplay() }
        timer.tolerance = 0.2
        elapsedDisplayTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateElapsedDisplay() {
        guard isInForeground else { return }
        if timerRunning {
            parkingElapsed = max(0, Date().timeIntervalSince(parkingEntryTime))
            capsuleDuration = parkingElapsed
        }
        if let start = stationaryStartTime { stationaryElapsed = max(0, Date().timeIntervalSince(start)) }
        if hasDeparted, let departureTime { departureElapsed = max(0, Date().timeIntervalSince(departureTime)) }
    }

    private func refreshVisitAndTimersForForeground() {
        // visits 尚未載入時不重置狀態（防止冷啟動計時器被清空）
        guard locationManager.hasLoadedVisits else { return }
        defer {
            updateVisitStatus()
            syncLiveActivity()
        }

        let latest = locationManager.visits.first
        if manualParkingStartedAt != nil, !hasDeparted,
           latest == nil || ParkingEntryClock.ignoresVisit(arrival: latest!.arrivalDate, dismissedThrough: parkingVisitsDismissedThrough) {
            ensureManualParkingPoint()
            if !timerRunning { startPersistentTimer() }
            return
        }
        if let latest, ParkingEntryClock.ignoresVisit(arrival: latest.arrivalDate, dismissedThrough: parkingVisitsDismissedThrough) {
            if manualDeparted { ensureStationaryTimerRunning() }
            return
        }

        guard let lastVisit = locationManager.visits.first else {
            // If user manually departed, don't reset — stay dormant
            if manualDeparted {
                ensureStationaryTimerRunning()
                return
            }
            hasDeparted = false
            manualParkingStartedAt = nil
            timerRunning = false
            parkingTimer?.invalidate()
            parkingTimer = nil
            departureElapsedTimer?.invalidate()
            departureElapsedTimer = nil
            departureTime = nil
            departureElapsed = 0
            GorillaActivityManager.shared.end()
            return
        }

        if lastVisit.departureDate == nil {
            // Guard: if user manually departed, don't restart parking memory
            // for the SAME visit. Only a genuinely new visit event resets this.
            if manualDeparted {
                // Same visit (same arrival) → stay dormant
                if lastVisit.arrivalDate == parkingStartTime {
                    ensureStationaryTimerRunning()
                    return
                }
                // Different arrival → new visit event, reset manual flag
                manualDeparted = false
                saveParkingState()
            }

            hasDeparted = false
            manualParkingStartedAt = nil
            departureElapsedTimer?.invalidate()
            departureElapsedTimer = nil
            departureTime = nil
            departureElapsed = 0

            if parkingStartTime != lastVisit.arrivalDate {
                parkingEntryTime = ParkingEntryClock.restoredEntry(for: lastVisit.arrivalDate,
                    defaults: Self.appGroupDefaults ?? .standard)
                resetParkingTimeAdjustment()
                timeAdjustAccumulated = ParkingEntryClock.adjustmentMinutes(
                    entry: parkingEntryTime, arrival: lastVisit.arrivalDate)
                if timeAdjustAccumulated != 0 { showAdjustText() }
            }
            parkingStartTime = lastVisit.arrivalDate
            lastKnownArrivalDate = lastVisit.arrivalDate
            parkingElapsed = Date().timeIntervalSince(parkingEntryTime)
            capsuleDuration = parkingElapsed
            if !timerRunning {
                startPersistentTimer()
            }
        } else {
            let dep = lastVisit.departureDate!
            hasDeparted = true
            // 離場自動認定：全程冇手動調過樓層就把自動判斷當正確答案
            parkingFloorStore.acceptPredictedFloorAtDeparture()
            timerRunning = false
            parkingTimer?.invalidate()
            parkingTimer = nil

            departureTime = dep
            departureElapsed = Date().timeIntervalSince(dep)
            refreshElapsedDisplayTimers()
        }
    }

    private func startPersistentTimer() {
        guard !timerRunning else { return }
        timerRunning = true
        parkingElapsed = Date().timeIntervalSince(parkingEntryTime)
        capsuleDuration = parkingElapsed
        // 非自己開車（打車、步行等）唔需要泊車時間提醒
        if !isNonAutomotiveArrival {
            startParkingReminder()
        }
        let d = Self.appGroupDefaults ?? .standard
        ParkingEntryClock.save(arrival: parkingStartTime, entry: parkingEntryTime, defaults: d)
        d.set(hasDeparted, forKey: "hasDeparted")
        d.set(manualDeparted, forKey: "manualDeparted")
        d.set(departureTime, forKey: "parkingDepartureTime")
        d.set(timerRunning, forKey: "timerRunning")
        d.set(lastKnownArrivalDate, forKey: "lastKnownArrivalDate")
        d.set(manualParkingStartedAt, forKey: "manualParkingStartedAt")
        d.set(manualParkingPointRecorded, forKey: "manualParkingPointRecorded")
        d.set(parkingVisitsDismissedThrough, forKey: "parkingVisitsDismissedThrough")
        d.synchronize()
        syncLiveActivity()
        WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
        refreshElapsedDisplayTimers()
    }

    private func startStationaryTimer() {
        stationaryStartTime = Date()
        stationaryElapsed = 0
        refreshElapsedDisplayTimers()
    }

    private func stopStationaryTimer() {
        stationaryTimer?.invalidate()
        stationaryTimer = nil
        stationaryStartTime = nil
        stationaryElapsed = 0
    }

    private func startDepartureCountdown() {
        if let timer = departureTimer {
            timer.invalidate()
            departureTimer = nil
            parkingCountdown = nil
            return
        }
        parkingCountdown = 3
        departureTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { timer in
            guard let count = parkingCountdown, count > 1 else {
                timer.invalidate()
                departureTimer = nil
                parkingCountdown = nil
                parkingDeparted = true
                showCheckmarkAnimation = true
                hasDeparted = true
                manualDeparted = true
                manualParkingStartedAt = nil
                parkingVisitsDismissedThrough = Date()
                // 注意：手動離場係用戶自己嘅離場決定，唔寫入到訪記錄；
                // 到訪記錄完全跟 iOS 系統（CLVisit）嘅到訪/離場事件
                departureTime = Date()
                showDepartedLabel = true
                departureTimerID = UUID()
                DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showDepartedLabel = false
                    }
                }
                let savedDuration = capsuleDuration
                capsuleDuration = 0
                parkingElapsed = 0
                timerRunning = false
                parkingTimer?.invalidate()
                parkingTimer = nil
                lastKnownArrivalDate = nil
                // 離場自動認定：全程冇手動調過樓層就把自動判斷當正確答案
                parkingFloorStore.acceptPredictedFloorAtDeparture()
                saveParkingState()
                WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
                photoStorage.deleteAll()
                showingExpandedPhotos = false
                selectedPhotoIndex = nil
                departureElapsed = 0
                departureElapsedTimer?.invalidate()
                refreshElapsedDisplayTimers()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                        parkingDeparted = false
                        showCheckmarkAnimation = false
                        isParkingMemoryExpanded = false
                        isCapsuleExpanded = true
                        capsuleOnRight = false
                        capsuleDuration = savedDuration
                    }
                }
                return
            }
            DispatchQueue.main.async {
                parkingCountdown = count - 1
            }
        }
    }

    @State private var adjustHideWorkItem: DispatchWorkItem?

    // MARK: - 泊車時間提醒
    /// 每30分鐘整點前5分鐘發送通知（25min, 55min, 1h25m...），超過3小時停止
    /// Completed parking history averaging at least 3.5 hours suppresses reminders here.
    private func startParkingReminder() {
        stopParkingReminder()
        lastReminderMinute = -1
        if let visit = locationManager.visits.first(where: { abs($0.arrivalDate.timeIntervalSince(parkingStartTime)) < 60 }) {
            parkingReminderAnchor = CLLocationCoordinate2D(latitude: visit.latitude, longitude: visit.longitude)
        } else {
            parkingReminderAnchor = parkingFloorStore.lastStationaryFix?.coordinate ?? locationManager.lastLocation?.coordinate
        }
        guard !isLongParkingHabit() else { return }

        // 用 UNTimeIntervalNotificationTrigger 預先排程通知（後台都能觸發）
        scheduleParkingNotifications()
        startParkingReminderForegroundCheck()
    }

    private func startParkingReminderForegroundCheck() {
        parkingReminderTimer?.invalidate()
        parkingReminderTimer = nil
        guard isInForeground, timerRunning, !hasDeparted else { return }
        parkingReminderTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            DispatchQueue.main.async {
                guard isInForeground, !hasDeparted, timerRunning else { return }
                let elapsed = max(0, Date().timeIntervalSince(parkingEntryTime))
                let minutes = Int(elapsed / 60)
                guard minutes < 180 else {
                    self.stopParkingReminder()
                    return
                }
                if self.isLongParkingHabit() { self.stopParkingReminder(); return }
                let nextHalfHour = ((minutes / 30) + 1) * 30
                let minutesBefore = nextHalfHour - minutes
                if minutesBefore == 5 && minutes != self.lastReminderMinute {
                    self.lastReminderMinute = minutes
                    // Scheduled notifications own delivery, avoiding a second timer-generated alert.
                }
            }
        }
    }

    /// 預先排程泊車提醒通知（後台都能觸發）
    private func scheduleParkingNotifications() {
        let center = UNUserNotificationCenter.current()
        // 先移除舊嘅泊車提醒
        center.removePendingNotificationRequests(withIdentifiers:
            ["parking-reminder-scheduled"] + stride(from: 30, through: 180, by: 30).map {
                "parking-reminder-scheduled-\($0)"
            })
        let entryTime = parkingEntryTime

        // 計算未來3小時內嘅提醒時間（每30分鐘整點前5分鐘）
        for reminder in ParkingReminderPolicy.schedule(entry: entryTime, now: .now, suppress: isLongParkingHabit()) {
            let reminderMinute = reminder.minute

            let content = UNMutableNotificationContent()
            let hours = reminderMinute / 60
            let mins = reminderMinute % 60
            let timeStr = hours > 0
                ? String(format: String(localized: "%d小時%d分鐘"), hours, mins)
                : String(format: String(localized: "%d分鐘"), mins)
            content.title = String(localized: "泊車時間提醒")
            content.body = String(format: String(localized: "你已經泊車%@"), timeStr)
            content.sound = UNNotificationSound(named: UNNotificationSoundName(SFXPreferences.parkingReminderFile))

            let id = "parking-reminder-scheduled-\(reminderMinute + 5)"
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: reminder.delay, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            center.add(request)
        }
    }

    private func stopParkingReminder() {
        parkingReminderTimer?.invalidate()
        parkingReminderTimer = nil
        // 取消排程通知
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
            "parking-reminder-scheduled",
            "parking-reminder-scheduled-30",
            "parking-reminder-scheduled-60",
            "parking-reminder-scheduled-90",
            "parking-reminder-scheduled-120",
            "parking-reminder-scheduled-150",
            "parking-reminder-scheduled-180",
        ])
    }

    private func isLongParkingHabit() -> Bool {
        guard let coordinate = parkingReminderAnchor else { return false }
        return ParkingReminderPolicy.isLongStayPlace(at: coordinate, before: parkingStartTime,
            sessions: locationManager.visits.map {
                ParkingReminderPolicy.Session(arrival: $0.arrivalDate, departure: $0.departureDate,
                    coordinate: CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude),
                    automotive: $0.isAutomotive && $0.transportType == "Driving")
            })
    }

    private func sendParkingReminder(minutes: Int) {
        // 只喺 App 喺後台時先發通知，前台唔發
        guard !isInForeground, !isLongParkingHabit(), !hasDeparted, !isNonAutomotiveArrival else { return }

        let content = UNMutableNotificationContent()
        let hours = minutes / 60
        let mins = minutes % 60
        let timeStr = hours > 0
            ? String(format: String(localized: "%d小時%d分鐘"), hours, mins)
            : String(format: String(localized: "%d分鐘"), mins)
        content.title = String(localized: "泊車時間提醒")
        content.body = String(format: String(localized: "你已經泊車%@"), timeStr)
        content.sound = UNNotificationSound(named: UNNotificationSoundName(SFXPreferences.parkingReminderFile))
        let req = UNNotificationRequest(identifier: "parking-reminder-\(minutes)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    private func startCapsuleUpdateTimer() {
        stopCapsuleUpdateTimer()
        guard isInForeground else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            DispatchQueue.main.async {
                guard isInForeground else { return }
                // Driving-state gating must stay current on the speed page too.
                let previous = (visitStatus, pendingVisitDeparture?.visitID, pendingVisitDeparture?.stopped)
                updateVisitStatus()
                if previous != (visitStatus, pendingVisitDeparture?.visitID, pendingVisitDeparture?.stopped) {
                    syncLiveActivity()
                }
                if isInForeground && selectedTab == 1 {
                    if locationManager.speed >= 5 {
                        refreshETA()
                    }
                }
            }
        }
        timer.tolerance = 0.3
        capsuleUpdateTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopCapsuleUpdateTimer() {
        capsuleUpdateTimer?.invalidate()
        capsuleUpdateTimer = nil
    }

    /// Native motion/location/visit events own background state changes. Only
    /// schedule the next finite state deadline; never poll an invisible capsule.
    private func refreshBackgroundVisitStatus(force: Bool = true) {
        guard !isInForeground, locationManager.hasLoadedVisits else { return }
        guard backgroundRecordingEnabled else {
            backgroundStatusWorkItem?.cancel()
            backgroundStatusWorkItem = nil
            return
        }
        // GPS may arrive every second; motion and visits bypass this coalescing.
        let now = Date()
        guard force || now.timeIntervalSince(lastBackgroundStatusRefresh) >= 15 else { return }
        lastBackgroundStatusRefresh = now
        backgroundStatusWorkItem?.cancel()
        backgroundStatusWorkItem = nil
        updateVisitStatus()
        let deadlines = [lastMovementTime?.addingTimeInterval(120),
                         departureTime?.addingTimeInterval(120),
                         pendingVisitDeparture?.lastMovingAt.addingTimeInterval(120)]
        syncLiveActivity()
        if force && timerRunning && isLongParkingHabit() { stopParkingReminder() }
        guard let next = deadlines.compactMap({ $0 }).filter({ $0 > now }).min() else { return }
        let work = DispatchWorkItem { refreshBackgroundVisitStatus() }
        backgroundStatusWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now), execute: work)
    }

    // MARK: - 緊湊態三格輪播（速度+ETA → 地址 → 狀態 循環）
    private enum CompactSlot: Equatable {
        case speed    // 速度 + ETA
        case address  // 地址（內部 POI↔街道輪播一輪）
        case status   // 已泊車／已開車／已停留 + 計時
    }

    /// 開始三格輪播。openingByState：輪播（重）起嗰陣第一格跟狀態 ——
    /// 開車／步行／騎車就速度+ETA 先，泊車／停留就狀態格先。
    private func startCompactRotation(openingByState: Bool = false) {
        guard !isCapsuleExpanded, !isParkingMemoryExpanded else { return }
        if openingByState {
            withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 1.6)) {
                compactSlot = isParkedOrStationary ? .status : .speed
            }
        }
        scheduleCompactSlot()
    }

    private func stopCompactRotation() {
        compactSlotTimer?.invalidate()
        compactSlotTimer = nil
        compactSlotGeneration += 1
    }

    /// 排當前格嘅切換：時間到就順序跳下一格
    /// （速度+ETA → 地址 → 狀態 → 循環）
    private func scheduleCompactSlot() {
        guard isInForeground else { return }
        compactSlotTimer?.invalidate()
        compactSlotGeneration += 1
        let gen = compactSlotGeneration
        let duration = compactSlotDuration()
        compactSlotTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { _ in
            DispatchQueue.main.async {
                guard self.compactSlotGeneration == gen else { return }
                self.advanceCompactSlot()
            }
        }
    }

    private func advanceCompactSlot(manually: Bool = false) {
        guard !isCapsuleExpanded, !isParkingMemoryExpanded else { return }
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: manually ? 0.8 : 1.6)) {
            compactSlot = nextCompactSlot()
        }
        if compactSlot == .address {
            startAddressAlternatingIfNeeded(force: true)
        }
        scheduleCompactSlot()
    }

    private func nextCompactSlot() -> CompactSlot {
        switch compactSlot {
        case .speed: return .address
        case .address: return .status
        case .status: return .speed
        }
    }

    /// 每格時長：速度格 random 10-20 秒、狀態格 random 5-10 秒；
    /// 地址格 = POI↔街道一輪（開車 3+3=6 秒、停車 8+3=11 秒），
    /// ≥60 釘死街道名冇循環可言，當普通格 random 5-10 秒。
    private func compactSlotDuration() -> TimeInterval {
        switch compactSlot {
        case .speed:
            return Double.random(in: 10...20)
        case .status:
            return Double.random(in: 5...10)
        case .address:
            let speed = locationManager.speed
            if speed >= 60 { return Double.random(in: 5...10) }
            return speed >= 8 ? 6 : 11
        }
    }

    /// 新 POI 出現：打斷輪播切去地址格顯示一輪，之後順序繼續（地址 → 狀態 → …）
    private func interruptForNewPOI() {
        guard !isCapsuleExpanded, !isParkingMemoryExpanded else { return }
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 1.6)) {
            compactSlot = .address
        }
        startAddressAlternatingIfNeeded(force: true)
        scheduleCompactSlot()
    }

    /// POI↔街道輪播節奏變咗（跨 8/60 閾值、有冇得輪播改變）：
    /// 地址格顯示緊就重計「一輪」長度
    private func refreshAddressCarousel() {
        if startAddressAlternatingIfNeeded(), compactSlot == .address {
            scheduleCompactSlot()
        }
    }

    // MARK: - 主地圖繪製停車場範圍（中心指針 + 逐點新增）

    /// 由停車點彈窗鉛筆選單進入：直接喺主地圖逐點繪製範圍，唔再彈 sheet。
    private func beginBoundaryDraw(_ lot: ParkingLotRecord) {
        showInteractiveHomeMap()
        boundaryDrawBridge.reset()
        boundaryDrawUndoHistory.removeAll()
        let sessionID = boundaryDrawBridge.sessionID
        boundaryDrawBridge.onVertexMove = { index, coordinate in
            guard boundaryDrawBridge.sessionID == sessionID, boundaryDrawLot != nil,
                  boundaryDrawVertices.indices.contains(index) else { return }
            boundaryDrawUndoHistory.append(boundaryDrawVertices)
            boundaryDrawVertices[index] = ParkingBoundaryVertex(latitude: coordinate.latitude,
                                                                longitude: coordinate.longitude)
        }
        boundaryDrawBridge.onVertexInsert = { index, coordinate in
            guard boundaryDrawBridge.sessionID == sessionID, boundaryDrawLot != nil,
                  boundaryDrawVertices.count < 24, (0...boundaryDrawVertices.count).contains(index) else { return }
            boundaryDrawUndoHistory.append(boundaryDrawVertices)
            boundaryDrawVertices.insert(ParkingBoundaryVertex(latitude: coordinate.latitude, longitude: coordinate.longitude), at: index)
        }
        boundaryDrawBridge.initialFocus = (lot.centerCoordinate.wgs84ToGCJ02, max(1200, lot.radiusMeters * 6))
        clearAddressCapsuleSwipe()
        withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
            boundaryDrawVertices = lot.boundaryVertices ?? []
            isCapsuleExpanded = false
            isParkingMemoryExpanded = false
            boundaryDrawLot = lot
            selectedParkingPointID = nil
        }
    }

    private func endBoundaryDraw() {
        boundaryDrawBridge.reset()
        boundaryDrawUndoHistory.removeAll()
        withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
            boundaryDrawLot = nil
            boundaryDrawVertices = []
        }
        boundaryDrawBridge.initialFocus = nil
    }

    private var mapToolbarVerticalOffset: CGFloat {
        guard !isLandscape else { return 0 }
        if boundaryDrawLot != nil {
            return -max(0, boundaryToolbarHeight - 44 + 2)
        }
        if isParkingMemoryExpanded { return -453 }
        if isFloorCurveInCapsule { return -170 }
        return isCapsuleExpanded ? -140 : 0
    }

    private var boundaryToolbarHeight: CGFloat { boundaryHasInvalidShape ? 82 : 56 }

    private var boundaryHasInvalidShape: Bool {
        boundaryDrawBridge.isReady && boundaryDrawVertices.count >= 3 && !ParkingBoundaryGeometry.isValid(boundaryDrawVertices)
    }

    private var boundaryDrawCapsuleContent: some View {
        VStack(spacing: 0) {
            BoundaryDrawToolbar(
                vertexCount: boundaryDrawVertices.count,
                canConfirm: ParkingBoundaryGeometry.isValid(boundaryDrawVertices),
                editingEnabled: boundaryDrawBridge.isReady && !boundaryDrawBridge.isDraggingVertex,
                onCancel: endBoundaryDraw,
                onUndo: undoBoundaryEdit,
                onAdd: addBoundaryVertexAtCenter,
                onConfirm: confirmBoundaryDraw
            )
            if boundaryHasInvalidShape {
                Text(String(localized: "範圍不可交叉或過小"))
                    .font(.caption).foregroundStyle(.red)
                    .padding(.bottom, 8)
            }
        }
    }

    private func undoBoundaryEdit() {
        guard boundaryDrawBridge.isReady, !boundaryDrawBridge.isDraggingVertex else { return }
        if let previous = boundaryDrawUndoHistory.popLast() {
            boundaryDrawVertices = previous
        } else if !boundaryDrawVertices.isEmpty {
            boundaryDrawVertices.removeLast()
        }
    }

    /// 「加點」：喺中心指針對準嘅位置加一個頂點（存 WGS84，顯示時先轉 GCJ02）。
    private func addBoundaryVertexAtCenter() {
        guard boundaryDrawBridge.isReady, !boundaryDrawBridge.isDraggingVertex,
              boundaryDrawLot != nil, boundaryDrawVertices.count < 24,
              let coordinate = boundaryDrawBridge.centerCoordinateProvider?() else { return }
        boundaryDrawUndoHistory.append(boundaryDrawVertices)
        boundaryDrawVertices.append(ParkingBoundaryVertex(latitude: coordinate.latitude,
                                                          longitude: coordinate.longitude))
    }

    /// 「完成」：驗證後寫入範圍（3–24 點、唔可自交、面積夠大）。
    private func confirmBoundaryDraw() {
        guard boundaryDrawBridge.isReady, !boundaryDrawBridge.isDraggingVertex,
              let lot = boundaryDrawLot, ParkingBoundaryGeometry.isValid(boundaryDrawVertices) else { return }
        if parkingFloorStore.setBoundary(lotID: lot.id, vertices: boundaryDrawVertices) {
            endBoundaryDraw()
        }
    }

    private var selectedParkingPoint: ParkingPointRecord? {
        guard let id = selectedParkingPointID else { return nil }
        return parkingFloorStore.allPoints.first(where: { $0.id == id })
    }

    private struct ParkingPointFloorDraft: Equatable {
        let pointID: UUID
        let floor: Int
    }

    private func stepParkingPointFloor(_ point: ParkingPointRecord, by delta: Int) {
        if let draft = parkingPointFloorDraft, draft.pointID != point.id { commitParkingPointFloor() }
        let current = parkingPointFloorDraft?.floor ?? point.effectiveFloorIndex ?? 0
        parkingPointFloorDraft = ParkingPointFloorDraft(pointID: point.id, floor: current + delta)
    }

    private func commitParkingPointFloor(pointID: UUID? = nil) {
        guard let draft = parkingPointFloorDraft, pointID == nil || draft.pointID == pointID else { return }
        parkingPointFloorDraft = nil
        parkingFloorStore.setManualFloor(pointID: draft.pointID, floorIndex: draft.floor)
    }

    private func parkingPointCapsule(point stored: ParkingPointRecord) -> some View {
        var point = stored
        if let draft = parkingPointFloorDraft, draft.pointID == point.id {
            point.manualFloorIndex = draft.floor
            point.llmFloorText = nil
            point.floorConfirmedByUser = true
        }
        let floorIndex = point.effectiveFloorIndex
        let currentFloor = floorIndex ?? 0
        let floorText = point.displayFloor
        let hasFloor = floorText != nil
        let currentLot = parkingFloorStore.lot(containing: point.id)
        let isChangingLot = changingParkingLotPointID == point.id
        let nearbyLots = isChangingLot ? nearbyParkingLots(for: point, excluding: currentLot?.id) : []
        return ZStack {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeIn(duration: 0.18)) {
                        selectedParkingPointID = nil
                    }
                }

            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Color.clear.frame(width: 28, height: 28)
                        Text(currentLot?.displayName(for: point, mode: parkingFloorStore.floorMode) ?? (point.address.isEmpty
                              ? (point.isAutomotive ? String(localized: "停車點") : String(localized: "逗留點"))
                              : point.address))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                        ParkingPointEditControl(
                            canRenameFloor: parkingFloorStore.floorMode == .perVisit && floorIndex != nil,
                            canReset: currentLot?.boundaryVertices != nil,
                            onRename: {
                                commitParkingPointFloor(pointID: point.id)
                                renamingPointFloor = nil
                                renamingPointName = currentLot?.name ?? ""
                                showRenamePointAlert = true
                            }, onRenameFloor: {
                                commitParkingPointFloor(pointID: point.id)
                                if let floorIndex {
                                    renamingPointFloor = floorIndex
                                    renamingPointName = currentLot?.floorNames?[String(currentFloor)] ?? ""
                                    showRenamePointAlert = true
                                }
                            }, onBoundary: {
                                commitParkingPointFloor(pointID: point.id)
                                if let currentLot { beginBoundaryDraw(currentLot) }
                            }, onMerge: {
                                commitParkingPointFloor(pointID: point.id)
                                mergingParkingLot = currentLot
                            },
                            onReset: {
                                if let currentLot {
                                    withAnimation(.smooth(duration: 0.6)) {
                                        _ = parkingFloorStore.setBoundary(lotID: currentLot.id, vertices: nil)
                                    }
                                }
                            })
                        .id(point.id)
                        .disabled(currentLot == nil)
                    }

                    if point.isAutomotive {
                        HStack(spacing: 6) {
                            Text(String(localized: "樓層") + " " + (floorText ?? String(localized: "未知")))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .animation(.easeInOut(duration: 0.18), value: currentFloor)
                            FloorConventionBadge(coordinate: point.coordinate, compact: true)
                        }
                    }
                    HStack(spacing: 6) {
                        Text(point.createdAt, format: .dateTime.month().day().hour().minute())
                            .monospacedDigit()
                        if hasFloor { Text(point.floorStatusLabel) }
                    }
                    .font(.caption).foregroundStyle(.secondary)

                    // 咪錶標注（lot 名照舊，呢度單獨標明旁邊嘅咪錶）
                    if let meterTag = point.meterTag {
                        HStack(spacing: 4) {
                            Image(systemName: "parkingsign.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.orange)
                            Text(meterTag)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    parkingFloorStore.removeMeterAnnotation(pointID: point.id)
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(String(localized: "移除咪錶標注"))
                        }
                    }

                    if point.isAutomotive && !hasFloor {
                        HStack(spacing: 4) {
                            if parkingFloorStore.barometer.isUpdating {
                                ProgressView().scaleEffect(0.6)
                            }
                            Text(parkingFloorStore.barometer.isUpdating
                                 ? String(localized: "氣壓計採集中…") : String(localized: "樓層未確認"))
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                
                HStack(spacing: 14) {
                    if point.isAutomotive {
                        Button {
                            stepParkingPointFloor(stored, by: -1)
                        } label: {
                            Image(systemName: "minus")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 56, height: 44)
                                .contentShape(Rectangle())
                                .glassEffect(.regular, in: .capsule)
                        }
                        .buttonStyle(.plain)

                        Button {
                            stepParkingPointFloor(stored, by: 1)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 56, height: 44)
                                .contentShape(Rectangle())
                                .glassEffect(.regular, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    
                    }
                    // 樓層未確認：「導航」暫時改做「確認」，撳一下就確認偵測到嘅樓層
                    if let floorIndex, !point.isFloorConfirmed, point.isAutomotive {
                        Button {
                            parkingFloorStore.setManualFloor(pointID: point.id, floorIndex: floorIndex)
                        } label: {
                            Text(String(localized: "確認"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 56, height: 44)
                                .contentShape(Rectangle())
                                .glassEffect(.regular, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "確認樓層"))
                    } else {
                        Button {
                            commitParkingPointFloor(pointID: point.id)
                            startNavigationToParkingPoint(point)
                            withAnimation(.easeIn(duration: 0.18)) {
                                selectedParkingPointID = nil
                            }
                        } label: {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 56, height: 44)
                                .contentShape(Rectangle())
                                .glassEffect(.regular, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let group = parkingFloorStore.recordGroup(containing: point.id) {
                    Button {
                        commitParkingPointFloor(pointID: point.id)
                        parkingRecordsGroup = parkingFloorStore.recordGroup(containing: point.id)
                    } label: {
                        Label(String(format: String(localized: "停車記錄 · %d"), group.records.count),
                              systemImage: "clock.arrow.circlepath")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .foregroundStyle(.tint)
                }

                Button {
                    commitParkingPointFloor(pointID: point.id)
                    if isChangingLot {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                            parkingLotExpansionStage = 0
                            changingParkingLotPointID = nil
                        }
                    } else {
                        newParkingLotName = ""
                        parkingLotExpansionStage = 0
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                            changingParkingLotPointID = point.id
                        }
                        revealParkingLotOptions(for: point.id)
                    }
                } label: {
                    Label(point.isAutomotive ? String(localized: "更改停車場") : String(localized: "更改地點"),
                          systemImage: point.isAutomotive ? "building.2.crop.circle" : "mappin.circle")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .foregroundStyle(.tint)

                if isChangingLot {
                    ParkingLotChangePanel(
                        stage: parkingLotExpansionStage,
                        nearbyLots: nearbyLots,
                        onSelect: { lotID in
                            if parkingFloorStore.movePoint(point.id, toLotID: lotID) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                                    parkingLotExpansionStage = 0
                                    changingParkingLotPointID = nil
                                }
                            }
                        },
                        onCreate: {
                            newParkingLotName = ""
                            showNewParkingLotAlert = true
                        }
                    )
                }
            }
            .frame(width: 196)
            .contentShape(Rectangle())
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
            .tint(effectiveColorScheme == .dark ? Color.white : Color.accentColor)
            .padding(.horizontal, 28)
            // 橫屏（手機＋平板）：現身位置靜靜雞右移 12pt（offset 係靜態視覺偏移，
            // 一出世就喺最終位，唔會有右滑動畫）。直向維持水平正中。
            .offset(x: isLandscape ? 38 : 0, y: isLandscape ? 66 : 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLandscape ? .trailing : .center)
            .modifier(PlaceRenameAlert(isPresented: $showRenamePointAlert, name: $renamingPointName,
                title: renamingPointFloor == nil ? String(localized: "地點改名") : String(localized: "命名此樓層"),
                message: renamingPointFloor == nil ? String(localized: "改名會同步到地圖標點、學習地點同搜尋選單。")
                    : String(localized: "樓層名稱會同步到這一樓層的停車點及到訪記錄。"),
                allowsEmpty: renamingPointFloor != nil) { newName in
                    if let lot = currentLot {
                        if let floor = renamingPointFloor {
                            parkingFloorStore.setFloorName(lotID: lot.id, floor: floor, name: newName)
                        } else {
                            parkingFloorStore.setLotName(lotID: lot.id, name: newName)
                        }
                    }
            })
        }
        .alert("新增停車場", isPresented: $showNewParkingLotAlert) {
            TextField("停車場名稱", text: $newParkingLotName)
            Button("新增") {
                if parkingFloorStore.createLot(name: newParkingLotName, moving: point.id) != nil {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                        parkingLotExpansionStage = 0
                        changingParkingLotPointID = nil
                    }
                    newParkingLotName = ""
                }
            }
            .disabled(newParkingLotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("取消", role: .cancel) {
                newParkingLotName = ""
            }
        } message: {
            Text("輸入新停車場名稱。今次停車點會移到新停車場，位置保持不變。")
        }
    }

    private func revealParkingLotOptions(for pointID: UUID) {
        let stages: [(delay: TimeInterval, value: Int)] = [
            (0.02, 1),
            (0.13, 2),
            (0.24, 3),
        ]
        for stage in stages {
            DispatchQueue.main.asyncAfter(deadline: .now() + stage.delay) {
                guard changingParkingLotPointID == pointID else { return }
                parkingLotExpansionStage = stage.value
            }
        }
    }

    private func nearbyParkingLots(
        for point: ParkingPointRecord,
        excluding currentLotID: UUID?
    ) -> [(lot: ParkingLotRecord, distance: Double)] {
        let pointLocation = CLLocation(latitude: point.latitude, longitude: point.longitude)
        return parkingFloorStore.lots.compactMap { lot in
            guard lot.id != currentLotID else { return nil }
            let distance = pointLocation.distance(from: CLLocation(
                latitude: lot.centerLatitude,
                longitude: lot.centerLongitude
            ))
            return distance <= 500 ? (lot, distance) : nil
        }
        .sorted { $0.distance < $1.distance }
    }

    private func startNavigationToParkingPoint(_ point: ParkingPointRecord) {
        let name = point.address.isEmpty ? String(localized: "停車點") : point.address
        startMapNavigation(to: name, coordinate: point.coordinate)
    }

    // MARK: - 香港地點彈窗

    private func dismissMeterDetail() {
        withAnimation(.easeIn(duration: 0.18)) {
            meterManager.selectedMeter = nil
        }
    }

    private func startNavigationToMeter(_ meter: ParkingMeter) {
        guard scenePhase == .active else { return }
        dismissMeterDetail()
        meterManager.dismissNotice()
        startMapNavigation(to: meter.displayStreet, coordinate: meter.coordinate, meter: meter,
                           requestsAlternateRoutes: true)
    }

    private func hkLocationCapsule(title: String, coordinate: CLLocationCoordinate2D) -> some View {
        ZStack {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeIn(duration: 0.18)) {
                        selectedHKLocation = nil
                    }
                }

            VStack(spacing: 12) {
                VStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                }

                HStack(spacing: 14) {
                    Button {
                        startMapNavigation(to: title, coordinate: coordinate)
                        withAnimation(.easeIn(duration: 0.18)) {
                            selectedHKLocation = nil
                        }
                    } label: {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.primary)
                            .frame(width: 56, height: 44)
                            .contentShape(Rectangle())
                            .glassEffect(.regular, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 28)
            .offset(y: 56)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    private func dismissLPGStation() {
        withAnimation(.easeOut(duration: 0.18)) { markerOverview.selectedLPGStation = nil }
    }

    private func startNavigationToLPGStation(_ station: LPGStation) {
        guard scenePhase == .active, station.canNavigate else { return }
        dismissLPGStation()
        markerOverview.mode = .nearby
        gpsDetailsPinned = false
        startMapNavigation(to: station.name(language: LanguageManager.languageCode), coordinate: station.coordinate,
                           requestsAlternateRoutes: true)
    }

    private func startMapNavigation(to name: String, coordinate: CLLocationCoordinate2D,
                                    meter: ParkingMeter? = nil, requestsAlternateRoutes: Bool = false) {
        let destination = Destination(name: name, coordinate: coordinate, colorHex: bestRouteColorHex)
        startBestRoute(to: destination, source: .mapMarker(meter: meter, requestsAlternateRoutes: requestsAlternateRoutes))
    }

    private func resetParkingTimeAdjustment() {
        adjustHideWorkItem?.cancel()
        timeAdjustAccumulated = 0
        timeAdjustText = nil
    }

    private func adjustParkingEntryTime(by minutes: Int, persistChanges: Bool = true) {
        withAnimation(.easeInOut(duration: 0.2)) {
            parkingEntryTime = parkingEntryTime.addingTimeInterval(Double(minutes) * 60)
            parkingElapsed = Date().timeIntervalSince(parkingEntryTime)
            capsuleDuration = parkingElapsed
        }
        timeAdjustAccumulated = ParkingEntryClock.adjustmentMinutes(entry: parkingEntryTime, arrival: parkingStartTime)
        showAdjustText()
        if persistChanges { commitParkingTimeAdjustment() }
    }

    private func commitParkingTimeAdjustment() {
        saveParkingState()
        syncLiveActivity(forceRefresh: true)
        if timerRunning && !hasDeparted && !isNonAutomotiveArrival { startParkingReminder() }
    }

    private func showAdjustText() {
        adjustHideWorkItem?.cancel()
        withAnimation(.easeIn(duration: 0.15)) {
            timeAdjustText = String(localized: "已調整") + "\(timeAdjustAccumulated)" + String(localized: "分鐘")
        }
        if timeAdjustAccumulated == 0 {
            let work = DispatchWorkItem { [self] in
                withAnimation(.easeOut(duration: 0.2)) {
                    timeAdjustText = nil
                }
            }
            adjustHideWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
        }
    }

    private func capturePhoto() {
        #if !targetEnvironment(simulator)
        guard !isCapturing else { return }
        guard isCameraActive else { return }
        isCapturing = true
        NotificationCenter.default.post(name: .captureParkingPhoto, object: nil)
        resetCameraInactivityTimer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.isCapturing = false
        }
        #endif
    }

    private func activateCamera() {
        isCameraActive = true
        viewfinderBreathe = false  // 停止呼吸
        resetCameraInactivityTimer()
    }

    private func cameraPreviewReady() {
        guard isCameraActive else { return }
        // 拍照按鈕模糊入場動畫
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            cameraButtonBlurIn = true
        }
        withAnimation(.easeInOut(duration: 0.8)) {
            cameraFadeOpacity = 0
        }
        resetCameraInactivityTimer()
    }

    private func deactivateCamera() {
        // viewfinder 呼吸動畫開始
        viewfinderBreathe = true
        // 拍照按鈕模糊退場動畫
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            cameraButtonBlurIn = false
        }
        isCameraActive = false
        cameraInactivityTimer?.invalidate()
        cameraInactivityTimer = nil
    }

    private func resetCameraInactivityTimer() {
        cameraInactivityTimer?.invalidate()
        cameraInactivityTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { _ in
            DispatchQueue.main.async {
                self.deactivateCamera()
            }
        }
    }

    private func startCaptureAnimation(photo: UIImage) {
        guard let saved = photoStorage.savePhoto(photo) else { return }
        let tempID = saved.id
        animatingPhotoID = tempID
        animatingPhotoImage = photo
        animatingPhotoPhase = 0
        animatingPhotoRotation = 0
        // 計算縮略圖位置偏移（左上角）
        let camW: CGFloat = parkingMemoryUsesLandscapeLayout ? 304.0 : 338.0
        let camH: CGFloat = parkingMemoryUsesLandscapeLayout ? 211.0 : 235.0
        animatingPhotoOffsetX = -(camW / 2 - 20 - 46.0 / 2) + CGFloat(saved.offsetX)
        animatingPhotoOffsetY = -(camH / 2 - 18 - 32.0 / 2) + CGFloat(saved.offsetY)

        // 動畫：喺縮略圖位置原位放大 + 旋轉
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            guard animatingPhotoID == tempID else { return }
            withAnimation(.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.45)) {
                animatingPhotoPhase = 1
                animatingPhotoRotation = saved.rotation
            }
        }

        // Clean up
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            guard animatingPhotoID == tempID else { return }
            animatingPhotoID = nil
            animatingPhotoImage = nil
            animatingPhotoPhase = 0
            animatingPhotoOffsetX = 0
            animatingPhotoOffsetY = 0
            animatingPhotoRotation = 0
        }

        // Use the selected recognition method after the photo is saved.
        if vlmRecognitionEnabled && !(isNonAutomotiveArrival && !hasParkingSpotData) {
            recognizeParkingWithLLM(image: photo, photoID: tempID)
        }
    }

    // MARK: - LLM Parking Recognition

    private var hasLLMResult: Bool {
        llmRawResult != nil
    }

    private func recognizeParkingWithLLM(image: UIImage, photoID: UUID) {
        guard !(isNonAutomotiveArrival && !hasParkingSpotData),
              photoRecognitionStatuses[photoID]?.isBusy != true else { return }
        let method = ParkingRecognitionMethod(rawValue: parkingRecognitionMethod) ?? .shortcut
        if method == .shortcut {
            photoRecognitionStatuses[photoID] = .queued
            shortcutPhotoQueue.append(photoID)
            offerNextShortcutPhoto()
            return
        }
        guard #available(iOS 27.0, *), ParkingImageRecognition.isAvailable else {
            photoRecognitionStatuses[photoID] = .failed(ParkingImageRecognition.status)
            return
        }

        photoRecognitionStatuses[photoID] = .recognizing
        nativePhotoRecognitionTasks[photoID] = Task { @MainActor in
            do {
                let text = try await ParkingImageRecognition.recognize(image)
                guard !Task.isCancelled else { return }
                nativePhotoRecognitionTasks.removeValue(forKey: photoID)
                let succeeded = finishParkingRecognition(text, photoID: photoID, method: method)
                updateRecognitionFeedback(succeeded: succeeded)
            } catch {
                guard !Task.isCancelled else { return }
                nativePhotoRecognitionTasks.removeValue(forKey: photoID)
                photoRecognitionStatuses[photoID] = .failed(error.localizedDescription)
                updateRecognitionFeedback()
            }
        }
        updateRecognitionFeedback()
    }

    private func updateRecognitionFeedback(succeeded: Bool = false) {
        let running = !nativePhotoRecognitionTasks.isEmpty || shortcutIsPolling
        guard running != isRecognizing else { return }
        isRecognizing = running
        if running {
            sfxPlayer.playVLMLoading()
            parkingOrbMotion.transition(to: .recognizing, at: animationClock.elapsed)
        } else if succeeded {
            sfxPlayer.stopVLMLoadingGracefully()
            sfxPlayer.playVLMDone()
            parkingOrbMotion.transition(to: .success, at: animationClock.elapsed)
        } else {
            sfxPlayer.stopVLMLoadingImmediately()
            parkingOrbMotion.transition(to: .idle, at: animationClock.elapsed)
        }
    }

    private func cancelParkingImageRecognition() {
        for task in nativePhotoRecognitionTasks.values { task.cancel() }
        nativePhotoRecognitionTasks.removeAll()
        for (id, status) in photoRecognitionStatuses where status.isBusy {
            photoRecognitionStatuses[id] = .cancelled
        }
        pendingParkingRecognitionResults.removeAll()
        parkingOverwrite = nil
        showParkingOverwriteAlert = false
        shortcutPhotoQueue.removeAll()
        stopShortcutRecognition()
        updateRecognitionFeedback()
    }

    private func cancelRecognition(for photoID: UUID) {
        nativePhotoRecognitionTasks.removeValue(forKey: photoID)?.cancel()
        pendingParkingRecognitionResults.removeAll { $0.photoID == photoID }
        if let proposal = parkingOverwrite, proposal.result.photoID == photoID {
            resolveParkingOverwrite(proposal, accepting: false)
        }
        if shortcutPhotoID == photoID {
            skipShortcutPhoto()
        } else {
            shortcutPhotoQueue.removeAll { $0 == photoID }
        }
        photoRecognitionStatuses.removeValue(forKey: photoID)
        updateRecognitionFeedback()
    }

    private func offerNextShortcutPhoto() {
        guard shortcutRunID == nil, !showSpotEditor, parkingOverwrite == nil,
              !parkingOverwriteIsDismissing, pendingParkingRecognitionResults.isEmpty else { return }
        while let id = shortcutPhotoID {
            guard let image = photoStorage.photos.first(where: { $0.id == id })?.image else {
                photoRecognitionStatuses[id] = .failed(String(localized: "未能讀取相片"))
                shortcutPhotoQueue.removeFirst()
                continue
            }
            UIPasteboard.general.image = image
            shortcutClipboardBaseline = UIPasteboard.general.changeCount
            shortcutRunID = UUID()
            photoRecognitionStatuses[id] = .ready
            showLLMActionPrompt = true
            return
        }
    }

    private func stopShortcutRecognition() {
        llmPollTimer?.invalidate()
        llmPollTimer = nil
        llmSoundStopTimer?.invalidate()
        llmSoundStopTimer = nil
        shortcutRunID = nil
        shortcutIsPolling = false
        showLLMActionPrompt = false
    }

    private func skipShortcutPhoto() {
        guard let id = shortcutPhotoID else { return }
        if shortcutIsPolling || UIPasteboard.general.changeCount != shortcutClipboardBaseline {
            // A stopped run may still write to the shared clipboard.
            for photoID in shortcutPhotoQueue { photoRecognitionStatuses[photoID] = .cancelled }
            shortcutPhotoQueue.removeAll()
            stopShortcutRecognition()
        } else {
            photoRecognitionStatuses[id] = .cancelled
            shortcutPhotoQueue.removeFirst()
            stopShortcutRecognition()
        }
        updateRecognitionFeedback()
        resumeParkingRecognitionReviewAfterDismissal()
    }

    private func startLLMPollingAfterAction() {
        guard !shortcutIsPolling, let runID = shortcutRunID, let id = shortcutPhotoID else { return }
        photoRecognitionStatuses[id] = .recognizing
        shortcutIsPolling = true
        showLLMActionPrompt = false
        updateRecognitionFeedback()
        resumeParkingRecognitionReviewAfterDismissal()

        llmSoundStopTimer?.invalidate()
        llmSoundStopTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { _ in
            Task { @MainActor in
                guard self.shortcutRunID == runID, self.nativePhotoRecognitionTasks.isEmpty else { return }
                self.sfxPlayer.stopVLMLoadingGracefully()
                self.parkingOrbMotion.transition(to: .idle, at: self.animationClock.elapsed)
            }
        }

        let timeout = Date().addingTimeInterval(120)
        llmPollTimer?.invalidate()
        llmPollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                self.pollParkingShortcut(runID: runID, timeout: timeout)
            }
        }
    }

    private func pollParkingShortcut(runID: UUID, timeout: Date) {
        guard shortcutRunID == runID, shortcutIsPolling, let photoID = shortcutPhotoID else { return }
        if UIPasteboard.general.changeCount != shortcutClipboardBaseline,
           let text = UIPasteboard.general.string,
           text.range(of: #"(?m)^\s*[-*•]*\s*(車位|车位|區域|区域|樓層|楼层)[^：:\n]*[：:]"#,
                      options: .regularExpression) != nil {
            stopShortcutRecognition()
            shortcutPhotoQueue.removeFirst()
            let succeeded = finishParkingRecognition(text, photoID: photoID, method: .shortcut)
            updateRecognitionFeedback(succeeded: succeeded)
            if !succeeded { reviewParkingRecognitionResults() }
        } else if Date() >= timeout {
            skipShortcutPhoto()
            photoRecognitionStatuses[photoID] = .failed(String(localized: "等待超時（2分鐘）。請確認快捷指令名稱是否正確，或手動運行一次快捷指令後重試。"))
        }
    }

    private var currentParkingRecognitionFields: [String: String] {
        let point = parkingFloorStore.currentPoint
        let values = [
            "spot": manualParkingFields["spot"] ?? (point == nil ? llmSpotNumber : point?.llmSpotNumber),
            "area": manualParkingFields["area"] ?? (point == nil ? llmAreaCode : point?.llmAreaCode),
            "floor": point?.displayFloor ?? llmFloorText
        ]
        return values.compactMapValues { $0 }
    }

    @discardableResult
    private func finishParkingRecognition(_ text: String, photoID: UUID, method: ParkingRecognitionMethod) -> Bool {
        guard photoStorage.photos.contains(where: { $0.id == photoID }) else { return false }
        llmRawResult = text
        let fields = parseParkingLLMResponse(text)
        guard !fields.isEmpty else {
            photoRecognitionStatuses[photoID] = .failed(
                String(localized: "未能確認車位、區域或樓層。請靠近標示再拍攝，或手動編輯車位資訊。"))
            return false
        }
        pendingParkingRecognitionResults.append(.init(photoID: photoID,
            parkingPointID: parkingFloorStore.currentPoint?.id, method: method, fields: fields))
        photoRecognitionStatuses[photoID] = .awaitingOverwriteConfirmation
        reviewParkingRecognitionResults()
        return true
    }

    private func overwriteChanges(for result: ParkingPhotoRecognitionResult) -> [ParkingPhotoOverwrite.Change] {
        let current = currentParkingRecognitionFields
        let previousPhoto = parkingPhotoContributions[result.photoID]
        return ["spot", "area", "floor"].compactMap { field in
            guard let replacement = result.fields[field],
                  let previous = current[field] ?? previousPhoto?[field], previous != replacement else { return nil }
            return .init(field: field, previous: previous, replacement: replacement)
        }
    }

    private func reviewParkingRecognitionResults() {
        guard !showSpotEditor, !showLLMActionPrompt, parkingOverwrite == nil,
              !parkingOverwriteIsDismissing else { return }

        while !pendingParkingRecognitionResults.isEmpty {
            let result = pendingParkingRecognitionResults.removeFirst()
            guard photoStorage.photos.contains(where: { $0.id == result.photoID }) else { continue }
            guard result.parkingPointID == nil || result.parkingPointID == parkingFloorStore.currentPoint?.id else {
                photoRecognitionStatuses[result.photoID] = .cancelled
                continue
            }
            let changes = overwriteChanges(for: result)
            if !changes.isEmpty {
                parkingOverwrite = .init(result: result, changes: changes)
                showParkingOverwriteAlert = true
                return
            }
            applyParkingRecognition(result)
        }
        offerNextShortcutPhoto()
    }

    private func resolveParkingOverwrite(_ proposal: ParkingPhotoOverwrite, accepting: Bool) {
        guard parkingOverwrite?.result.photoID == proposal.result.photoID else { return }
        parkingOverwrite = nil
        showParkingOverwriteAlert = false
        resumeParkingRecognitionReviewAfterDismissal()

        let result = proposal.result
        guard photoStorage.photos.contains(where: { $0.id == result.photoID }) else { return }
        guard accepting, result.parkingPointID == nil || result.parkingPointID == parkingFloorStore.currentPoint?.id else {
            photoRecognitionStatuses[result.photoID] = .cancelled
            return
        }

        // Compare again if the active record changed while the alert was presented.
        let changes = overwriteChanges(for: result)
        if changes != proposal.changes {
            pendingParkingRecognitionResults.insert(result, at: 0)
            return
        }
        applyParkingRecognition(result, approvedChanges: changes)
    }

    private func resumeParkingRecognitionReviewAfterDismissal() {
        guard !parkingOverwriteIsDismissing else { return }
        parkingOverwriteIsDismissing = true
        Task { @MainActor in
            // The next alert needs to wait until the current one has dismissed.
            try? await Task.sleep(for: .milliseconds(350))
            parkingOverwriteIsDismissing = false
            reviewParkingRecognitionResults()
        }
    }

    private func applyParkingRecognition(_ result: ParkingPhotoRecognitionResult,
                                         approvedChanges: [ParkingPhotoOverwrite.Change] = []) {
        let current = currentParkingRecognitionFields
        for change in approvedChanges where change.field != "floor" {
            // An explicitly chosen value takes precedence over earlier photos.
            manualParkingFields[change.field] = change.replacement
        }
        var contribution = result.fields
        contribution["method"] = result.method.rawValue
        parkingPhotoContributions[result.photoID, default: [:]].merge(contribution) { _, new in new }

        let spot = result.fields["spot"] ?? current["spot"]
        let area = result.fields["area"] ?? current["area"]
        let point = parkingFloorStore.currentPoint
        let newFloor = result.fields["floor"]
        let replacesFloor = approvedChanges.contains { $0.field == "floor" }
        let index = newFloor.flatMap { ParkingFloorStore.parseFloorIndex($0, coordinate: point?.coordinate) }
        llmSpotNumber = spot?.isEmpty == false ? spot : nil
        llmAreaCode = area?.isEmpty == false ? area : nil
        let storedFloorText = point == nil ? llmFloorText : point?.llmFloorText
        llmFloorText = newFloor ?? storedFloorText
        if newFloor != nil {
            llmFloorIndex = index
        }
        parkingFloorStore.updateLLMData(
            spotNumber: llmSpotNumber, areaCode: llmAreaCode,
            floorText: llmFloorText, floorIndex: index, userConfirmedFloor: replacesFloor
        )
        photoRecognitionStatuses[result.photoID] = .complete
        hasParkingSpotData = true
        startParkingInfoSwitchTimer()
        saveParkingContributions()
    }

    private func parseParkingLLMResponse(_ text: String) -> [String: String] {
        let lines = text.components(separatedBy: .newlines)
        let coordinate = parkingFloorStore.currentPoint?.coordinate
        var contribution: [String: String] = [:]
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.contains("識別邏輯") || trimmed.contains("识别逻辑") { break }

            // Helper: extract value after "：" or ":", checking multiple keywords
            func extractValue(from line: String, keywords: [String]) -> String? {
                for keyword in keywords {
                    let label = line.replacingOccurrences(of: "**", with: "")
                        .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-*•")))
                    guard label.hasPrefix(keyword) else { continue }
                    for sep in ["：", ":"] {
                        let components = label.components(separatedBy: sep)
                        if components.count > 1, let val = components.last?.trimmingCharacters(in: .whitespacesAndNewlines), isValidParkingValue(val) {
                            return val
                        }
                    }
                }
                return nil
            }

            // Only accept short, concrete values — reject descriptive text
            func isValidParkingValue(_ val: String) -> Bool {
                if val.isEmpty || val == "-" || val == "无" || val == "沒有" || val == "没有" { return false }
                // Reject long descriptive sentences (>6 chars likely not a code)
                if val.count > 24 { return false }
                // Reject common "not found" phrases
                let reject = ["未", "需", "无法", "不能", "不确", "未知", "待", "暂"]
                for r in reject {
                    if val.contains(r) { return false }
                }
                return true
            }

            if let value = extractValue(from: trimmed, keywords: ["车位号", "車位號", "车位", "車位"]) {
                contribution["spot"] = value
            }
            if let value = extractValue(from: trimmed, keywords: ["区域号", "區域號", "区域", "區域"]) {
                contribution["area"] = value
            }
            if let floor = extractValue(from: trimmed, keywords: ["楼层", "樓層"]), floor.uppercased() != "B" {
                contribution["floor"] = ParkingFloorStore.cleanFloorText(floor, coordinate: coordinate) ?? floor
            }
        }
        if let area = contribution["area"] {
            contribution["area"] = ParkingPhotoRecognitionResult.areaLabel(area, spot: contribution["spot"])
        }
        return contribution
    }

    private func startParkingInfoSwitchTimer() {
        guard isInForeground else { return }
        parkingInfoSwitchTimer?.invalidate()
        parkingInfoSwitchTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { _ in
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.5)) {
                    self.parkingInfoDisplayMode.toggle()
                }
            }
        }
        // Show parking info immediately after recognition
        withAnimation(.easeInOut(duration: 0.5)) {
            parkingInfoDisplayMode = true
        }
    }

    private func resetParkingInfoSwitchTimer() {
        guard isInForeground else { return }
        parkingInfoSwitchTimer?.invalidate()
        parkingInfoSwitchTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { _ in
            DispatchQueue.main.async {
                withAnimation(.easeInOut(duration: 0.5)) {
                    self.parkingInfoDisplayMode.toggle()
                }
            }
        }
    }

    private static func parseFloorIndex(_ text: String) -> Int? {
        // 統一交俾 ParkingFloorStore：牌面樓層文字按當前樓層慣例（香港/內地）換算成內部指數
        ParkingFloorStore.parseFloorIndex(text)
    }

    /// 當前活躍停車點（updateLLMData 寫嘅都係佢）—— 換算樓層慣例同編輯器初始值用
    private var activeParkingPoint: ParkingPointRecord? {
        parkingFloorStore.currentPoint
    }

    private func stationaryActivityName(since anchor: Date) -> String? {
        guard let fix = locationManager.lastLocation, (0...80).contains(fix.horizontalAccuracy),
              CLLocationCoordinate2DIsValid(fix.coordinate), fix.timestamp >= anchor.addingTimeInterval(-10),
              (fix.speed < 0 || fix.speed < 1.5) else { return nil }
        let resolved = locationManager.resolvedName(near: fix.coordinate)
        if let resolved, !VisitPlaceName.isBroad(resolved, localities: locationManager.resolvedLocalities) { return resolved }
        let learned = tripPredictor.placeCatalog.values.lazy.compactMap { place -> (String, CLLocationDistance)? in
            guard !VisitPlaceName.isBroad(place.displayName, localities: locationManager.resolvedLocalities) else { return nil }
            let distance = fix.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
            return distance <= 70 ? (place.displayName, distance) : nil
        }.min { $0.1 < $1.1 }
        return learned?.0 ?? resolved
    }

    /// 開編輯器：樓層欄初始值用**當前顯示緊嘅樓層**（牌面文字優先，其次手動／預測指數格式化）
    private func openSpotEditor() {
        let current = currentParkingRecognitionFields
        editSpotNumber = current["spot"] ?? ""
        editAreaCode = current["area"] ?? ""
        editSpotNumberInitial = editSpotNumber
        editAreaCodeInitial = editAreaCode
        editFloorText = activeParkingPoint?.displayFloor ?? llmFloorText ?? ""
        editFloorTextInitial = editFloorText
        showSpotEditor = true
    }

    private func buildRecognitionLogicText() -> String {
        if parkingPhotoContributions.isEmpty {
            return llmRawResult == nil ? String(localized: "尚未進行識別") : String(localized: "未識別出可確認的車位資料")
        }
        var lines: [String] = []
        for (photoID, contribution) in parkingPhotoContributions {
            let shortID = photoID.uuidString.prefix(8)
            var parts: [String] = []
            if let s = contribution["spot"] { parts.append(String(localized: "車位") + ":\(s)") }
            if let a = contribution["area"] { parts.append(String(localized: "區域") + ":\(a)") }
            if let f = contribution["floor"] { parts.append(String(localized: "樓層") + ":\(f)") }
            let method = contribution["method"] == ParkingRecognitionMethod.foundationModels.rawValue
                ? "Foundation Models（裝置上）" : "快捷指令：\(llmShortcutName)"
            lines.append("[\(shortID)] \(method)\n\(parts.joined(separator: " "))")
        }
        return lines.joined(separator: "\n")
    }

    private func mergeAndDisplayParkingInfo() {
        let ordered = photoStorage.photos.compactMap { parkingPhotoContributions[$0.id] }
        let spot = manualParkingFields["spot"] ?? ordered.lazy.compactMap { $0["spot"] }.first
        let area = manualParkingFields["area"] ?? ordered.lazy.compactMap { $0["area"] }.first
        let point = parkingFloorStore.currentPoint
        let floor: String?
        if point?.isFloorConfirmed == true {
            floor = point?.llmFloorText
        } else {
            floor = ordered.lazy.compactMap { $0["floor"] }.first
        }
        llmSpotNumber = spot?.isEmpty == false ? spot : nil
        llmAreaCode = area?.isEmpty == false ? area : nil
        llmFloorText = floor
        llmFloorIndex = floor.flatMap(Self.parseFloorIndex)
        if llmSpotNumber != nil || llmAreaCode != nil || floor != nil {
            hasParkingSpotData = true
        }

        parkingFloorStore.updateLLMData(
            spotNumber: llmSpotNumber, areaCode: llmAreaCode, floorText: floor,
            floorIndex: llmFloorIndex
        )
        if hasLLMResult { startParkingInfoSwitchTimer() }
    }

    private func saveParkingContributions() {
        let d = Self.appGroupDefaults ?? .standard
        if let data = try? JSONEncoder().encode(parkingPhotoContributions) {
            d.set(data, forKey: "parkingPhotoContributions")
        }
        if manualParkingFields.isEmpty {
            d.removeObject(forKey: "parkingRecognitionEdits")
        } else if let data = try? JSONEncoder().encode(manualParkingFields) {
            d.set(data, forKey: "parkingRecognitionEdits")
        }
        d.synchronize()
    }

    private func loadParkingContributions() {
        let d = Self.appGroupDefaults ?? .standard
        if let data = d.data(forKey: "parkingPhotoContributions"),
           let decoded = try? JSONDecoder().decode([UUID: [String: String]].self, from: data) {
            parkingPhotoContributions = decoded
        }
    }

    private func clearParkingContributions() {
        cancelParkingImageRecognition()
        parkingPhotoContributions = [:]
        llmSpotNumber = nil
        llmAreaCode = nil
        llmFloorText = nil
        llmFloorIndex = nil
        llmRawResult = nil
        photoRecognitionStatuses.removeAll()
        manualParkingFields.removeAll()
        hasParkingSpotData = false
        parkingInfoSwitchTimer?.invalidate()
        parkingInfoSwitchTimer = nil
        let d = Self.appGroupDefaults ?? .standard
        d.removeObject(forKey: "parkingPhotoContributions")
        d.removeObject(forKey: "parkingRecognitionEdits")
        d.synchronize()
        // 清除 ParkingFloorStore 中的 LLM 數據
        parkingFloorStore.updateLLMData(spotNumber: nil, areaCode: nil, floorText: nil, floorIndex: nil)
    }

    @State private var lastETASuccessLocation: CLLocation?  // 上次成功計算時嘅位置

    private func refreshETA() {
        guard scenePhase == .active, markerOverview.mode != .airport, let dest = routingDestination,
              let loc = locationManager.lastLocation else {
            return
        }

        // 如果位置偏移超過 2km 且一直失敗，清空結果
        if let lastLoc = lastETASuccessLocation {
            let moved = loc.distance(from: lastLoc)
            if moved > 2000 {
                // 偏移太遠，清空舊結果
                drivingDistanceText = nil
                drivingDistanceMeters = nil
                drivingDistanceUpdatedAt = nil
                etaText = nil
                drivingETASeconds = nil
                lastETASuccessLocation = nil
            }
        }

        destinationManager.requestRoute(
            from: loc.coordinate,
            to: dest.coordinate,
            requestsAlternateRoutes: bestRouteRequestsAlternates
        ) { result in
            DispatchQueue.main.async {
                guard scenePhase == .active, markerOverview.mode != .airport, routingDestination?.id == dest.id,
                      let result, drivingDistanceUpdatedAt != result.calculatedAt else { return }
                let distance: Double? = result.route.distance
                let time: Double? = result.route.expectedTravelTime
                if let distance = distance {
                    meterManager.updateRouteDistance(distance, destinationID: dest.id, calculatedAt: result.calculatedAt)
                    if distance < 1000 {
                        drivingDistanceText = "\(Int(distance)) m"
                    } else {
                        drivingDistanceText = String(format: "%.1f km", distance / 1000)
                    }
                    drivingDistanceMeters = distance
                    drivingDistanceUpdatedAt = result.calculatedAt
                    lastETASuccessLocation = CLLocation(latitude: result.source.latitude, longitude: result.source.longitude)
                }
                if let time = time {
                    drivingETASeconds = time
                    let mins = Int(time / 60)
                    if mins < 60 {
                        etaText = "\(mins) mins"
                    } else {
                        let h = mins / 60
                        let m = mins % 60
                        etaText = "\(h)h \(m)m"
                    }
                    lastETASuccessLocation = CLLocation(latitude: result.source.latitude, longitude: result.source.longitude)
                }
            }
        }
    }

    private var distanceLabel: String {
        guard let dest = routingDestination else { return String(localized: "離目的地距離") }
        let name = dest.name.lowercased()
        if name.contains("home") || name.contains("家") {
            return String(localized: "離家距離")
        } else if name.contains("office") || name.contains("公司") {
            return String(localized: "離公司距離")
        }
        return String(format: String(localized: "離%@距離"), dest.name)
    }

    private struct DestinationPredictionTrigger: Equatable {
        let visitID: UUID
        let departed: Bool
    }

    private var destinationPredictionTrigger: DestinationPredictionTrigger? {
        guard scenePhase == .active, hasCompletedInitialStatusHydration, isDrivingForSpeedDashboard,
              let source = locationManager.visits.first else { return nil }
        // When a driver chooses “Not leaving yet”, a confirmed departure can retry.
        return DestinationPredictionTrigger(visitID: source.id, departed: hasDeparted || source.departureDate != nil)
    }

    /// A fresh, accurate fix can show departure before Core Location closes a visit.
    private func drivingFix(at now: Date) -> CLLocation? {
        guard let fix = locationManager.lastLocation, (0...50).contains(fix.horizontalAccuracy),
              abs(fix.timestamp.timeIntervalSince(now)) <= 10 else { return nil }
        if let motion = locationManager.currentMotionActivity, motion.confidence != .low {
            if motion.walking || motion.running || motion.cycling { return nil }
            if motion.automotive && !motion.stationary && fix.speed > 8 / 3.6 { return fix }
        }
        return fix.speed >= 5 ? fix : nil
    }

    private func updatePendingDeparture(for visit: LocationManager.VisitRecord, now: Date) {
        var pending = pendingVisitDeparture.flatMap { $0.visitID == visit.id ? $0 : nil }
        if let fix = drivingFix(at: now), fix.timestamp >= visit.arrivalDate {
            if pending == nil {
                pending = PendingVisitDeparture(visitID: visit.id, startedAt: fix.timestamp, lastMovingAt: fix.timestamp)
            } else if let existing = pending, fix.timestamp > existing.lastMovingAt {
                pending?.lastMovingAt = fix.timestamp
                pending?.stopped = false
            }
        } else if let existing = pending, !existing.stopped,
                  now.timeIntervalSince(existing.lastMovingAt) >= 120 {
            let stationaryFix = locationManager.lastLocation.map {
                $0.timestamp > existing.lastMovingAt && abs($0.timestamp.timeIntervalSince(now)) <= 10
                    && (0...50).contains($0.horizontalAccuracy) && (0..<0.6).contains($0.speed)
            } ?? false
            let stationaryMotion = locationManager.currentMotionActivity.map {
                $0.startDate > existing.lastMovingAt && $0.confidence != .low && $0.stationary
                    && !$0.walking && !$0.running && !$0.cycling
            } ?? false
            if stationaryFix || stationaryMotion { pending?.stopped = true }
        }
        // Once the foreground has resumed an accepted parking visit, discard its
        // temporary stopped override so the Live Activity stays parked on relock.
        if pending?.stopped == true, isInForeground, timerRunning,
           lastKnownArrivalDate == visit.arrivalDate,
           !ParkingEntryClock.ignoresVisit(arrival: visit.arrivalDate, dismissedThrough: parkingVisitsDismissedThrough) {
            pending = nil
        }
        if pendingVisitDeparture != pending { pendingVisitDeparture = pending }
    }

    private func updateVisitStatus() {
        guard locationManager.hasLoadedVisits else { return }
        if manualParkingStartedAt != nil, !hasDeparted {
            pendingVisitDeparture = nil
            visitStatus = "已泊車"
            isNonAutomotiveArrival = false
            hasParkingSpotData = true
            visitSecondaryStatus = nil
            return
        }
        guard let lastVisit = locationManager.visits.first else {
            pendingVisitDeparture = nil
            visitStatus = "已停留"
            isNonAutomotiveArrival = false
            hasParkingSpotData = true
            (Self.appGroupDefaults ?? .standard).set(false, forKey: "isNonAutomotiveArrival")
            if visitSecondaryStatus != nil {
                withAnimation(.easeInOut(duration: 0.22)) {
                    visitSecondaryStatus = nil
                }
            }
            return
        }
        
        var desiredSecondary: String? = nil
        
        if hasDeparted || lastVisit.departureDate != nil {
            pendingVisitDeparture = nil
            if showDepartedLabel {
                desiredSecondary = String(localized: "已離場")
            }
            
            // 离场后：CMMotionActivity 优先，GPS 速度辅助
            let gpsLocationChanged = isGPSLocationChanged()
            let motion = locationManager.currentMotionActivity
            let reliableMotion = motion?.confidence != .low && motion != nil
            let walkingMotion = reliableMotion && (motion?.walking == true || motion?.running == true)
                && motion?.stationary != true
            let cyclingMotion = reliableMotion && motion?.cycling == true && motion?.stationary != true
            let fix = locationManager.lastLocation
            let freshFix = fix.map { Date().timeIntervalSince($0.timestamp) < 10 && $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 50 } ?? false
            let speed = freshFix || isInForeground ? locationManager.speed : 0
            // Reading an old fix again is not fresh evidence of movement.
            let movementDate = freshFix ? (fix?.timestamp ?? Date()) : (motion?.startDate ?? Date())
            let confirmedStopped = (reliableMotion && motion?.stationary == true && motion?.automotive != true
                && motion?.walking != true && motion?.running != true && motion?.cycling != true)
                || (freshFix && (fix?.speed ?? -1) >= 0 && (fix?.speed ?? -1) < 0.6)
            if !isInForeground, reliableMotion, motion?.stationary == true,
               let stoppedAt = motion?.startDate, let lastMove = lastMovementTime, stoppedAt > lastMove {
                // A stationary transition dates the end of walking/driving even
                // when quiet GPS produced no intermediate fixes.
                lastMovementTime = stoppedAt
            }

            // Motion can lag behind departure; walking must not override driving speed.
            if reliableMotion && motion?.automotive == true && motion?.walking != true
                && motion?.running != true && motion?.cycling != true && speed > 1 {
                walkingStartTime = nil
                cyclingStartTime = nil
                visitStatus = "已開車"
                lastMovementTime = movementDate
            } else if (walkingMotion && (!freshFix || speed <= 20))
                || (motion?.walking == true && freshFix && speed > 1 && speed <= 12) {
                // 步行中：CMMotionActivity 說步行 + GPS 有移動 → 已步行
                if visitStatus != "已步行" {
                    walkingStartTime = Date()
                }
                visitStatus = "已步行"
                lastMovementTime = movementDate
            } else if cyclingMotion || (motion?.cycling == true && freshFix && speed > 3) {
                // 騎車中：CMMotionActivity 說騎車 + GPS 有移動 → 已騎車
                if visitStatus != "已騎車" {
                    cyclingStartTime = Date()
                }
                visitStatus = "已騎車"
                lastMovementTime = movementDate
            } else if speed > 8 || (speed > 5 && gpsLocationChanged) {
                // 開車中：GPS 速度快（CMMotionActivity 沒說步行/騎車才走這裡）
                if visitStatus != "已開車" {
                    walkingStartTime = nil
                    cyclingStartTime = nil
                }
                visitStatus = "已開車"
                lastMovementTime = movementDate
            } else if let lastMove = lastMovementTime {
                // 不在移动，检查是否已持续2分钟以上
                let stationaryDuration = Date().timeIntervalSince(lastMove)
                if stationaryDuration >= 120 && confirmedStopped {
                    visitStatus = "已停留"
                }
            } else {
                if let dep = departureTime ?? lastVisit.departureDate {
                    let elapsed = Date().timeIntervalSince(dep)
                    if elapsed < 120 {
                        // Manual departure: start stationary, wait for actual movement
                        // System-detected departure: assume driving (motion was the trigger)
                        visitStatus = manualDeparted ? "已停留" : "已開車"
                    } else if confirmedStopped {
                        visitStatus = "已停留"
                    }
                } else {
                    visitStatus = "已停留"
                }
            }
        } else {
            visitStatus = "已泊車"
            let automotive = lastVisit.isAutomotive
            isNonAutomotiveArrival = !automotive
            hasParkingSpotData = automotive || llmSpotNumber != nil || llmAreaCode != nil || llmFloorText != nil
            (Self.appGroupDefaults ?? .standard).set(isNonAutomotiveArrival, forKey: "isNonAutomotiveArrival")
            
            updatePendingDeparture(for: lastVisit, now: Date())
            if preDepartureDriving {
                desiredSecondary = String(localized: "已開車（未離場）")
            }
        }
        
        if desiredSecondary != visitSecondaryStatus {
            withAnimation(.easeInOut(duration: 0.22)) {
                visitSecondaryStatus = desiredSecondary
            }
        }
    }

    // MARK: - Live Activity sync

    /// Pushes the current visit state into the system Live Activity.
    private func syncLiveActivity(forceRefresh: Bool = false) {
        // visits 尚未載入時不結束活動（冷啟動保護）
        guard locationManager.hasLoadedVisits, !BackupController.shared.restoring else { return }
        guard !locationManager.visits.isEmpty || manualParkingStartedAt != nil else {
            GorillaActivityManager.shared.end()
            return
        }

        let d = Self.appGroupDefaults ?? .standard
        let latestVisit = locationManager.visits.first
        let departure = departureTime ?? latestVisit?.departureDate
        if !hasDeparted, manualParkingStartedAt == nil, latestVisit?.departureDate == nil,
           let pending = pendingVisitDeparture, pending.visitID == latestVisit?.id {
            // Core Location can report the departure after the drive is well
            // underway. Keep the activity useful without rewriting visit history.
            let content = GorillaActivityAttributes.ContentState(
                state: pending.stopped ? .stationary : .driving,
                startDate: pending.stopped ? pending.lastMovingAt : pending.startedAt,
                location: pending.stopped ? stationaryActivityName(since: pending.lastMovingAt) : nil,
                destinationName: destinationManager.selectedDestination?.name
            )
            GorillaActivityManager.shared.sync(content, forceRefresh: forceRefresh)
            return
        }

        let activityState: GorillaActivityState
        let anchor: Date

        switch visitStatus {
        case "已泊車":
            // 有車位資訊時強制顯示泊車
            activityState = (isNonAutomotiveArrival && !hasParkingSpotData) ? .nonAutomotiveParking : .parking
            anchor = parkingEntryTime
        case "已開車":
            activityState = .driving
            anchor = departure ?? parkingStartTime
        case "已步行":
            activityState = .walking
            anchor = walkingStartTime ?? departure ?? parkingStartTime
        case "已騎車":
            activityState = .cycling
            anchor = cyclingStartTime ?? departure ?? parkingStartTime
        default: // 已停留
            activityState = .stationary
            anchor = stationaryStartTime ?? departure ?? parkingEntryTime
        }

        var content = GorillaActivityAttributes.ContentState(
            state: activityState, startDate: anchor
        )
        if activityState == .parking || activityState == .nonAutomotiveParking {
            let automaticVisit = manualParkingStartedAt == nil && latestVisit?.departureDate == nil ? latestVisit : nil
            let arrival = automaticVisit?.arrivalDate ?? parkingStartTime
            let session = parkingFloorStore.session(forArrival: arrival)
            let sessionName = VisitPlaceName.cleaned(session?.locationName)
            let point = parkingFloorStore.currentPoint.flatMap { abs($0.createdAt.timeIntervalSince(arrival)) < 1 ? $0 : nil }
            if let automaticVisit {
                content.location = sessionName ?? VisitPlaceName.cleaned(parkingFloorStore.displayName(for: automaticVisit))
            } else if manualParkingStartedAt != nil {
                content.location = sessionName ?? point.flatMap { locationManager.resolvedName(near: $0.coordinate) }
                    ?? VisitPlaceName.cleaned(point?.address)
            }
            if d.string(forKey: "parkingEntryLocation") != content.location {
                d.set(content.location, forKey: "parkingEntryLocation")
                WidgetCenter.shared.reloadTimelines(ofKind: "ParkingTimerWidget")
            }
            content.area = session?.areaCode
            if activityState != .nonAutomotiveParking {
                content.floor = session?.floorDisplay
                content.spot = session?.spotNumber
            }
        } else {
            content.destinationName = destinationManager.selectedDestination?.name
            if activityState == .stationary { content.location = stationaryActivityName(since: anchor) }
        }

        GorillaActivityManager.shared.sync(content, forceRefresh: forceRefresh)
    }

    // 检查GPS位置是否有显著变化（>20米）
    private func isGPSLocationChanged() -> Bool {
        guard let currentLocation = locationManager.manager.location,
              let lastLocation = lastGPSLocation else {
            lastGPSLocation = locationManager.manager.location
            return false
        }
        
        let distance = currentLocation.distance(from: lastLocation)
        if distance > 12 {
            lastGPSLocation = currentLocation
            return true
        }
        return false
    }
    
    // MARK: - Camera Section
    private var cameraSection: some View {
        let camW: CGFloat = parkingMemoryUsesLandscapeLayout ? 304 : 338
        let camH: CGFloat = parkingMemoryUsesLandscapeLayout ? 211 : 235
        let camCR: CGFloat = parkingMemoryUsesLandscapeLayout ? 33 : 37
        return ZStack(alignment: .topLeading) {
            CameraPreviewView(isLandscape: parkingMemoryUsesLandscapeLayout, sessionRunning: isParkingCameraVisible,
                onPausedFrame: { image in
                    guard !isCameraActive else { return }
                    if let image { pausedCameraFrame = image }
                    withAnimation(.easeInOut(duration: 0.8)) { cameraFadeOpacity = 1 }
                }, onPreviewReady: cameraPreviewReady)
                .frame(width: camW, height: camH)
                .clipShape(RoundedRectangle(cornerRadius: camCR))
                .overlay(
                    RoundedRectangle(cornerRadius: camCR)
                        .stroke(Color.white.opacity(0.6), lineWidth: 4)
                )

            // Keep only the last preview frame in memory while the sensor is stopped.
            ZStack {
                if let image = pausedCameraFrame {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: camW, height: camH)
                        .blur(radius: 16 * cameraFadeOpacity)
                }
                Color.black.opacity(0.12 * cameraFadeOpacity)
            }
                .frame(width: camW, height: camH)
                .clipShape(RoundedRectangle(cornerRadius: camCR))
                .overlay(
                    RoundedRectangle(cornerRadius: camCR)
                        .stroke(Color.white.opacity(0.6), lineWidth: 4)
                )
                .overlay(
                    VStack(spacing: 10) {
                        ParkingPreviewBreathingIcon(isBreathing: viewfinderBreathe && cameraFadeOpacity > 0.5 && !isCameraActive)
                        Text(String(localized: "輕觸以開啟相機"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .opacity(cameraFadeOpacity > 0.5 ? 1 : 0)
                )
                .opacity(isCameraActive ? cameraFadeOpacity : (pausedCameraFrame == nil ? cameraFadeOpacity : 1))
                .allowsHitTesting(cameraFadeOpacity > 0.5)
                .onTapGesture {
                    activateCamera()
                }

            cameraDimOverlay
            // When paused, taps on the preview reopen the camera.
            cameraPhotoStack
            // captureAnimationOverlay — 改用縮略圖自身動畫，避免閃退
            EmptyView()
            cameraButton
                .allowsHitTesting(cameraButtonBlurIn && !showingExpandedPhotos && photoStorage.photos.count < PhotoStorage.maxPhotos)

            // VLM 車位識別開關（照片預覽框左下角細玻璃鈕）
            ParkingRecognitionToggle(enabled: Binding(
                get: { vlmRecognitionEnabled && !(isNonAutomotiveArrival && !hasParkingSpotData) },
                set: { vlmRecognitionEnabled = $0 }))
            .disabled(isNonAutomotiveArrival && !hasParkingSpotData)
            .position(x: 26, y: camH - 26)

            if deletingPhotoID == nil, showDeleteButton, !isSwipingPhoto,
               let index = selectedPhotoIndex, photoStorage.photos.indices.contains(index) {
                selectedPhotoControls(index: index, cameraSize: CGSize(width: camW, height: camH))
                    .transition(.opacity)
            }

            // Thumbnail-only tap area for expanding (top-left, matching thumb position)
            if !showingExpandedPhotos {
                Color.clear
                    .frame(width: parkingMemoryUsesLandscapeLayout ? 72 : 80, height: parkingMemoryUsesLandscapeLayout ? 63 : 70)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                            showingExpandedPhotos = true
                            selectedPhotoIndex = nil
                        }
                    }
            }
        }
        .frame(width: camW, height: camH)
    }

    private func selectedPhotoControls(index: Int, cameraSize: CGSize) -> some View {
        let photo = photoStorage.photos[index]
        let photoSize = ParkingPhotoLayout.selectedSize(cameraHeight: cameraSize.height)
        let fields = parkingPhotoContributions[photo.id] ?? [:]
        let status = photoRecognitionStatuses[photo.id] ?? (fields.isEmpty ? nil : .complete)
        let area = fields["area"].flatMap { ParkingPhotoRecognitionResult.areaLabel($0, spot: fields["spot"]) }
        let values = [fields["spot"], area, fields["floor"]].compactMap { $0 }
        return ZStack {
            HStack(spacing: 8) {
                Button {
                    triggerSmokyDissolve(index: index)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .glassEffect(.clear.interactive(), in: .circle)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "刪除"))

                Spacer(minLength: 6)

                Button {
                    if let image = photo.image {
                        recognizeParkingWithLLM(image: image, photoID: photo.id)
                    } else {
                        photoRecognitionStatuses[photo.id] = .failed(String(localized: "未能讀取相片"))
                    }
                } label: {
                    Label(String(localized: "重新識別車位資訊"), systemImage: "arrow.clockwise")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.45), radius: 1, y: 1)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .glassEffect(.clear.interactive(), in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(status?.isBusy == true || (isNonAutomotiveArrival && !hasParkingSpotData))
                .accessibilityIdentifier("parkingPhotoRecognizeAgain")
            }
            .padding(.horizontal, 12)
            .padding(.top, 7)
            .frame(maxHeight: .infinity, alignment: .top)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    photoStatusIcon(status)
                    Text(String(format: String(localized: "相片 %d"), index + 1))
                        .fontWeight(.semibold)
                }
                Text(status?.title ?? String(localized: "尚未進行識別"))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if case let .failed(message) = status {
                    Text(message).lineLimit(2)
                } else if !values.isEmpty {
                    Text(values.joined(separator: " · ")).lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("parkingPhotoStatus.\(index + 1)")
            .frame(maxWidth: min(190, photoSize.width - 54), alignment: .trailing)
            .padding([.trailing, .bottom], 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .allowsHitTesting(false)
        }
        .frame(width: photoSize.width, height: photoSize.height)
        .frame(width: cameraSize.width, height: cameraSize.height)
    }

    @ViewBuilder
    private func photoStatusIcon(_ status: ParkingPhotoRecognitionStatus?) -> some View {
        if status == .recognizing {
            ProgressView().tint(.primary).controlSize(.mini)
        } else {
            let symbol = switch status {
            case .queued, .ready: "clock"
            case .awaitingOverwriteConfirmation: "ellipsis.circle"
            case .complete: "checkmark.circle.fill"
            case .failed: "exclamationmark.circle"
            case .cancelled: "minus.circle"
            default: "circle.dashed"
            }
            Image(systemName: symbol)
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
        }
    }

    private var cameraDimOverlay: some View {
        let dimOpacity = showingExpandedPhotos ? (selectedPhotoIndex != nil ? 0.65 : 0.45) : 0
        let camW: CGFloat = parkingMemoryUsesLandscapeLayout ? 304 : 338
        let camH: CGFloat = parkingMemoryUsesLandscapeLayout ? 211 : 235
        let camCR: CGFloat = parkingMemoryUsesLandscapeLayout ? 33 : 37
        return Color.black.opacity(dimOpacity)
            .frame(width: camW, height: camH)
            .clipShape(RoundedRectangle(cornerRadius: camCR))
            .animation(.easeInOut(duration: 0.3), value: selectedPhotoIndex)
            .animation(.easeInOut(duration: 0.3), value: showingExpandedPhotos)
            .contentShape(Rectangle())
            .allowsHitTesting(showingExpandedPhotos)
            .onTapGesture {
                guard showingExpandedPhotos else { return }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                    if let idx = selectedPhotoIndex {
                        resetTilt(index: idx)
                        selectedPhotoIndex = nil
                    } else {
                        showingExpandedPhotos = false
                        selectedPhotoIndex = nil
                    }
                    tiltAngleX = [:]
                    tiltAngleY = [:]
                }
            }
    }

    private var cameraPhotoStack: some View {
        let photos = photoStorage.photos
        let count = photos.count
        return ZStack {
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                // Skip by ID — an index-based check would wrongly hide the next
                // photo when indices shift after the deleted one is removed
                if photo.id != deletingPhotoID {
                    let isNewPhoto = photo.id == animatingPhotoID
                    CameraPhotoItem(
                        photo: photo,
                        index: index,
                        totalCount: count,
                        isExpanded: showingExpandedPhotos,
                        isSelected: selectedPhotoIndex == index,
                        tiltX: tiltAngleX[index] ?? 0,
                        tiltY: tiltAngleY[index] ?? 0,
                        isLandscape: parkingMemoryUsesLandscapeLayout,
                        swipeOffset: (selectedPhotoIndex == index) ? photoSwipeOffset : 0,
                        isSwiping: selectedPhotoIndex == index && isPhotoSwiping,
                        isAnimatingOut: photoAnimatingOutIndex == index,
                        swipePhotoScale: swipePhotoScale,
                        isSwipingPhoto: isSwipingPhoto,
                        entranceScale: isNewPhoto ? 0.1 : 1.0
                    )
                    .opacity(isNewPhoto ? 0.0 : 1.0)
                    .animation(.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.45), value: animatingPhotoID)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                            if showingExpandedPhotos {
                                let wasSelected = selectedPhotoIndex == index
                                if wasSelected {
                                    // Deselect — reset tilt
                                    resetTilt(index: index)
                                    selectedPhotoIndex = nil
                                    showDeleteButton = false
                                } else {
                                    // Select new — reset old, trigger TILT on new
                                    if let oldIdx = selectedPhotoIndex {
                                        resetTilt(index: oldIdx)
                                    }
                                    selectedPhotoIndex = index
                                    triggerTiltEffect(index: index)
                                    // Show delete button after selection settles
                                    showDeleteButton = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                            if selectedPhotoIndex == index, deletingPhotoID == nil {
                                                showDeleteButton = true
                                            }
                                        }
                                    }
                                }
                            } else {
                                // 緊湊態：點擊縮圖展開照片堆疊
                                showingExpandedPhotos = true
                                selectedPhotoIndex = nil
                            }
                        }
                    }
                }
            }
            // Smoky Dissolve overlay — inside the same ZStack/frame so positioning matches exactly
            cameraDissolveOverlay
        }
        .frame(width: parkingMemoryUsesLandscapeLayout ? 304 : 338, height: parkingMemoryUsesLandscapeLayout ? 211 : 235, alignment: .center)
        .mask(
            Group {
                if showingExpandedPhotos {
                    RoundedRectangle(cornerRadius: isLandscape ? 37 : 37)
                } else {
                    Rectangle()
                }
            }
        )
        .gesture(
            DragGesture(minimumDistance: 20)
                .onEnded { value in
                    guard showingExpandedPhotos, selectedPhotoIndex != nil, photos.count > 1 else { return }
                    let horizontal = value.translation.width
                    let vertical = value.translation.height

                    // Only respond to clear horizontal swipes
                    guard abs(horizontal) > abs(vertical) * 0.5 else { return }

                    let direction: CGFloat = horizontal < 0 ? -1 : 1
                    let nextIndex: Int
                    if horizontal < 0 {
                        nextIndex = ((selectedPhotoIndex ?? 0) + 1) % photos.count
                    } else {
                        nextIndex = ((selectedPhotoIndex ?? 0) - 1 + photos.count) % photos.count
                    }
                    let oldIndex = selectedPhotoIndex ?? 0

                    // Hide delete button immediately
                    withAnimation(.easeOut(duration: 0.15)) {
                        showDeleteButton = false
                    }

                    // ═══════════════════════════════════════════════════════
                    // New photo starts enlarging FIRST
                    // ═══════════════════════════════════════════════════════
                    triggerTiltEffect(index: nextIndex)

                    // ═══════════════════════════════════════════════════════
                    // Phase 1: Slide out + shrink (0.15s after TILT)
                    // ═══════════════════════════════════════════════════════
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        let camH: CGFloat = parkingMemoryUsesLandscapeLayout ? 211 : 235
                        let expandedH: CGFloat = 32 * 3.8
                        let fullScale = ParkingPhotoLayout.selectedSize(cameraHeight: camH).height / expandedH
                        isSwipingPhoto = true
                        swipePhotoScale = fullScale

                        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                            photoSwipeOffset = direction * 180
                        }
                        withAnimation(.easeOut(duration: 0.8)) {
                            swipePhotoScale = 0.85
                        }
                    }

                    // ═══════════════════════════════════════════════════════
                    // Phase 2: Drop z-index once photo is near the edge
                    // ═══════════════════════════════════════════════════════
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                        photoAnimatingOutIndex = oldIndex
                        isPhotoAnimatingOut = true
                    }

                    // ═══════════════════════════════════════════════════════
                    // Phase 3: Slide back to stack (photo already at stack scale)
                    // ═══════════════════════════════════════════════════════
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                        withAnimation(.spring(response: 0.7, dampingFraction: 0.82)) {
                            photoSwipeOffset = 0
                        }
                        isPhotoSwiping = false
                        isPhotoAnimatingOut = false
                        photoAnimatingOutIndex = nil

                        // Deselect old photo
                        resetTilt(index: oldIndex)
                        selectedPhotoIndex = nextIndex
                        isSwipingPhoto = false
                        swipePhotoScale = 1

                        // Show delete button after settle
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                if selectedPhotoIndex == nextIndex, deletingPhotoID == nil {
                                    showDeleteButton = true
                                }
                            }
                        }
                    }
                }
        )
    }

    // MARK: - Smoky Dissolve overlay — matches selected photo exactly, including in-flight TILT
    private var cameraDissolveOverlay: some View {
        Group {
            if deletingPhotoID != nil, let img = deletingImage {
                let expandedH: CGFloat = 32 * 3.8
                let cameraHeight: CGFloat = parkingMemoryUsesLandscapeLayout ? 211 : 235
                let selectedScale = ParkingPhotoLayout.selectedSize(cameraHeight: cameraHeight).height / expandedH
                let delTiltX = tiltAngleX[deletingIndex ?? -1] ?? 0
                let delTiltY = tiltAngleY[deletingIndex ?? -1] ?? 0
                let delTiltScale: CGFloat = 1.0 + abs(delTiltX) * 0.003
                let delTiltShadow: CGFloat = abs(delTiltX) * 0.5
                let delTiltLiftY: CGFloat = -abs(delTiltX) * 0.3
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46 * 3.8, height: expandedH)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.6), lineWidth: 2.0 / selectedScale)
                    )
                    // Same TILT transform as CameraPhotoItem — seamless handoff
                    .shadow(color: .black.opacity(0.4), radius: delTiltShadow, y: delTiltShadow * 0.5)
                    .scaleEffect(delTiltScale)
                    .offset(y: delTiltLiftY)
                    .rotation3DEffect(.degrees(delTiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
                    .rotation3DEffect(.degrees(delTiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                    .scaleEffect(selectedScale)
                    .blur(radius: deleteBlur)
                    .opacity(deleteOpacity)
                    .offset(y: deleteOffsetY)
                    .allowsHitTesting(false)
                    .zIndex(200)
            }
        }
    }

    private var captureAnimationOverlay: some View {
        let camW: CGFloat = isLandscape ? 304 : 338
        let camH: CGFloat = isLandscape ? 211 : 235
        let thumbScale: CGFloat = 46.0 / camW
        return VStack(spacing: 0) {
            if animatingPhotoID != nil, let img = animatingPhotoImage {
                let isFinal = animatingPhotoPhase == 1
                let containerScale: CGFloat = isFinal ? thumbScale : 0.1
                let imageScale: CGFloat = isFinal ? 1.0 : 1.2
                let opacity: Double = isFinal ? 1.0 : 0.2
                let cr: CGFloat = isFinal ? 5 : (isLandscape ? 33 : 37)

                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(imageScale)
                    .frame(width: camW, height: camH)
                    .clipShape(RoundedRectangle(cornerRadius: cr))
                    .overlay(
                        RoundedRectangle(cornerRadius: cr)
                            .stroke(Color.white.opacity(0.8), lineWidth: isFinal ? 1.0 / thumbScale : 4)
                    )
                    .scaleEffect(containerScale)
                    .rotationEffect(.degrees(animatingPhotoRotation))
                    .offset(x: animatingPhotoOffsetX, y: animatingPhotoOffsetY)
                    .opacity(opacity)
                    .allowsHitTesting(false)
                    .zIndex(100)
            }
        }
    }

    private var cameraButton: some View {
        let cameraVisible = cameraButtonBlurIn && !showingExpandedPhotos && photoStorage.photos.count < PhotoStorage.maxPhotos
        return Button(action: { capturePhoto() }) {
            ZStack {
                Color.clear
                    .frame(width: 66, height: 166)
                    .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 24))
                ClockDrivenContent(clock: animationClock, running: cameraVisible) { elapsed in
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let t = elapsed * 0.3
                        ZStack {
                            Circle()
                                .fill(Color(hex: "3497FF").opacity(0.85))
                                .blur(radius: 18)
                                .frame(width: 112, height: 112)
                                .offset(x: w * 0.5 + CGFloat(sin(t * 0.5)) * w * 0.4 - 56,
                                        y: h * 0.5 + CGFloat(cos(t * 0.4)) * h * 0.35 - 56)
                            Circle()
                                .fill(Color(hex: "FFC46D").opacity(0.85))
                                .frame(width: 124, height: 124)
                                .blur(radius: 18)
                                .offset(x: w * 0.5 + CGFloat(sin(t * 0.4 + 2)) * w * 0.35 - 62,
                                        y: h * 0.5 + CGFloat(cos(t * 0.35 + 2)) * h * 0.3 - 62)
                            Circle()
                                .fill(Color(hex: "FF825C").opacity(0.85))
                                .frame(width: 102, height: 102)
                                .blur(radius: 18)
                                .offset(x: w * 0.5 + CGFloat(sin(t * 0.6 + 4)) * w * 0.38 - 51,
                                        y: h * 0.5 + CGFloat(cos(t * 0.45 + 4)) * h * 0.35 - 51)
                        }
                    }
                    .frame(width: 57, height: 158)
                }
                .clipShape(.rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.white.opacity(0.2), lineWidth: 1.6))
                Image(systemName: "camera.fill")
                    .font(.system(size: 27))
                    .foregroundStyle(.white)
            }
            .frame(width: 66, height: 166)
        }
        .buttonStyle(.plain)
        .scaleEffect(isCapturePressed ? 0.88 : 1.0)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isCapturePressed)
        .onLongPressGesture(minimumDuration: .infinity, pressing: { pressing in
            isCapturePressed = pressing
        }, perform: {})
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, 10)
        .blur(radius: cameraVisible ? 0 : 12)
        .opacity(cameraVisible ? 1 : 0)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: cameraButtonBlurIn)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: showingExpandedPhotos)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: photoStorage.photos.count)
    }

    // MARK: - GPS Status Badge
    private var homeStatusControls: some View {
        HStack(spacing: 8) {
            if tripRecordingEnabled {
                Button { showingTripReplay = true } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .modifier(GorillaCapsuleGlass(cornerRadius: 22))
                .accessibilityLabel(String(localized: "Trip Replay"))
                .accessibilityIdentifier("homeTripReplay")
            }
            gpsStatusBadge
        }
    }

    @State private var gpsGlowPhase: CGFloat = 0  // 0 = 脈動起點（出現），1 = 擴散到最外圍
    @State private var gpsShowsMapDetails = false
    @State private var gpsDetailsPinned = false

    private var gpsStatusBadge: some View {
        Button {
            if markerOverview.mode == .airport {
                showingMarkerOverviewChoices = true
            } else if !gpsShowsMapDetails {
                gpsDetailsPinned = true
                withAnimation(.easeInOut(duration: 0.2)) { gpsShowsMapDetails = true }
            } else if hkDetailMode {
                TrafficCameraStore.shared.selected = nil
                ParkingMeterManager.shared.selectedMeter = nil
                dismissLPGStation()
                markerOverview.mode = .nearby
                gpsDetailsPinned = false
            } else {
                showingMarkerOverviewChoices = true
                gpsDetailsPinned = false
            }
        } label: {
            gpsStatusBadgeLabel
        }
        .buttonStyle(.plain)
        .modifier(GorillaCapsuleGlass(cornerRadius: 22))
        .accessibilityIdentifier("gpsMarkerOverview")
        .popover(isPresented: $showingMarkerOverviewChoices, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            MapMarkerOverviewMenu { mode in
                showingMarkerOverviewChoices = false
                enterMarkerOverview(mode)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
                guard !Task.isCancelled else { return }
                if markerOverview.mode != .airport && !showingMarkerOverviewChoices && !gpsDetailsPinned {
                    withAnimation(.easeInOut(duration: 0.4)) { gpsShowsMapDetails.toggle() }
                }
            }
        }
    }

    private var gpsStatusBadgeLabel: some View {
        let showsMapDetails = gpsShowsMapDetails || markerOverview.mode == .airport
        return HStack(spacing: 6) {
            ZStack {
                if showsMapDetails {
                    Image(systemName: "map").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary).transition(.opacity)
                } else {
                    Circle()
                .fill(gpsColor)
                .frame(width: 8, height: 8)
                .animation(.easeInOut(duration: 0.5), value: gpsColor)
                .phaseAnimator([false, true]) { content, phase in
                    content
                        .scaleEffect(phase ? 0.9 : 0.8)
                } animation: { _ in
                    .easeInOut(duration: 1.2).repeatForever(autoreverses: true)
                }
                }
            }.frame(width: 12, height: 12)

            ZStack {
                Text("地圖詳情").hidden()
                Text(gpsLabel).hidden()
                if showsMapDetails {
                    Text("地圖詳情").transition(.opacity)
                } else {
                    Text(gpsLabel).transition(.opacity)
                        .animation(.easeInOut(duration: 0.5), value: gpsLabel)
                }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .overlay(alignment: .leading) {
            // 光暈：從圓點位置向外擴散，覆蓋膠囊後淡出
            GeometryReader { geo in
                let capsuleWidth = geo.size.width
                // 圓點中心距離 leading edge = 18 (padding) + 4 (半徑)
                let dotCenterX: CGFloat = 22
                // 需要放大多少倍才能覆蓋整個膠囊
                let requiredScale = max(capsuleWidth * 1.5 / 8.0, 20)
                Circle()
                    .fill(gpsColor.opacity(0.5))
                    .frame(width: 8, height: 8)
                    .scaleEffect(gpsGlowPhase * requiredScale)
                    .opacity(gpsGlowPhase < 0.8 ? 0.5 : 0.5 * (1 - (gpsGlowPhase - 0.8) / 0.2))
                    .position(x: dotCenterX, y: geo.size.height / 2)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(.rect(cornerRadius: 22))
        .contentShape(Capsule())
        .onChange(of: locationManager.gpsQuality) { _, _ in
            // GPS 狀態變化觸發光暈脈動：出現 → 擴散 → 淡出
            withAnimation(.easeOut(duration: 1.8)) {
                gpsGlowPhase = 1
            }
            // 動畫結束後重置，準備下一次觸發
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) {
                gpsGlowPhase = 0
            }
        }
    }

    private func startAirportDropOffRoute(_ airline: AirportDropOffCatalog.Airline) {
        guard scenePhase == .active, markerOverview.mode == .airport else { return }
        showInteractiveHomeMap()
        clearAirportRoute()
        guard let number = airline.dropOffZones.first,
              let zone = AirportDropOffCatalog.bundled.zones?.first(where: { $0.terminal == airline.terminal && $0.number == number }) else {
            airportRouteMessage = String(localized: "未有此落客區的可靠地圖坐標，暫不能計算路線距離。")
            return
        }
        // Show the recommendation even while waiting for a usable GPS fix.
        markerOverview.airportTarget = zone
        airportRouteMessage = String(localized: "尚未取得目前位置")
        if let location = locationManager.lastLocation { refreshAirportRoute(from: location, force: true) }
    }

    private func refreshAirportRoute(from location: CLLocation, force: Bool = false) {
        guard scenePhase == .active, markerOverview.mode == .airport,
              let zone = markerOverview.airportTarget, location.horizontalAccuracy >= 0,
              abs(location.timestamp.timeIntervalSinceNow) < 30 else { return }
        let token = airportRouteToken
        let target = CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude)
        airportDirections.requestRoute(from: location.coordinate, to: target, force: force) { result in
            DispatchQueue.main.async {
                guard scenePhase == .active, markerOverview.mode == .airport, airportRouteToken == token else { return }
                guard let result else {
                    if airportRoute == nil && !airportDirections.isCalculatingRoute {
                        airportRouteMessage = String(localized: "暫時找不到可行駕駛路線")
                    }
                    return
                }
                guard airportRoute?.calculatedAt != result.calculatedAt else { return }
                airportRoute = result
                airportRouteMessage = nil
            }
        }
        if airportRoute == nil && airportDirections.isCalculatingRoute {
            airportRouteMessage = String(localized: "正在計算路線")
        }
    }

    private func enterMarkerOverview(_ mode: MapMarkerOverviewMode) {
        guard markerOverview.mode != mode else { return }
        if mode == .airport || mode == .lpg {
            locationManager.restoreNavigationAccuracy()
            locationManager.startLocationServicesIfNeeded()
        }
        if markerOverview.mode == .airport || mode == .airport {
            airportGuideStage = .button
            clearAirportRoute()
        }
        if mode == .airport {
            markerOverview.airportAnimateEntry = showsHomeMap
            routeArrivalSince = nil
            offRouteStrikeCount = 0
        }
        selectedParkingPointID = nil
        selectedHKLocation = nil
        markerOverview.selectedLPGStation = nil
        ParkingMeterManager.shared.selectedMeter = nil
        TrafficCameraStore.shared.selected = nil
        markerOverview.mode = mode
        showInteractiveHomeMap()
    }

    private func handleAirportBlankTap() {
        guard !showingMarkerOverviewChoices else { return }
        if airportGuideStage == .input {
            // The first blank tap is the input's close action, not a guide exit.
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                airportGuideStage = .button
            }
        } else {
            dismissAirportGuide()
        }
    }

    private func clearAirportRoute() {
        airportRouteToken = UUID()
        airportDirections.invalidateRoute()
        airportRoute = nil
        airportRouteMessage = nil
        markerOverview.airportTarget = nil
    }

    private func dismissAirportGuide() {
        clearAirportRoute()
        airportGuideStage = .button
        withAnimation(.easeOut(duration: 0.25)) {
            markerOverview.mode = .nearby
        }
        gpsDetailsPinned = false
        refreshETA()
    }

    private var gpsColor: Color {
        let base: Color
        switch locationManager.gpsQuality {
        case .good: base = .green
        case .poor: base = .yellow
        case .bad: base = .red
        case .unknown: base = .gray
        }
        // 黑武士模式：降低飽和度，用金色調
        if darkKnightMode {
            return Color(hex: "FFC46D") ?? base
        }
        return base
    }

    private var gpsLabel: String {
        switch locationManager.gpsQuality {
        case .good: return String(localized: "GPS Ready")
        case .poor: return String(localized: "GPS Weak")
        case .bad: return String(localized: "GPS Lost")
        case .unknown: return String(localized: "GPS Waiting")
        }
    }
    
    // MARK: - Entrance Effect
    private func triggerEntranceEffect() {
        let startTime = Date()
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { timer in
            MainActor.assumeIsolated {
                let t = Date().timeIntervalSince(startTime)
                let duration: Double = 3.0
                if t < duration {
                    let u = t / duration
                    animationClock.speedMultiplier = 1 + (5.0 - 1) * pow(1 - u, 2)
                } else {
                    animationClock.speedMultiplier = 1.0
                    timer.invalidate()
                }
            }
        }
    }
    
    // MARK: - TILT center-lift trigger
    /// Triggers a center-lift animation on the selected photo.
    /// Phase 1: center rises sharply (like grabbing the middle of a towel).
    /// Phase 2: corners catch up — paper settles flat with a bounce.
    private func triggerTiltEffect(index: Int) {
        // Phase 1: gentle lift — slower response so it enlarges gradually
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) {
            tiltAngleX[index] = -18
            tiltAngleY[index] = Double.random(in: -8...8)
        }
        // Phase 2: settle flat — longer response for a leisurely bounce
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) {
                self.tiltAngleX[index] = 0
                self.tiltAngleY[index] = 0
            }
        }
    }

    private func resetTilt(index: Int) {
        tiltAngleX[index] = 0
        tiltAngleY[index] = 0
    }

    // MARK: - Smoky Dissolve delete — dissolve → 0.5s → remove + auto-select next
    private func triggerSmokyDissolve(index: Int) {
        guard index < photoStorage.photos.count else { return }
        let photo = photoStorage.photos[index]
        let targetID = photo.id
        // Snapshot the image — deletePhoto evicts cache AND deletes file
        deletingImage = photo.image
        deletingPhotoID = targetID
        deletingIndex = index
        showDeleteButton = false
        // Do NOT reset tilt — the overlay reads live values and settles naturally

        // Start dissolve animation
        withAnimation(.easeInOut(duration: 0.85)) {
            deleteBlur = 20
            deleteOpacity = 0
            deleteOffsetY = 25
        }

        // After 0.5s — dissolve is ~87% done (opacity ≈ 0.13)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
                // Remove photo from storage
                photoStorage.deletePhoto(photo)
                self.cancelRecognition(for: targetID)
                // Remove this photo's parking info contribution
                self.parkingPhotoContributions.removeValue(forKey: targetID)
                self.mergeAndDisplayParkingInfo()
                self.saveParkingContributions()
                // Re-index tilt dicts
                let idx = index
                var newTiltAngleX: [Int: Double] = [:]
                var newTiltAngleY: [Int: Double] = [:]
                for (k, v) in tiltAngleX where k < idx {
                    newTiltAngleX[k] = v
                }
                for (k, v) in tiltAngleX where k > idx {
                    newTiltAngleX[k - 1] = v
                }
                for (k, v) in tiltAngleY where k < idx {
                    newTiltAngleY[k] = v
                }
                for (k, v) in tiltAngleY where k > idx {
                    newTiltAngleY[k - 1] = v
                }
                tiltAngleX = newTiltAngleX
                tiltAngleY = newTiltAngleY
                // Auto-select the next photo (the one that shifts into the deleted slot)
                if photoStorage.photos.isEmpty {
                    selectedPhotoIndex = nil
                    showingExpandedPhotos = false
                } else {
                    selectedPhotoIndex = min(idx, photoStorage.photos.count - 1)
                }
            }
            // TILT flourish on the auto-selected photo
            if !photoStorage.photos.isEmpty {
                let newIdx = min(index, photoStorage.photos.count - 1)
                triggerTiltEffect(index: newIdx)
                // Show delete button after selection settles
                showDeleteButton = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        if selectedPhotoIndex != nil, deletingPhotoID == nil {
                            showDeleteButton = true
                        }
                    }
                }
            }
            // Clean up dissolve state
            deletingPhotoID = nil
            deletingIndex = nil
            deletingImage = nil
            deleteBlur = 0
            deleteOpacity = 1.0
            deleteOffsetY = 0
        }
    }
}

extension Notification.Name {
    static let captureParkingPhoto = Notification.Name("captureParkingPhoto")
    static let timePhasePreviewChanged = Notification.Name("timePhasePreviewChanged")
}

// MARK: - Camera Preview
struct CameraPreviewView: UIViewRepresentable {
    enum CaptureChannel {
        case parking, recognitionPreview

        var request: Notification.Name {
            self == .parking ? .captureParkingPhoto : Notification.Name("captureParkingPreviewPhoto")
        }

        var result: Notification.Name {
            self == .parking ? .parkingPhotoCaptured : Notification.Name("parkingPreviewPhotoCaptured")
        }
    }

    var isLandscape: Bool = false
    var sessionRunning: Bool = true
    var onPausedFrame: ((UIImage?) -> Void)? = nil
    var onPreviewReady: (() -> Void)? = nil
    var captureChannel: CaptureChannel = .parking
    
    func makeUIView(context: Context) -> UIView {
        let view = CameraPreviewSurface(frame: .zero)
        view.backgroundColor = .black

        #if targetEnvironment(simulator)
        let label = UILabel()
        label.text = "📷"
        label.font = .systemFont(ofSize: 48)
        label.textAlignment = .center
        label.frame = view.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
        return view
        #else
        let session = AVCaptureSession()
        session.sessionPreset = .iFrame1280x720

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            return view
        }

        if session.canAddInput(input) {
            session.addInput(input)
        }

        let output = AVCapturePhotoOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
        }

        if onPausedFrame != nil {
            let frames = AVCaptureVideoDataOutput()
            frames.alwaysDiscardsLateVideoFrames = true
            frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            if session.canAddOutput(frames) {
                session.addOutput(frames)
                frames.connection(with: .video)?.isEnabled = false
                context.coordinator.frames = frames
            }
        }

        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        let camW: CGFloat = isLandscape ? 304 : 338
        let camH: CGFloat = isLandscape ? 211 : 235
        previewLayer.cornerRadius = isLandscape ? 33 : 37
        previewLayer.masksToBounds = true
        previewLayer.frame = CGRect(x: 0, y: 0, width: camW, height: camH)

        // 横屏时设置真正的横屏输出方向（不再旋转）
        if isLandscape, let connection = previewLayer.connection {
            if connection.isVideoOrientationSupported {
                connection.videoOrientation = .landscapeRight
            }
        }

        view.layer.addSublayer(previewLayer)
        view.previewLayer = previewLayer
        view.clipsToBounds = true

        context.coordinator.session = session
        context.coordinator.previewLayer = previewLayer
        context.coordinator.output = output
        context.coordinator.isLandscape = isLandscape

        context.coordinator.setRunning(sessionRunning, onPausedFrame: onPausedFrame,
                                       onReady: onPreviewReady)

        return view
        #endif
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.isLandscape = isLandscape
        #if targetEnvironment(simulator)
        guard context.coordinator.simulatorRunning != sessionRunning else { return }
        context.coordinator.simulatorRunning = sessionRunning
        let image = !sessionRunning && !uiView.bounds.isEmpty
            ? UIGraphicsImageRenderer(bounds: uiView.bounds).image { _ in
                uiView.drawHierarchy(in: uiView.bounds, afterScreenUpdates: false)
            } : nil
        DispatchQueue.main.async {
            if sessionRunning { onPreviewReady?() } else { onPausedFrame?(image) }
        }
        #else
        let radius: CGFloat = isLandscape ? 33 : 37
        if let layer = context.coordinator.previewLayer, layer.cornerRadius != radius { layer.cornerRadius = radius }
        if let connection = context.coordinator.previewLayer?.connection,
           connection.isVideoOrientationSupported {
            let orientation: AVCaptureVideoOrientation = isLandscape ? .landscapeRight : .portrait
            if connection.videoOrientation != orientation { connection.videoOrientation = orientation }
        }
        context.coordinator.setRunning(sessionRunning, onPausedFrame: onPausedFrame,
                                       onReady: onPreviewReady)
        #endif
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(channel: captureChannel)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.shutdown()
    }

    class Coordinator: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
        var session: AVCaptureSession?
        var previewLayer: AVCaptureVideoPreviewLayer?
        var output: AVCapturePhotoOutput?
        var isLandscape: Bool = false
        var frames: AVCaptureVideoDataOutput?
        var simulatorRunning: Bool?
        private let sessionQueue = DispatchQueue(label: "Gorilla.camera.preview", qos: .userInitiated)
        private lazy var imageContext = CIContext(options: [.cacheIntermediates: false])
        private var requestedRunning: Bool?
        private var desiredRunning: Bool?
        private var generation = 0
        private var pendingFreeze: ((UIImage?) -> Void)?
        private var pendingReady: (() -> Void)?
        private let photoDelegate: CameraPhotoDelegate

        func setRunning(_ running: Bool, onPausedFrame: ((UIImage?) -> Void)?, onReady: (() -> Void)?) {
            guard requestedRunning != running else { return }
            requestedRunning = running
            let landscape = isLandscape
            sessionQueue.async { [self] in
                guard let session, desiredRunning != running else { return }
                desiredRunning = running
                generation += 1
                let token = generation
                pendingFreeze = nil
                pendingReady = nil
                frames?.setSampleBufferDelegate(nil, queue: nil)
                frames?.connection(with: .video)?.isEnabled = false
                if running {
                    if let frames, let onReady {
                        pendingReady = onReady
                        prepareFrameRequest(frames, landscape: landscape)
                    }
                    if !session.isRunning { session.startRunning() }
                    if pendingReady == nil { DispatchQueue.main.async { onReady?() } }
                } else if let frames, let onPausedFrame, session.isRunning {
                    pendingFreeze = onPausedFrame
                    prepareFrameRequest(frames, landscape: landscape)
                } else {
                    if session.isRunning { session.stopRunning() }
                    DispatchQueue.main.async { onPausedFrame?(nil) }
                }
                // Interrupted or unavailable cameras must not leave a pending frame request running.
                sessionQueue.asyncAfter(deadline: .now() + 1) { [self] in
                    guard generation == token else { return }
                    finishFrameRequest(image: nil, token: token)
                }
            }
        }

        private func prepareFrameRequest(_ frames: AVCaptureVideoDataOutput, landscape: Bool) {
            if let connection = frames.connection(with: .video) {
                if connection.isVideoOrientationSupported {
                    connection.videoOrientation = landscape ? .landscapeRight : .portrait
                }
                connection.isEnabled = true
            }
            frames.setSampleBufferDelegate(self, queue: sessionQueue)
        }

        func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                           from connection: AVCaptureConnection) {
            guard pendingFreeze != nil || pendingReady != nil else { return }
            var image: UIImage?
            if pendingFreeze != nil, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                let source = CIImage(cvPixelBuffer: buffer)
                let scale = min(1, 640 / max(source.extent.width, source.extent.height))
                let thumbnail = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                if let cgImage = imageContext.createCGImage(thumbnail, from: thumbnail.extent) {
                    image = UIImage(cgImage: cgImage)
                }
            }
            finishFrameRequest(image: image, token: generation)
        }

        private func finishFrameRequest(image: UIImage?, token: Int) {
            guard pendingFreeze != nil || pendingReady != nil else { return }
            frames?.setSampleBufferDelegate(nil, queue: nil)
            frames?.connection(with: .video)?.isEnabled = false
            let freeze = pendingFreeze
            let ready = pendingReady
            pendingFreeze = nil
            pendingReady = nil
            DispatchQueue.main.async { [self] in
                freeze?(image)
                ready?()
                if freeze != nil {
                    // Give SwiftUI a frame to present the frozen image before stopping the sensor.
                    sessionQueue.asyncAfter(deadline: .now() + 0.05) { [self] in
                        guard generation == token, desiredRunning == false else { return }
                        session?.stopRunning()
                    }
                }
            }
        }

        func shutdown() {
            NotificationCenter.default.removeObserver(self)
            sessionQueue.async { [self] in
                generation += 1
                desiredRunning = false
                pendingFreeze = nil
                pendingReady = nil
                frames?.setSampleBufferDelegate(nil, queue: nil)
                frames?.connection(with: .video)?.isEnabled = false
                if session?.isRunning == true { session?.stopRunning() }
            }
        }

        deinit { NotificationCenter.default.removeObserver(self) }

        init(channel: CaptureChannel) {
            photoDelegate = CameraPhotoDelegate(result: channel.result)
            super.init()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleCapture),
                name: channel.request,
                object: nil
            )
        }

        @objc private func handleCapture() {
            capturePhoto()
        }

        func capturePhoto() {
            let landscape = isLandscape
            sessionQueue.async { [self] in
                guard desiredRunning == true, session?.isRunning == true, let output else { return }
                if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
                    connection.videoOrientation = landscape ? .landscapeRight : .portrait
                }
                let settings = AVCapturePhotoSettings()
                output.capturePhoto(with: settings, delegate: photoDelegate)
            }
        }
    }
}

private final class CameraPreviewSurface: UIView {
    var previewLayer: AVCaptureVideoPreviewLayer?
    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }
}

class CameraPhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let result: Notification.Name

    init(result: Notification.Name) {
        self.result = result
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        DispatchQueue.main.async { [result] in
            NotificationCenter.default.post(
                name: result,
                object: image
            )
        }
    }
}

extension Notification.Name {
    static let parkingPhotoCaptured = Notification.Name("parkingPhotoCaptured")
}
// MARK: - Camera Photo Item
struct CameraPhotoItem: View {
    let photo: ParkingPhoto
    let index: Int
    let totalCount: Int
    let isExpanded: Bool
    let isSelected: Bool
    var tiltX: Double = 0
    var tiltY: Double = 0
    var isLandscape: Bool = false
    var swipeOffset: CGFloat = 0  // Horizontal offset during swipe gesture
    var isSwiping: Bool = false  // Whether currently being swiped (old, kept for compat)
    var isAnimatingOut: Bool = false  // Whether animating to bottom after release
    var swipePhotoScale: CGFloat = 1  // Explicit scale for swiping photo
    var isSwipingPhoto: Bool = false  // Whether photo is actively being swiped out
    var entranceScale: CGFloat = 1   // 入場動畫縮放（新照片用）

    private let baseW: CGFloat = ParkingPhotoLayout.previewSize.width
    private let baseH: CGFloat = ParkingPhotoLayout.previewSize.height
    private let expandedW: CGFloat = ParkingPhotoLayout.previewSize.width * 3.8
    private let expandedH: CGFloat = ParkingPhotoLayout.previewSize.height * 3.8
    private var thumbOffsetX: CGFloat {
        -(cameraWidth / 2 - 20 - 46 / 2)
    }
    private var thumbOffsetY: CGFloat {
        -(cameraHeight / 2 - 18 - 32 / 2)
    }
    private var cameraWidth: CGFloat { isLandscape ? 304 : 338 }
    private var cameraHeight: CGFloat { isLandscape ? 211 : 235 }

    // TILT helpers — center-lift effect
    private var tiltScale: CGFloat {
        1.0 + abs(tiltX) * 0.003
    }
    private var tiltShadow: CGFloat {
        abs(tiltX) * 0.5
    }
    private var tiltLiftY: CGFloat {
        -abs(tiltX) * 0.3
    }

    var body: some View {
        if let img = photo.image {
            let photoW = isExpanded ? expandedW : baseW
            let photoH = isExpanded ? expandedH : baseH
            let selectedScale = ParkingPhotoLayout.selectedSize(cameraHeight: cameraHeight).height / expandedH
            // Swipe scale: if this photo is being swiped, use explicit swipePhotoScale
            let isThisSwiping = isSelected && isSwipingPhoto
            let photoScale: CGFloat = {
                if isThisSwiping { return swipePhotoScale }
                let base = isSelected ? selectedScale : (isExpanded ? 0.85 : 1.0)
                return base * entranceScale
            }()

            let finalOffsetX: CGFloat = {
                if isSelected {
                    return swipeOffset
                }
                if isExpanded {
                    let raw = CGFloat(photo.offsetX) * 22
                    let maxX: CGFloat = (cameraWidth - expandedW) / 2 - 12
                    return max(-maxX, min(maxX, raw))
                }
                return thumbOffsetX + CGFloat(photo.offsetX)
            }()
            let finalOffsetY: CGFloat = {
                if isSelected { return 0 }
                if isExpanded {
                    let raw = CGFloat(photo.offsetY) * 12
                    let maxY: CGFloat = (235 - expandedH) / 2 - 5
                    return max(-maxY, min(maxY, raw))
                }
                return thumbOffsetY + CGFloat(photo.offsetY)
            }()
            let finalRotation: CGFloat = {
                if isSelected { return 0 }
                if isExpanded {
                    let normX = max(-1, min(1, CGFloat(photo.offsetX) / 6))
                    return normX * 12
                }
                return CGFloat(photo.rotation)
            }()

            let borderW: CGFloat = isSelected ? 2.0 / selectedScale : (isExpanded ? 1.5 : 1.0)
            let borderOpacity: Double = 0.6
            let cr: CGFloat = isSelected ? 12 : (isExpanded ? 5 * 3.8 : 5)
            // Z-index logic: use index-based ordering (index = stack order)
            let zIdx: Double = {
                if isAnimatingOut {
                    return 0  // Photo is animating to bottom — always lowest
                }
                if isSelected {
                    return 100  // Selected photo on top
                }
                return Double(index)  // Normal stack order
            }()

            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: photoW, height: photoH)
                .clipShape(RoundedRectangle(cornerRadius: cr))
                .contentShape(RoundedRectangle(cornerRadius: cr))
                .overlay(
                    RoundedRectangle(cornerRadius: cr)
                        .stroke(Color.white.opacity(borderOpacity), lineWidth: borderW)
                )
                // Center-lift TILT: shadow grows, scale rises, slight upward offset
                .shadow(color: .black.opacity(0.4), radius: tiltShadow, y: tiltShadow * 0.5)
                .scaleEffect(tiltScale)
                .offset(y: tiltLiftY)
                .rotation3DEffect(.degrees(tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.35)
                .rotation3DEffect(.degrees(tiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                // Existing transforms
                .rotationEffect(.degrees(finalRotation))
                .offset(x: finalOffsetX, y: finalOffsetY)
                .scaleEffect(photoScale)
                .zIndex(zIdx)
                .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(Double(totalCount - 1 - index) * 0.06), value: isExpanded)
                .animation(.spring(response: 0.4, dampingFraction: 0.82).delay(Double(totalCount - 1 - index) * 0.06), value: isSelected)
        }
    }
}

// MARK: - Custom TextView
struct EnterDismissTextView: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.font = UIFont.systemFont(ofSize: 16)
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        
        let isDark = context.environment.colorScheme == .dark
        if text.isEmpty {
            textView.text = placeholder
            textView.textColor = isDark ? .white.withAlphaComponent(0.3) : .black.withAlphaComponent(0.3)
        } else {
            textView.textColor = isDark ? .white : .black
        }
        
        return textView
    }
    
    func updateUIView(_ uiView: UITextView, context: Context) {
        let isDark = context.environment.colorScheme == .dark
        if !context.coordinator.isEditing {
            if text.isEmpty {
                uiView.text = placeholder
                uiView.textColor = isDark ? .white.withAlphaComponent(0.3) : .black.withAlphaComponent(0.3)
            } else {
                uiView.text = text
                uiView.textColor = isDark ? .white : .black
            }
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UITextViewDelegate {
        var parent: EnterDismissTextView
        var isEditing = false
        
        init(_ parent: EnterDismissTextView) {
            self.parent = parent
        }
        
        func textViewDidBeginEditing(_ textView: UITextView) {
            isEditing = true
            let isDark = textView.traitCollection.userInterfaceStyle == .dark
            if textView.text == parent.placeholder {
                textView.text = ""
                textView.textColor = isDark ? .white : .black
            }
        }
        
        func textViewDidEndEditing(_ textView: UITextView) {
            isEditing = false
            let isDark = textView.traitCollection.userInterfaceStyle == .dark
            if textView.text.isEmpty {
                textView.text = parent.placeholder
                textView.textColor = isDark ? .white.withAlphaComponent(0.3) : .black.withAlphaComponent(0.3)
            }
        }
        
        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }
        
        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n" {
                textView.resignFirstResponder()
                return false
            }
            return true
        }
    }
}

struct AnimatedCheckmarkView: View {
    @State private var animationProgress: CGFloat = 0
    
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 8, y: 22))
            path.addLine(to: CGPoint(x: 18, y: 32))
            path.addLine(to: CGPoint(x: 36, y: 12))
        }
        .trim(from: 0, to: animationProgress)
        .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        .frame(width: 44, height: 44)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5)) {
                animationProgress = 1.0
            }
        }
    }
}

// MARK: - Spot Editor Sheet
struct SpotEditorSheet: View {
    @Binding var spotNumber: String
    @Binding var areaCode: String
    @Binding var floorText: String
    /// 停車點座標 —— 樓層慣例（香港／內地）跟點所在地判定，換算先啱
    var coordinate: CLLocationCoordinate2D? = nil
    var onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    /// 樓層只係一個值：文字輸入係牌面寫法，+/- 係同一個值嘅指數增減。
    /// 兩者互相同步 —— 以前「樓層文字」「樓層指數」分開兩行，係兩個獨立值，好易唔一致。
    private var floorIndexBinding: Binding<Int> {
        Binding(
            get: { ParkingFloorStore.parseFloorIndex(floorText, coordinate: coordinate) ?? 0 },
            set: { floorText = ParkingFloorStore.formatFloor($0, coordinate: coordinate) }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section(header: Label("車位資訊", systemImage: "car.fill")) {
                    HStack {
                        Text("車位")
                            .frame(width: 50, alignment: .leading)
                        TextField("例如 A12", text: $spotNumber)
                            .textInputAutocapitalization(.characters)
                    }
                    HStack {
                        Text("區域")
                            .frame(width: 50, alignment: .leading)
                        TextField("例如 B區", text: $areaCode)
                            .textInputAutocapitalization(.characters)
                    }
                }

                Section(header: HStack {
                    Label("樓層", systemImage: "building.2")
                    Spacer()
                    FloorConventionBadge(coordinate: coordinate, compact: true)
                }) {
                    HStack {
                        TextField("例如 B2", text: $floorText)
                            .textInputAutocapitalization(.characters)
                        Spacer()
                        Stepper("", value: floorIndexBinding, in: -10...50)
                            .labelsHidden()
                    }
                }
            }
            .navigationTitle("修改車位資訊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("確認") {
                        onSave()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Blur Transition
private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

extension AnyTransition {
    static func blurReplace(active: AnyTransition = .opacity, combinedWith extra: AnyTransition = .identity) -> AnyTransition {
        .modifier(active: BlurModifier(radius: 12), identity: BlurModifier(radius: 0))
            .combined(with: active)
            .combined(with: extra)
    }

    static var blurFade: AnyTransition {
        .opacity.combined(with: .modifier(
            active: BlurModifier(radius: 8),
            identity: BlurModifier(radius: 0)
        ))
    }
}

// MARK: - Vehicle Data Model
struct VehicleBrand: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let models: [String]
    let color: Color
    let iconName: String
}

struct VehiclePickerView: View {
    @Binding var selectedBrand: String
    @Binding var selectedModel: String
    @Binding var selectedColor: Color
    @Environment(\.dismiss) private var dismiss
    @State private var selectedBrandIndex: Int = 0
    @State private var selectedModelIndex: Int = 0

    let brands: [VehicleBrand] = [
        // 德系
        VehicleBrand(name: "BMW", models: ["X1", "X3", "X5", "X7", "3 Series", "5 Series", "7 Series", "M3", "M4", "M5"], color: Color(red: 0.0, green: 0.4, blue: 0.8), iconName: "suv.side.fill"),
        VehicleBrand(name: "Mercedes-Benz", models: ["A-Class", "C-Class", "E-Class", "S-Class", "GLC", "GLE", "GLS", "AMG GT", "EQS"], color: Color(red: 0.0, green: 0.2, blue: 0.4), iconName: "suv.side.fill"),
        VehicleBrand(name: "Audi", models: ["A3", "A4", "A6", "A8", "Q3", "Q5", "Q7", "Q8", "e-tron", "RS6"], color: Color(red: 0.1, green: 0.1, blue: 0.1), iconName: "suv.side.fill"),

        // 中國新勢力
        VehicleBrand(name: "小米", models: ["SU7", "SU7 Pro", "SU7 Max", "YU7"], color: Color(red: 1.0, green: 0.4, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "蔚來", models: ["ET5", "ET7", "ES6", "ES7", "ES8", "EC6", "EC7", "EP9"], color: Color(red: 0.0, green: 0.6, blue: 0.9), iconName: "suv.side.fill"),
        VehicleBrand(name: "小鵬", models: ["P7", "P7+", "G6", "G9", "X9", "MONA M03"], color: Color(red: 0.0, green: 0.8, blue: 0.4), iconName: "suv.side.fill"),
        VehicleBrand(name: "理想", models: ["L6", "L7", "L8", "L9", "MEGA"], color: Color(red: 0.2, green: 0.6, blue: 1.0), iconName: "suv.side.fill"),

        // 日系
        VehicleBrand(name: "豐田", models: ["埃爾法", "威爾法", "Camry", "Corolla", "RAV4", "Land Cruiser", "Prius", "Supra", "86"], color: Color(red: 0.8, green: 0.0, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "本田", models: ["Accord", "Civic", "CR-V", "HR-V", "Pilot", "NSX", "Type R"], color: Color(red: 0.7, green: 0.0, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "日產", models: ["GT-R", "370Z", "Altima", "Maxima", "Pathfinder", "Patrol", "Ariya"], color: Color(red: 0.9, green: 0.0, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "馬自達", models: ["MX-5", "Mazda3", "Mazda6", "CX-5", "CX-30", "CX-50", "CX-90"], color: Color(red: 0.8, green: 0.2, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "斯巴魯", models: ["WRX", "BRZ", "Outback", "Forester", "Crosstrek", "Ascent"], color: Color(red: 0.0, green: 0.3, blue: 0.7), iconName: "suv.side.fill"),

        // 英系
        VehicleBrand(name: "Mini", models: ["Cooper", "Cooper S", "Clubman", "Countryman", "John Cooper Works", "Electric"], color: Color(red: 0.0, green: 0.5, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "Land Rover", models: ["Defender", "Discovery", "Range Rover", "Range Rover Sport", "Range Rover Evoque", "Velar"], color: Color(red: 0.0, green: 0.4, blue: 0.3), iconName: "suv.side.fill"),
        VehicleBrand(name: "Jaguar", models: ["F-Type", "XF", "XJ", "F-Pace", "E-Pace", "I-Pace"], color: Color(red: 0.6, green: 0.0, blue: 0.0), iconName: "suv.side.fill"),

        // 美系
        VehicleBrand(name: "Ford", models: ["野馬 Mustang", "F-150", "Bronco", "Explorer", "Mach-E", "GT"], color: Color(red: 0.0, green: 0.3, blue: 0.8), iconName: "suv.side.fill"),
        VehicleBrand(name: "Chevrolet", models: ["Corvette", "Camaro", "Silverado", "Tahoe", "Suburban", "Bolt"], color: Color(red: 0.8, green: 0.7, blue: 0.0), iconName: "suv.side.fill"),
        VehicleBrand(name: "Tesla", models: ["Model 3", "Model Y", "Model S", "Model X", "Cybertruck", "Roadster"], color: Color(red: 0.8, green: 0.0, blue: 0.0), iconName: "suv.side.fill"),

        // 中國傳統
        VehicleBrand(name: "廣汽埃安", models: ["Aion S", "Aion S Plus", "Aion V", "Aion Y", "Aion LX", "Hyper SSR"], color: Color(red: 0.0, green: 0.6, blue: 0.8), iconName: "suv.side.fill"),
        VehicleBrand(name: "比亞迪", models: ["漢", "唐", "宋", "秦", "海豚", "海鷗", "仰望 U8"], color: Color(red: 0.0, green: 0.4, blue: 0.6), iconName: "suv.side.fill"),

        // 韓系
        VehicleBrand(name: "現代", models: ["IONIQ 5", "IONIQ 6", "Tucson", "Santa Fe", "Palisade", "N"], color: Color(red: 0.0, green: 0.3, blue: 0.6), iconName: "suv.side.fill"),
        VehicleBrand(name: "起亞", models: ["EV6", "EV9", "Sportage", "Sorento", "Telluride", "Stinger"], color: Color(red: 0.8, green: 0.0, blue: 0.2), iconName: "suv.side.fill"),
    ]

    var body: some View {
        NavigationStack {
            List {
                // Brand selection
                Section(header: Text("選擇品牌")) {
                    ForEach(Array(brands.enumerated()), id: \.element.id) { index, brand in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedBrandIndex = index
                                selectedModelIndex = 0
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(brand.color)
                                    .frame(width: 32, height: 32)
                                    .overlay(
                                        Image(systemName: brand.iconName)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(.white)
                                    )
                                Text(brand.name)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedBrandIndex == index {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(brand.color)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Model selection
                Section(header: Text("選擇型號")) {
                    ForEach(Array(brands[selectedBrandIndex].models.enumerated()), id: \.element) { index, model in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedModelIndex = index
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Text(model)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedModelIndex == index {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(brands[selectedBrandIndex].color)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("選擇車輛")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("確認") {
                        selectedBrand = brands[selectedBrandIndex].name
                        selectedModel = brands[selectedBrandIndex].models[selectedModelIndex]
                        selectedColor = brands[selectedBrandIndex].color
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                // Set initial selection based on current values
                if let brandIndex = brands.firstIndex(where: { $0.name == selectedBrand }) {
                    selectedBrandIndex = brandIndex
                    if let modelIndex = brands[brandIndex].models.firstIndex(of: selectedModel) {
                        selectedModelIndex = modelIndex
                    }
                }
            }
        }
    }
}
