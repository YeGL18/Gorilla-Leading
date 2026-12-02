import SwiftUI
import MapKit
import CoreMotion

struct SpeedView: View {
    @EnvironmentObject private var locationManager: LocationManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var timePhaseManager = TimePhaseManager()
    @StateObject private var sfxPlayer = SFXPlayer()
    private let gForceMotion = GForceParallaxMotion.shared
    @AppStorage("sfxAccelerationEnabled") private var sfxAccelerationEnabled: Bool = false
    /// 時速數字底下嘅模糊光暈層
    @AppStorage("speedBlurEnabled") private var speedBlurEnabled: Bool = true
    /// 隱藏時速數字（數字原位隱形，其他照舊）
    @AppStorage("speedNumberHidden") private var speedNumberHidden: Bool = false
    @AppStorage(SpeedUnit.preferenceKey) private var speedUnitRaw = SpeedUnit.kilometresPerHour.rawValue
    private var speedUnit: SpeedUnit { .resolve(speedUnitRaw) }
    /// 卡爾曼濾波：開啟時時速數字逐格滾動插值
    @AppStorage("kalmanSmoothingEnabled") private var kalmanSmoothingEnabled: Bool = true

    /// 時速數字逐格滾動插值器（120Hz，獨立物件令只有數字 Text 重繪）
    @StateObject private var speedRoller = NumberRoller()
    @ObservedObject var acTelemetry: ACTelemetry
    let isSelected: Bool
    var travelState: GorillaActivityState = .stationary
    var parkingEntry: Date? = nil
    private var drivingState: Bool { travelState == .driving }
    @AppStorage("acAutoConnectEnabled") private var acEnabled = false
    @State private var showSpeedSource = false
    @State private var showGameDetails = false
    @AppStorage("speedStartsWithCardsHidden") private var speedStartsWithCardsHidden = false
    @AppStorage("hideSpeedCards") private var hideSpeedCards = false
    @State private var instrumentsHiddenOverride: Bool?
    @State private var mountedInstrumentChrome: Bool?
    private var instrumentsHidden: Bool { instrumentsHiddenOverride ?? speedStartsWithCardsHidden }
    private var instrumentChromeMounted: Bool { mountedInstrumentChrome ?? !instrumentsHidden }
    @State private var fModeDidCheck = false
    @AppStorage("acComputerHost") private var acComputerHost = ""
    private var displaySpeed: Double {
        acTelemetry.isReceiving ? (acTelemetry.sample?.speed ?? 0) : locationManager.speed
    }

    /// 「圓點顏色」設定 → 圓點動畫 hex。
    /// 0=金黃（維持現有 #ffd700 照舊）、1=動態橙（30→120 km/h 橙→橙紅）、2-4=指定綠系。
    private var dotMatrixColorHex: String {
        colorGroup.dotColorHex(speed: displaySpeed, preset: orbColorPreset)
    }
    @AppStorage("colorSchemeIndex") private var colorSchemeIndex: Int = 0
    @AppStorage("orbMasterEnabled") private var orbMasterEnabled: Bool = true
    @AppStorage("orbColorPreset") private var orbColorPreset: Int = 0
    @AppStorage("orbOverlapGlowEnabled") private var orbOverlapGlowEnabled: Bool = true
    @AppStorage("orbBackgroundSpeed") private var orbBackgroundSpeed: Bool = true
    @AppStorage("useTimeBasedOrb") private var useTimeBasedOrb: Bool = false
    @AppStorage("darkKnightMode") private var legacyDarkKnightMode = false
    @AppStorage("colorGroupMode") private var colorGroupRaw = -1
    private var colorGroup: GorillaColorGroup {
        .resolve(raw: colorGroupRaw, legacyDarkKnight: legacyDarkKnightMode, legacyTimeBased: useTimeBasedOrb)
    }
    private var fMode: Bool { colorGroup == .fMode }
    private var showsFModeDial: Bool { fMode && instrumentsHidden }
    @AppStorage("mapStyleIndex") private var mapStyleIndex: Int = 0
    @AppStorage("capsuleDarkGlassEnabled") private var darkGlassEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var accelArmedFromStop: Bool = true
    @State private var lastSpeedSample: Double = 0
    @State private var lastSpeedSampleAt: Date = Date()
    @State private var accelerationCooldownUntil: Date = .distantPast

