import SwiftUI
import CoreText
import UIKit

enum LaunchAnimationStyle: String, CaseIterable {
    case particles, expansion, classic

    static let defaultStyle: Self = .particles

    static func isEnabled() -> Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: "launchAnimationEnabled") == nil || defaults.bool(forKey: "launchAnimationEnabled")
    }

    static func selected() -> Self {
        UserDefaults.standard.string(forKey: "launchAnimationVariant").flatMap(Self.init(rawValue:)) ?? defaultStyle
    }

    var title: LocalizedStringKey {
        switch self {
        case .expansion: "展開動畫"
        case .classic: "漸開"
        case .particles: "粒子光"
        }
    }
}

struct LaunchAnimationSettingsSection: View {
    @AppStorage("launchAnimationEnabled") private var enabled = true
    @AppStorage("launchAnimationVariant") private var style = LaunchAnimationStyle.defaultStyle

    var body: some View {
        Toggle(isOn: $enabled) {
            Label("啟動動畫", systemImage: "play.rectangle.on.rectangle")
        }
        .accessibilityIdentifier("launchAnimationEnabled")

        Picker("動畫樣式", selection: $style) {
            ForEach(LaunchAnimationStyle.allCases, id: \.self) { choice in
                Text(choice.title).tag(choice)
            }
        }
        .accessibilityIdentifier("launchAnimationVariant")
    }
}

// MARK: - Morphing Transition Modifier

struct MorphingTransitionModifier: ViewModifier, Animatable {
    var blurRadius: CGFloat
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    /// Bell curve: 0→1 at midpoint, 1→0 at endpoints
    private var blurProgress: CGFloat {
        return progress > 0.5 ? abs(1.0 - progress) : progress
    }

    func body(content: Content) -> some View {
        content
            .blur(radius: blurRadius * blurProgress)
            .compositingGroup()
            .visualEffect { content, proxy in
                content.layerEffect(
                    ShaderLibrary.alphaThreshold(),
                    maxSampleOffset: proxy.size
                )
            }
    }
}

extension View {
    func morphingTransition(blurRadius: CGFloat, progress: CGFloat) -> some View {
        modifier(MorphingTransitionModifier(blurRadius: blurRadius, progress: progress))
    }
}

// MARK: - Icon animations

private struct LaunchMorphIcon: View {
    let symbol: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if symbol == "gorilla" {
            Text("🦍").font(.system(size: 100))
        } else {
            Image(systemName: symbol)
                .font(.system(size: 100, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
        }
    }
}

struct ClassicLaunchIcons: View {
    enum Stage: Equatable {
        case waiting, car, arrow, gorilla, fading

        var symbol: String {
            switch self {
            case .waiting, .car: "car.fill"
            case .arrow: "location.north.fill"
            case .gorilla, .fading: "gorilla"
            }
        }
    }

    let stage: Stage
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            if reduceMotion {
                LaunchMorphIcon(symbol: "gorilla")
            } else {
                ZStack {
                    LaunchMorphIcon(symbol: stage.symbol).id(stage.symbol)
                }
                .opacity(stage == .waiting ? 0 : 1)
                .blur(radius: stage == .waiting ? 20 : 0)
                .morphingTransition(blurRadius: 20, progress: stage == .arrow ? 1 : 0)
            }
        }
        .opacity(stage == .fading ? 0 : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container)
        .accessibilityHidden(true)
    }
}

struct LaunchIconDemoView: View {
    var onFinish: () -> Void

    @State private var toggle = false
    @State private var current: String = "car.fill"
    @State private var next: String = "car.fill"
    @State private var fadeOut = false
    @State private var carAppear = false

    // 加速系統
    @State private var speedMultiplier: Double = 1.0
    @State private var activeTimer: Timer?
    @State private var elapsed: Double = 0
    @State private var lastTapTime: Date = .distantPast
    @State private var morphAnimation: Animation = .interpolatingSpring(stiffness: 50, damping: 15)

    // Demo 模式：退出計數
    @State private var demoExitTaps: [Date] = []

    private let blurRadius: CGFloat = 20

    // 應用相關圖標池
    private let demoIcons: [String] = [
        "car.fill",                // 泊車
        "location.north.fill",     // 導航
        "gorilla",                 // 🦍
        "map.fill",                // 地圖
        "mic.fill",                // 語音翻譯
        "photo.fill",              // 泊車記憶照片
        "clock.fill",              // 計時
        "steeringwheel",           // 駕駛
        "mappin.and.ellipse",      // 位置標記
        "text.book.closed.fill",   // 翻譯
        "arrow.triangle.turn.up.right.circle.fill", // 路線
        "waveform",                // 語音波形
        "brain.head.profile.fill", // AI 分析
        "sparkles"                 // AI 翻譯
    ]