    /// GPS 失聯時保留最後已知時速
    @State private var lastKnownSpeed: Double = 0
    /// GPS 失聯動畫狀態（用於透明度漸變）
    @State private var gpsLostAnim: Bool = false
    let showMap: Bool
    var showSatellite: Bool = false
    let animationClock: AnimationClock
    let isDuoDevice: Bool
    let isDuoInnerDisplay: Bool
    let isDuoPartiallyOpen: Bool

    @State private var isLandscapeLayout = false

    var body: some View {
        ZStack {
            if fMode {
                Color.black.ignoresSafeArea()
            } else if showMap && !acTelemetry.isReceiving {
                ZStack {
                    GeometryReader { geo in
                        let useUpperHalf = isDuoPartiallyOpen && geo.size.width <= geo.size.height
                        ReadOnlyMapView(camera: highAltitudeCamera, mapStyleIndex: mapStyleIndex, showSatellite: showSatellite)
                            .frame(
                                width: geo.size.width,
                                height: useUpperHalf ? geo.size.height * 1.5 : geo.size.height
                            )
                            .offset(y: useUpperHalf ? -geo.size.height / 2 : 0)
                    }
                    .ignoresSafeArea()

                    // Minecraft green tint overlay
                    if mapStyleIndex == 1 && !showSatellite {
                        Color(red: 0.29, green: 0.48, blue: 0.18)
                            .opacity(0.3)
                            .blendMode(.multiply)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }

                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let useUpperHalf = isDuoPartiallyOpen && w <= h
                        RadialGradient(
                            gradient: Gradient(stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .clear, location: 0.45),
                                .init(color: .black.opacity(0.45), location: 0.7),
                                .init(color: .black.opacity(0.75), location: 1)
                            ]),
                            center: useUpperHalf ? UnitPoint(x: 0.5, y: 0.25) : .center,
                            startRadius: min(w, h) * 0.25,
                            endRadius: max(w, h) * 0.65
                        )
                        .ignoresSafeArea()
                    }
                    .allowsHitTesting(false)
                }
            } else if colorGroup == .monochrome {
                MonochromeBackground()
            } else if colorGroup == .darkKnight {
                Color.black.ignoresSafeArea()
            } else if colorGroup == .m3Concept {
                AnimatedBackground(clock: animationClock,
                    orbEnabled: colorGroup.orbsEnabled(master: orbMasterEnabled, surface: orbBackgroundSpeed),
                    orbSizeMultiplier: isDuoDevice ? 2.0 : 1.0, overlapGlowEnabled: orbOverlapGlowEnabled,
                    customOrbColors: M3ConceptPalette.homeOrbs, backgroundColorHex: M3ConceptPalette.black)
                    .ignoresSafeArea()
            } else {
                AnimatedBackground(clock: animationClock, colorSchemeIndex: colorSchemeIndex, isVoiceRecording: false, orbEnabled: orbMasterEnabled && orbBackgroundSpeed, useTimeBasedOrb: orbMasterEnabled && orbBackgroundSpeed && colorGroup == .timeBased, phaseManager: timePhaseManager, orbSizeMultiplier: isDuoDevice ? 2.0 : 1.0, orbColorPreset: orbColorPreset, overlapGlowEnabled: orbOverlapGlowEnabled)
                    .ignoresSafeArea()
            }

            if instrumentChromeMounted && !fMode {
                dotMatrixLayer
                    .opacity(instrumentsHidden ? 0 : 1)
                    .transition(.opacity)
            }

            Color.clear.contentShape(Rectangle())
                .onTapGesture(perform: toggleInstruments)
                .accessibilityIdentifier("speedBlankSpace")

            if showsFModeDial {
                fModeDial
                    .allowsHitTesting(false)
                    .transition(.opacity)
            } else {
                FixedSpeedDashboard(motion: gForceMotion, telemetry: acTelemetry,
                    partiallyOpen: isDuoPartiallyOpen, foreground: instrumentForeground,
                    accent: Color(hex: dotMatrixColorHex),
                    textColorOverride: usesGrayMapText ? instrumentForeground : nil,
                    driving: drivingState, showsInstruments: !instrumentsHidden && !hideSpeedCards, onBlankTap: toggleInstruments) {
                        speedCardDisplay
                    }
                    .environment(\.colorScheme, usesGrayMapText ? .light : showMap || colorGroup == .m3Concept || colorGroup == .darkKnight || fMode ? .dark : colorScheme)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showGameDetails) {
            NavigationStack {
                ACTelemetryOverlay(telemetry: acTelemetry, detailsOnly: true)
                    .background(Color.black.ignoresSafeArea())
                    .navigationTitle("遊戲遙測")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("關閉", systemImage: "xmark") { showGameDetails = false }
                        }
                    }
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSpeedSource) {
            ACConnectionSheet(host: $acComputerHost, gameMode: acEnabled, connect: {
                acEnabled = true
                acTelemetry.connect(host: acComputerHost)
            }, useGPS: {
                acEnabled = false
                acTelemetry.disconnect()
            })
            .presentationDetents([.medium, .large])
        }
        .onChange(of: acTelemetry.isReceiving) { _, _ in
            lastKnownSpeed = acTelemetry.isReceiving ? (acTelemetry.sample?.speed ?? 0) : max(0, locationManager.smoothedSpeed)
            speedRoller.setDisplay(displaySpeed)
            syncGpsLostState()
            syncGForceMotion()
        }
        .onReceive(acTelemetry.$sample) { sample in
            if let sample { lastKnownSpeed = sample.speed }
        }
        .overlay {
            if !instrumentsHidden && acEnabled {
                GeometryReader { geo in
                    let landscape = geo.size.width > geo.size.height
                    let activeWidth = isDuoPartiallyOpen && landscape ? geo.size.width / 2 : geo.size.width
                    let activeHeight = isDuoPartiallyOpen && !landscape ? geo.size.height / 2 : geo.size.height
                    instrumentControls
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .frame(width: activeWidth, height: activeHeight, alignment: .bottomLeading)
                }
            }
        }
        .statusBarHidden(true)
        .toolbar(isSelected && !instrumentChromeMounted ? .hidden : .automatic, for: .tabBar)
        .task(id: instrumentsHidden) {
            guard instrumentChromeMounted == instrumentsHidden else { return }
            // Let the speed readout move before the tab bar relayout and WebKit setup/teardown.
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                mountedInstrumentChrome = !instrumentsHidden
            }
        }
        // 令 G 值圖表方向同螢幕對齊。
        .background {
            GeometryReader { geo in
                let isLandscape = geo.size.width > geo.size.height
                Color.clear
                    .onAppear {
                        syncScreenRotation(landscape: isLandscape)
                        isLandscapeLayout = isLandscape
                    }
                    .onChange(of: isLandscape) { _, newValue in
                        syncScreenRotation(landscape: newValue)
                        isLandscapeLayout = newValue
                    }
            }
        }
        .onAppear {
            syncGForceMotion()
            // 時速數字逐格滾動：卡爾曼開關開啟時以螢幕最高刷新率插值
            lastKnownSpeed = acTelemetry.isReceiving ? (acTelemetry.sample?.speed ?? 0) : max(0, locationManager.smoothedSpeed)
            speedRoller.setDisplay(lastKnownSpeed)
            speedRoller.targetProvider = { [lm = locationManager, telemetry = acTelemetry] in
                if telemetry.isReceiving { return telemetry.sample?.speed }
                // 失聯就回傳 nil 凍結顯示（隧道入面靠 lastLocation 年齡判定，
                // 唔係靠 gpsQuality——冇定位回調時 quality 唔會變）
                return lm.isGPSLost ? nil : lm.predictedSpeed()
            }
            if kalmanSmoothingEnabled {
                speedRoller.start()
            }
        }
        .onDisappear {
            instrumentsHiddenOverride = nil
            mountedInstrumentChrome = nil
            fModeDidCheck = false
            timePhaseManager.stop()
            gForceMotion.stop()
            speedRoller.stop()
        }
        .onChange(of: kalmanSmoothingEnabled) { _, enabled in
            if enabled && scenePhase == .active {
                speedRoller.start()
            } else {
                speedRoller.stop()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            syncScreenRotation(landscape: isLandscapeLayout)
        }
        .onChange(of: locationManager.smoothedSpeed) { _, newSpeed in
            // GPS 正常時持續更新最後已知時速（用 Double 驅動平滑漸變）；
            // 失聯時唔更新 = 凍結喺最後已知時速
            if !locationManager.isGPSLost && !acTelemetry.isReceiving {
                withAnimation(.easeInOut(duration: 0.25)) {
                    lastKnownSpeed = max(0, newSpeed)
                }
            }
        }
        // GPS 失聯巡邏：隧道入面一個定位回調都冇，gpsQuality 唔會變、
        // smoothedSpeed 亦唔會變，所以要定時用「冇新 fix」年齡判定失聯，
        // 先可以喺冇 callback 嘅情況下照樣凍結顯示＋變暗
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                syncGpsLostState()
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            }
        }
        // 有新 fix 都校正一次：就算巡邏 timer 失效，
        // 開緊車有數據就唔會俾半透明狀態困住
        .onReceive(locationManager.$lastLocation) { _ in
            syncGpsLostState()
        }
        // 回前景：換個新巡邏 timer（舊嗰個懸停後可能已靜止）＋即刻校正一次；
        // 仲有 CADisplayLink／CoreMotion 懸停之後有機會唔再 fire
        // （orb 動畫靜止、滾動數字停），全部重新起過
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                timePhaseManager.stop()
                gForceMotion.stop()
                speedRoller.stop()
                return
            }
            guard phase == .active else { return }
            syncGpsLostState()
            if kalmanSmoothingEnabled {
                speedRoller.restart()
            }
            syncGForceMotion()
        }
        .onReceive(locationManager.$speed) { newSpeed in
            guard sfxAccelerationEnabled, !acTelemetry.isReceiving else { return }
            let now = Date()
            let dt = now.timeIntervalSince(lastSpeedSampleAt)
            let prev = lastSpeedSample
            lastSpeedSampleAt = now
            lastSpeedSample = newSpeed
            
            if newSpeed <= 1 {
                accelArmedFromStop = true
                return
            }
            
            guard accelArmedFromStop else { return }
            guard now >= accelerationCooldownUntil else { return }
            guard dt > 0.05, dt < 2.0 else { return }
            
            let dv = newSpeed - prev
            guard dv > 3 else { return }
            
            let accel = dv / dt
            if newSpeed >= 6, accel >= 6 {
                accelArmedFromStop = false
                accelerationCooldownUntil = now.addingTimeInterval(1.6)
                sfxPlayer.playAccelerationBurst()
            }
        }
    }

    private var dotMatrixLayer: some View {
        GeometryReader { dotGeo in
            let useUpperHalf = isDuoPartiallyOpen && dotGeo.size.width <= dotGeo.size.height
            DotMatrixWebView(speed: Binding(
                get: { displaySpeed },
                set: { _ in }
            ), canvasScale: 1.0, dynamicColorHex: dotMatrixColorHex)
            .frame(width: dotGeo.size.width * 1.4, height: dotGeo.size.height * 1.4)
            .position(x: dotGeo.size.width / 2, y: dotGeo.size.height / 2)
            .offset(y: useUpperHalf ? -dotGeo.size.height / 4 : 0)
        }
        .ignoresSafeArea(edges: .all)
        .opacity(0.35)
        .allowsHitTesting(false)
    }

    // MARK: - Computer telemetry switch

    private var computerControl: some View {
        let tint: Color = fMode ? (acTelemetry.isReceiving ? FModePalette.ready : FModePalette.amber)
            : acTelemetry.isReceiving ? .purple : .yellow
        return Button(action: toggleComputerConnection) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
        }
            .gorillaControlStyle(fMode: fMode)
            .modifier(GorillaMapControlAppearance())
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4)
                    .onEnded { _ in showSpeedSource = true }
            )
            .accessibilityIdentifier("computerTelemetrySwitch")
            .accessibilityLabel(String(localized: "電腦遙測"))
            .accessibilityValue(acEnabled ? acTelemetry.status : String(localized: "未連線"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggleComputerConnection() }
            .accessibilityAction(named: Text("連線設定")) { showSpeedSource = true }
    }

    private func toggleComputerConnection() {
        // A long press opens settings; releasing it must not also toggle connection.
        guard !showSpeedSource else { return }
        if acComputerHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showSpeedSource = true
        } else {
            acEnabled = false
        }
    }

    private var instrumentControls: some View {
        HStack(spacing: 10) {
            computerControl
            Button { showGameDetails = true } label: {
                Image(systemName: "chart.bar.xaxis")
                    .frame(width: 44, height: 44)
            }
            .gorillaControlStyle(fMode: fMode)
            .accessibilityLabel("遊戲遙測")
            .accessibilityIdentifier("acTelemetryDetails")
        }
        .foregroundStyle(instrumentForeground)
    }

    private var usesGrayMapText: Bool {
        !fMode && colorScheme == .light && showMap && !showSatellite && !darkGlassEnabled && !acTelemetry.isReceiving
    }

    private var instrumentForeground: Color {
        if fMode { return FModePalette.ink }
        if usesGrayMapText { return Color(red: 0.33, green: 0.36, blue: 0.39) }
        if showMap && !acTelemetry.isReceiving { return .white }
        return colorGroup == .m3Concept ? Color(hex: M3ConceptPalette.paper)
            : colorScheme == .dark || colorGroup == .darkKnight ? .white : .black
    }

    private var fModeDial: some View {
        GeometryReader { geometry in
            let layout = SpeedCardLayout(width: geometry.size.width, height: geometry.size.height,
                                         partiallyOpen: isDuoPartiallyOpen)
            let aspect = 2.16
            let width = max(1, min(960, layout.width - 24, (layout.height - 20) * aspect))
            FModeSpeedometer(roller: speedRoller, rolling: kalmanSmoothingEnabled, fallback: lastKnownSpeed,
                             unit: speedUnit, hiddenSpeed: speedNumberHidden, gps: fModeGPS,
                             travelState: travelState, parkingEntry: parkingEntry, motion: gForceMotion,
                             simulator: acTelemetry.isReceiving ? acTelemetry.sample : nil,
                             richLayout: layout.width > layout.height && width >= 460,
                             didCheck: $fModeDidCheck)
                .frame(width: width, height: width / aspect)
                .position(x: layout.width / 2, y: layout.height / 2)
        }
    }

    private var fModeGPS: FModeGPSStatus {
        guard locationManager.lastLocation != nil else { return .waiting }
        if gpsLostAnim { return .lost }
        return locationManager.gpsQuality == .poor ? .weak : .ready
    }

    private var speedCardDisplay: some View {
        GeometryReader { geo in
            let digitsPadding: CGFloat = 12
            let font = Font.system(size: min(96, max(20, (geo.size.height - 30 - 2 * digitsPadding) / 1.25)),
                                   weight: .heavy, design: .rounded)
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                ZStack {
                    if speedBlurEnabled {
                        ForEach([20, 10, 4], id: \.self) { radius in
                            SpeedDigitsText(roller: speedRoller, rolling: kalmanSmoothingEnabled,
                                fallback: lastKnownSpeed, unit: speedUnit, font: font,
                                color: instrumentForeground.opacity(0.12), hidden: speedNumberHidden)
                                .blur(radius: CGFloat(radius)).accessibilityHidden(true)
                        }
                    }
                    SpeedDigitsText(roller: speedRoller, rolling: kalmanSmoothingEnabled,
                        fallback: lastKnownSpeed, unit: speedUnit, font: font,
                        color: instrumentForeground.opacity(gpsLostAnim ? 0.3 : 1), hidden: speedNumberHidden)
                        .accessibilityIdentifier("speedDigits")
                }
                .padding(.vertical, digitsPadding)
                Text(speedUnit.symbol).font(.system(size: geo.size.height < 100 ? 12 : 20)).opacity(speedNumberHidden ? 0 : 0.65)
                    .accessibilityIdentifier("speedUnit")
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
        }
    }

    private func toggleInstruments() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
            instrumentsHiddenOverride = !instrumentsHidden
        }
    }

    /// 校正 GPS 失聯顯示狀態（時速透明度＋凍結值）。
    /// 巡邏 timer、回前景、任何新定位都經呢度一次過同步，
    /// 唔會俾單一途徑失效就困住個顯示狀態。
    private func syncGpsLostState() {
        guard scenePhase == .active else { return }
        if acTelemetry.isReceiving {
            gpsLostAnim = false
            return
        }
        let lost = locationManager.isGPSLost
        if lost != gpsLostAnim {
            withAnimation(.easeInOut(duration: 0.5)) {
                gpsLostAnim = lost
            }
        }
        if !lost, lastKnownSpeed != max(0, locationManager.smoothedSpeed) {
            withAnimation(.easeInOut(duration: 0.25)) {
                lastKnownSpeed = max(0, locationManager.smoothedSpeed)
            }
        }
    }

    private func syncScreenRotation(landscape: Bool) {
        let orientation = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.interfaceOrientation
        let angle: Double
        switch orientation {
        case .landscapeLeft: angle = .pi / 2
        case .landscapeRight: angle = -.pi / 2
        case .portraitUpsideDown: angle = .pi
        default: angle = landscape ? .pi / 2 : 0
        }
        gForceMotion.setScreenRotation(angle)
    }

    private func syncGForceMotion() {
        guard scenePhase == .active else { return }
        if acTelemetry.isReceiving { gForceMotion.stop() }
        else { gForceMotion.start() }
    }

    private var highAltitudeCamera: MKMapCamera? {
        let camera = MKMapCamera()
        camera.centerCoordinate = locationManager.mapReferenceLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: 22.3193, longitude: 114.1694)
        camera.centerCoordinateDistance = 80000
        return camera
    }
}

// MARK: - G 值量度

final class GForceParallaxMotion: ObservableObject {
    static let shared = GForceParallaxMotion()
    @Published private(set) var reading: SpeedGForce?

    private let motion = CMMotionManager()
    private let updateRate: Double = 30
    private var screenRotation: Double = 0

    private var forceFilter = SpeedGForceFilter()
    private var lastPublishedTime: TimeInterval?
    private var consumers: Set<String> = []

    func start(consumer: String = "speed") {
        consumers.insert(consumer)
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        // Filter before publishing at the UI rate to avoid aliasing engine vibration.
        motion.deviceMotionUpdateInterval = 1.0 / 120
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] dm, _ in
            guard let self else { return }
            guard let dm else { self.resetReadings(); return }
            let ua = dm.userAcceleration
            let projected = SpeedGForce.project(acceleration: SIMD3(ua.x, ua.y, ua.z),
                gravity: SIMD3(dm.gravity.x, dm.gravity.y, dm.gravity.z), rotation: self.screenRotation,
                angularVelocity: SIMD3(dm.rotationRate.x, dm.rotationRate.y, dm.rotationRate.z))
            let filtered = self.forceFilter.update(projected, at: dm.timestamp)
            let elapsed = self.lastPublishedTime.map { dm.timestamp - $0 } ?? (1 / self.updateRate)
            guard elapsed >= 1 / self.updateRate - 0.001 else { return }
            self.lastPublishedTime = dm.timestamp
            self.reading = filtered
        }
    }

    func stop(consumer: String = "speed") {
        guard consumers.remove(consumer) != nil, consumers.isEmpty else { return }
        motion.stopDeviceMotionUpdates()
        resetReadings()
    }

    private func resetReadings() {
        forceFilter = SpeedGForceFilter()
        lastPublishedTime = nil
        reading = nil
    }

    func setScreenRotation(_ radians: Double) {
        if radians != screenRotation { resetReadings() }
        screenRotation = radians
    }
}