    var body: some View {
        ZStack {
            // 圖標容器
            ZStack {
                if toggle {
                    LaunchMorphIcon(symbol: next)
                } else {
                    LaunchMorphIcon(symbol: current)
                }
            }
            .opacity(carAppear ? 1 : 0)
            .blur(radius: carAppear ? 0 : 20)
            .morphingTransition(blurRadius: blurRadius, progress: toggle ? 1 : 0)
            .opacity(fadeOut ? 0 : 1)
            .animation(morphAnimation, value: toggle)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Centre in the full window, including asymmetric camera/status and
        // toolbar safe areas on Duo, rather than in its remaining content area.
        .ignoresSafeArea(.container, edges: .all)
        .contentShape(Rectangle())
        .onTapGesture {
            handleTap()
        }
        .onAppear {
            startDemoSequence()
        }
        .onDisappear {
            activeTimer?.invalidate()
        }
    }

    /// 安全產生隨機圖標（確保不重複當前顯示的）
    private func randomIcon(differentFrom avoid: String) -> String {
        var pick: String
        repeat { pick = demoIcons.randomElement()! } while pick == avoid
        return pick
    }

    // MARK: - Tap Acceleration

    private func handleTap() {
        let now = Date()

        demoExitTaps.append(now)
        demoExitTaps.removeAll { now.timeIntervalSince($0) >= 1.5 }
        if demoExitTaps.count >= 5 {
            exitDemo()
            return
        }

        lastTapTime = now
        speedMultiplier = min(speedMultiplier * 2.0, 10.0)
        morphAnimation = .interpolatingSpring(stiffness: 200, damping: 25)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            if Date().timeIntervalSince(lastTapTime) >= 1.8 {
                speedMultiplier = 1.0
                morphAnimation = .interpolatingSpring(stiffness: 50, damping: 15)
            }
        }
    }

    // MARK: - Demo Mode Exit

    private func exitDemo() {
        activeTimer?.invalidate()
        withAnimation(.easeOut(duration: 0.5)) {
            fadeOut = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            onFinish()
        }
    }

    // MARK: - Timer-Based Animation

    @State private var demoNextMorphAt: Double = 0
    private func startDemoSequence() {
        // 初始化第一個隨機圖標
        let first = demoIcons.randomElement() ?? "car.fill"
        current = first
        next = first

        activeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { _ in
            elapsed += (1.0 / 60.0) * speedMultiplier
            checkDemoPhases()
        }
    }

    // MARK: - Demo Mode Phase Logic

    private func checkDemoPhases() {
        // 初始出現
        if elapsed >= 0.4 && !carAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                carAppear = true
            }
            demoNextMorphAt = 1.2
        }

        // 隨機切換圖標
        if carAppear && elapsed >= demoNextMorphAt {
            let displayedIcon = toggle ? next : current
            let newIcon = randomIcon(differentFrom: displayedIcon)

            if toggle {
                current = newIcon
            } else {
                next = newIcon
            }
            withAnimation(morphAnimation) {
                toggle.toggle()
            }
            // 隨機間隔 1.0~2.0 秒（基礎速度）
            let interval = 1.0 + Double.random(in: 0...1.0)
            demoNextMorphAt = elapsed + interval
        }
    }
}

// MARK: - Particle launch

enum ParticleLaunchTiming {
    // Slow the shared timeline so the light crest still meets the forming word.
    static let timeScale = 1.12
    // Start during the gathering so the bright crest meets the forming word.
    static let waveStart = 0.22
    static let waveDuration = 1.91
    static let wordFadeStart = 1.18
    static let wordEnd = 2.10
    static let duration = max(waveStart + waveDuration, wordEnd) * timeScale
    static let reducedDuration = 0.56
    static let word = "Gorilla"

    static func ramp(_ start: Double, _ end: Double, _ time: Double) -> Double {
        let t = min(1, max(0, (time - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func arrival(at time: Double, delay: Double) -> Double {
        let t = min(1, max(0, (time - delay - 0.03) / 0.84))
        // Slow drift, a pronounced pull into the letters, then a soft stop.
        return t < 0.5 ? 8 * pow(t, 4) : 1 - 8 * pow(1 - t, 4)
    }
}

@MainActor
final class ParticleLaunchPresentation {
    weak var anchor: UIView?
    private var overlay: UIView?

    func present(dark: Bool, reduceMotion: Bool) -> Bool {
        guard let window = anchor?.window else { return false }
        let snapshot = reduceMotion ? nil : capture(window)
        let overlayView = UIHostingConfiguration {
            ParticleLaunchOverlay(startedAt: .now, snapshot: snapshot,
                                  dark: dark, reduceMotion: reduceMotion)
        }
        .margins(.all, 0)
        .makeContentView()
        overlayView.frame = window.bounds
        overlayView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlayView.backgroundColor = .clear
        overlayView.isUserInteractionEnabled = false
        overlayView.accessibilityElementsHidden = true
        // Keep the light above any presented sheet in the app's own window.
        // The app's controls stay in the same touch and accessibility hierarchy.
        window.addSubview(overlayView)
        overlay = overlayView
        return true
    }

    func dismiss() {
        overlay?.removeFromSuperview()
        overlay = nil
    }

    private func capture(_ window: UIWindow) -> UIImage? {
        guard !window.bounds.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(window.traitCollection.displayScale, 2)
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        var drawn = false
        let image = renderer.image { _ in
            drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return drawn ? image : nil
    }
}

struct ParticleLaunchWindowAnchor: UIViewRepresentable {
    let presentation: ParticleLaunchPresentation

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        presentation.anchor = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct ParticleLaunchOverlay: View {
    private static let wordScale: CGFloat = 0.85

    let startedAt: Date?
    let snapshot: UIImage?
    let dark: Bool
    let reduceMotion: Bool

    private var ink: Color {
        dark ? Color(red: 0.74, green: 1, blue: 0.82) : Color(red: 0.05, green: 0.36, blue: 0.24)
    }

    var body: some View {
        TimelineView(.animation(paused: startedAt == nil)) { timeline in
            let elapsed = startedAt.map { timeline.date.timeIntervalSince($0) } ?? 0
            ZStack {
                Color.clear
                if reduceMotion {
                    Text(verbatim: ParticleLaunchTiming.word)
                        .font(.system(size: 68 * Self.wordScale, weight: .semibold))
                        .tracking(-2)
                        .foregroundStyle(ink)
                        .opacity(ParticleLaunchTiming.ramp(0, 0.14, elapsed)
                                 * (1 - ParticleLaunchTiming.ramp(0.33, ParticleLaunchTiming.reducedDuration, elapsed)))
                } else if startedAt != nil {
                    let effectTime = elapsed / ParticleLaunchTiming.timeScale
                    let progress = (effectTime - ParticleLaunchTiming.waveStart) / ParticleLaunchTiming.waveDuration
                    if progress > 0, progress < 1 {
                        wave(at: progress)
                    }
                    if effectTime < ParticleLaunchTiming.wordEnd {
                        Canvas { context, size in
                            let width = min(340, size.width * 0.67, size.height * 0.72) * Self.wordScale
                            var field = context
                            field.translateBy(x: size.width / 2, y: size.height / 2)
                            let scale = width / ParticleLaunchGlyphs.word.width
                            field.scaleBy(x: scale, y: scale)
                            drawWord(in: field, elapsed: effectTime)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .all)
        .accessibilityHidden(true)
    }

    private func wave(at progress: Double) -> some View {
        GeometryReader { geometry in
            // If the window changed size, only draw the light until the wave ends.
            let image = snapshot.flatMap {
                abs($0.size.width - geometry.size.width) < 2 &&
                abs($0.size.height - geometry.size.height) < 2 ? $0 : nil
            }
            Group {
                if let image { Image(uiImage: image).resizable() }
                else { Color.white }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .layerEffect(
                ShaderLibrary.particleLaunchRefraction(.boundingRect, .float(Float(progress)),
                                                       .float(dark ? 1 : 0), .float(image == nil ? 0 : 1)),
                maxSampleOffset: CGSize(width: 27, height: 27)
            )
        }
    }

    private func drawWord(in field: GraphicsContext, elapsed: Double) {
        let word = ParticleLaunchGlyphs.word
        let solid = ParticleLaunchTiming.ramp(0.79, 1.00, elapsed)
        let release = ParticleLaunchTiming.ramp(ParticleLaunchTiming.wordFadeStart, ParticleLaunchTiming.wordEnd, elapsed)
        if solid > 0, release < 1 {
            let opacity = solid * (1 - release)
            var glow = field
            glow.addFilter(.blur(radius: 8 + 5 * release))
            glow.fill(word.path, with: .color(ink.opacity(opacity * (dark ? 0.22 : 0.13))))
            var letters = field
            if release > 0 { letters.addFilter(.blur(radius: 3.5 * release)) }
            letters.fill(word.path, with: .color(ink.opacity(opacity)))
        }

        let gathering = 1 - ParticleLaunchTiming.ramp(0.84, 1.01, elapsed)
        let dispersing = ParticleLaunchTiming.ramp(ParticleLaunchTiming.wordFadeStart,
                                                  ParticleLaunchTiming.wordFadeStart + 0.24, elapsed) * (1 - release)
        let visibility = ParticleLaunchTiming.ramp(0.02, 0.22, elapsed)
        guard gathering > 0 || dispersing > 0 else { return }

        var dots = Path()
        var highlights = Path()
        for particle in word.particles {
            let arrival = ParticleLaunchTiming.arrival(at: elapsed, delay: particle.delay)
            let remaining = 1 - arrival
            let arc = sin(.pi * arrival) * remaining * 0.46
            let x = particle.target.x + particle.offset.width * (remaining + release * 0.13)
                - particle.offset.height * arc
            let y = particle.target.y + particle.offset.height * (remaining + release * 0.13)
                + (particle.offset.width * 0.44 + particle.curve) * arc
            let radius = particle.radius * (0.62 + 0.38 * arrival) * (1 - 0.45 * release)
            let rect = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
            if particle.highlight { highlights.addEllipse(in: rect) }
            else { dots.addEllipse(in: rect) }
        }
        let opacity = visibility * max(gathering, dispersing * 0.72)
        var particles = field
        if release > 0 { particles.addFilter(.blur(radius: 2 * release)) }
        particles.fill(dots, with: .color(ink.opacity(opacity * (dark ? 0.78 : 0.65))))
        let accent = dark ? Color(red: 0.87, green: 1, blue: 0.65) : Color(red: 0.15, green: 0.51, blue: 0.32)
        particles.fill(highlights, with: .color(accent.opacity(opacity * 0.93)))
    }
}

private struct ParticleLaunchGlyphs {
    struct Particle {
        let target: CGPoint
        let offset: CGSize
        let curve: CGFloat
        let radius: CGFloat
        let delay: Double
        let highlight: Bool
    }

    let path: Path
    let width: CGFloat
    let particles: [Particle]

    // Sample the actual outlines once. The same outlines are used for the solid
    // word, so the particles resolve onto the letterforms without a position jump.
    static let word: Self = {
        let systemFont = CTFontCreateUIFontForLanguage(.system, 132, nil) ?? CTFontCreateWithName("Helvetica Neue" as CFString, 132, nil)
        let outlineFont = CTFontCreateCopyWithSymbolicTraits(systemFont, 132, nil, .boldTrait, .boldTrait) ?? systemFont
        let fontKey = NSAttributedString.Key(rawValue: kCTFontAttributeName as String)
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: ParticleLaunchTiming.word, attributes: [fontKey: outlineFont, .kern: -3.0]
        ))
        let outlines = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRangeMake(0, count), &glyphs)
            CTRunGetPositions(run, CFRangeMake(0, count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let outline = CTFontCreatePathForGlyph(outlineFont, glyph, nil) {
                    outlines.addPath(outline, transform: CGAffineTransform(translationX: position.x, y: position.y))
                }
            }
        }
        let bounds = outlines.boundingBoxOfPath
        guard !bounds.isEmpty, !bounds.isNull else { return Self(path: Path(), width: 1, particles: []) }
        var center = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: -bounds.midX, ty: bounds.midY)
        let path = Path(outlines.copy(using: &center) ?? outlines)

        var seed: UInt32 = 0xF05A17
        func random() -> Double {
            seed = 1_664_525 &* seed &+ 1_013_904_223
            return Double(seed >> 8) / 16_777_216
        }

        var particles: [Particle] = []
        for y in stride(from: -bounds.height / 2, to: bounds.height / 2, by: 4.1) {
            for x in stride(from: -bounds.width / 2, to: bounds.width / 2, by: 4.1) {
                let point = CGPoint(x: x + 1.7 * (random() - 0.5), y: y + 1.7 * (random() - 0.5))
                guard path.contains(point) else { continue }
                let angle = random() * 2 * .pi
                let distance = 0.22 + 0.78 * sqrt(random())
                particles.append(Particle(
                    target: point,
                    offset: CGSize(width: cos(angle) * distance * bounds.width * 0.54,
                                   height: sin(angle) * distance * bounds.width * 0.36),
                    curve: (random() - 0.5) * 70,
                    radius: 0.82 + 0.69 * random(),
                    delay: 0.09 * random(),
                    highlight: random() < 0.19
                ))
            }
        }
        return Self(path: path, width: bounds.width, particles: particles)
    }()
}