// MARK: - 時速數字（逐格滾動插值）

/// 時速數字 Text：卡爾曼開關開啟時由 NumberRoller 以螢幕最高刷新率
/// 逐格滾動插值（數字 1→2→3→… 逐格滾上去，同「卡爾曼濾波測試」頁一致），
/// 關閉時跟隨顯示值直接跳變（保留 0.25s 漸變）。
/// 獨立葉子 View：滾動時只有呢個 Text 重繪，唔會重算成個 SpeedView。
///
/// 數字顯示要穩定唔抖：font 用 monospacedDigit（每個數字位闊度一致，
/// 數字轉變唔會成串「微微位移」），而且唔加 .numericText() 轉場 ——
/// NumberRoller 本身已經逐格滾緊，再疊轉場會令每個整數變化都打斷重播，
/// 數字會喺原位不停抖（每次轉邊個位、向邊個方向都唔同：上下／左下右上）。
private struct SpeedDigitsText: View {
    @ObservedObject var roller: NumberRoller
    /// true = 逐格滾動插值；false = 直接跳變
    let rolling: Bool
    /// 滾動關閉時顯示嘅值
    let fallback: Double
    let unit: SpeedUnit
    var font: Font = .system(size: 96, weight: .heavy, design: .rounded)
    let color: Color
    /// 隱藏時速數字（原位隱形，佈局照舊）
    let hidden: Bool

    private var value: Int { Int(unit.value(fromKmh: rolling ? roller.display : fallback)) }

    var body: some View {
        Text("\(value)")
            .font(font.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.45)
            .foregroundColor(color)
            .opacity(hidden ? 0 : 1)
    }
}
