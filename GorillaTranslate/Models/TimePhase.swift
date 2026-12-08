import SwiftUI
import CoreLocation
import Combine
import QuartzCore

enum GorillaColorGroup: Int, CaseIterable {
    case normal = 0, darkKnight = 1, m3Concept = 2, timeBased = 3, fMode = 4, monochrome = 5

    static let preferenceKey = "colorGroupMode"
    static let defaultTheme = Self.monochrome
    private static let monochromeDefaultAppliedKey = "hasAppliedMonochromeThemeDefault"

    static func applyMonochromeDefaultIfNeeded(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: monochromeDefaultAppliedKey) else { return }
        defaults.set(defaultTheme.rawValue, forKey: preferenceKey)
        // Match the picker so the old theme flags cannot override a later choice.
        defaults.set(false, forKey: "darkKnightMode")
        defaults.set(false, forKey: "useTimeBasedOrb")
        defaults.set(true, forKey: monochromeDefaultAppliedKey)
    }

    static func resolve(raw: Int, legacyDarkKnight: Bool, legacyTimeBased: Bool = false) -> Self {
        let group = Self(rawValue: raw) ?? (legacyDarkKnight ? .darkKnight : .normal)
        return group == .normal && legacyTimeBased ? .timeBased : group
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        resolve(raw: defaults.object(forKey: preferenceKey) as? Int ?? -1,
                legacyDarkKnight: defaults.bool(forKey: "darkKnightMode"),
                legacyTimeBased: defaults.bool(forKey: "useTimeBasedOrb"))
    }

    var titleKey: String {
        switch self {
        case .normal: return "Normal Mode"
        case .darkKnight: return "黑武士模式"
        case .m3Concept: return "M3 Concept"
        case .timeBased: return "時程"
        case .fMode: return "F Mode"
        case .monochrome: return "Black & White"
        }
    }

    var showsOrbControls: Bool { self != .darkKnight && self != .fMode && self != .monochrome }
    var usesSpecialMap: Bool { self == .darkKnight }

    func orbsEnabled(master: Bool, surface: Bool) -> Bool {
        showsOrbControls && master && surface
    }

    func dotColorHex(speed: Double, preset: Int) -> String {
        let speed = speed.isFinite ? max(0, speed) : 0
        if self == .m3Concept { return "#" + M3ConceptPalette.orange }
        if self == .fMode { return "#" + FModePalette.orangeHex }
        if self == .darkKnight {
            let amount = min(1, max(0, (speed - 100) / 100))
            return String(format: "#%02X%02X%02X", 255,
                          Int(196 * (1 - amount) + 69 * amount), Int(109 * (1 - amount)))
        }
        switch preset {
        case 1:
            let amount = min(1, max(0, (speed - 30) / 90))
            let green = amount < 0.5 ? 140 - 66 * amount : 107 - 76 * (amount - 0.5)
            return String(format: "#%02X%02X%02X", 255, Int(green), 0)
        case 2: return "#9BF783"
        case 3: return "#99E695"
        case 4: return "#97D5AB"
        default: return "#ffd700"
        }
    }
}

enum FModePalette {
    static let blackHex = "000000"
    static let panelHex = "0B0F15"
    static let orangeHex = "F47B42"
    static let amberHex = "FFC879"
    static let needleHex = "FF394B"
    static let inkHex = "F1EEE8"
    static let readyHex = "72E5AE"
}

enum M3ConceptPalette {
    // Decode the PNG's Display P3 pixels before converting to sRGB.
    static let orange = "EF363B"
    static let yellow = "DDD11B"
    static let paper = "E6EFEA"
    static let gray = "5C575D"
    static let black = "0D0B0E"
    static let all = [orange, yellow, paper, gray, black]
    static let homeIndigo = "00172D"
    static let homeOrbMixing = true
    static let homeOrbs: [(hex: String, opacity: Double)] = [(orange, 0.75), (yellow, 0.7), (homeIndigo, 0.85)]
}

// MARK: - Time Phase Model

struct TimePhaseColors {
    let background1: Color  // 顶部
    let background2: Color  // 中间
    let background3: Color  // 底部
    let sunColor: Color     // 太阳/阳光颜色
    let sunIndex: Int       // 哪个是太阳颜色 (0=顶部, 1=中间, 2=底部)
}

enum TimePhase: Int, CaseIterable {
    case deepNight = 0      // 深夜
    case preDawn = 1        // 黎明前
    case sunrise = 2        // 日出时刻
    case morning = 3        // 日出后（蓝天）
    case afternoon = 4      // 接近下午
    case postSunset = 5     // 黄昏后
    case sunset = 6         // 日落时分
    
    var colors: TimePhaseColors {
        switch self {
        case .deepNight:
            return TimePhaseColors(
                background1: Color(hex: "1A1E2E"),
                background2: Color(hex: "1B2234"),
                background3: Color(hex: "252D40"),
                sunColor: Color(hex: "1A1E2E"),  // 无太阳
                sunIndex: -1
            )
        case .preDawn:
            return TimePhaseColors(
                background1: Color(hex: "474A4F"),
                background2: Color(hex: "5B595B"),
                background3: Color(hex: "927F6B"),
                sunColor: Color(hex: "927F6B"),  // 微弱光芒
                sunIndex: 2
            )
        case .sunrise:
            return TimePhaseColors(
                background1: Color(hex: "706D68"),
                background2: Color(hex: "827869"),
                background3: Color(hex: "DCAC70"),  // 阳光在底部
                sunColor: Color(hex: "DCAC70"),
                sunIndex: 2
            )
        case .morning:
            return TimePhaseColors(
                background1: Color(hex: "83A3C3"),
                background2: Color(hex: "D7C4AF"),
                background3: Color(hex: "EEDFAD"),  // 太阳
                sunColor: Color(hex: "EEDFAD"),
                sunIndex: 2
            )
        case .afternoon:
            return TimePhaseColors(
                background1: Color(hex: "87A3C7"),
                background2: Color(hex: "E6A77B"),  // 太阳
                background3: Color(hex: "E7D3CA"),
                sunColor: Color(hex: "E6A77B"),
                sunIndex: 1
            )
        case .postSunset:
            return TimePhaseColors(
                background1: Color(hex: "9D809A"),
                background2: Color(hex: "F79D6C"),  // 太阳
                background3: Color(hex: "F0D6CA"),
                sunColor: Color(hex: "F79D6C"),
                sunIndex: 1
            )
        case .sunset:
            return TimePhaseColors(
                background1: Color(hex: "453948"),
                background2: Color(hex: "5C4552"),
                background3: Color(hex: "926361"),
                sunColor: Color(hex: "926361"),  // 余晖
                sunIndex: 2
            )
        }
    }
    
    // 每个阶段的起始时间（小时）
    var startHour: Double {
        switch self {
        case .deepNight: return 0
        case .preDawn: return 4
        case .sunrise: return 5
        case .morning: return 7
        case .afternoon: return 16
        case .postSunset: return 17
        case .sunset: return 18
        }
    }
    
    // 太阳是否可见
    var sunVisible: Bool {
        switch self {
        case .deepNight: return false
        case .preDawn: return true
        case .sunrise: return true
        case .morning: return true
        case .afternoon: return true
        case .postSunset: return true
        case .sunset: return true
        }
    }
}

struct TimePhaseSchedule: Equatable {
    private static let paletteHolds = [0.85, 0.80, 0.60, 0.70, 0.65, 0.60, 0.0]

    struct Segment: Equatable {
        let phase: TimePhase
        let start: Double
        let end: Double
    }

    let startHours: [Double]
    let sunriseHour: Double
    let sunsetHour: Double

    init(civilDawn: Double, sunrise: Double, sunset: Double) {
        let valid = civilDawn.isFinite && sunrise.isFinite && sunset.isFinite &&
            civilDawn >= 0 && civilDawn < sunrise && sunrise >= 0.25 &&
            sunset <= 24 && sunset - sunrise >= 4
        let rise = valid ? sunrise : 6
        let set = valid ? sunset : 18
        let dawn = valid ? civilDawn : 5.5
        sunriseHour = rise
        sunsetHour = set
        let sunriseStart = rise - 0.15
        let morning = sunriseStart + min(2, (set - sunriseStart) * 0.25)
        let evening = set - 1.5
        let afternoon = max(morning + 0.25, min(16.5, evening - 1))
        // Only deep night crosses midnight. Dawn must precede the sunrise palette.
        startHours = [set, min(dawn, sunriseStart - 0.1), sunriseStart,
                      morning, afternoon, evening, set - 0.5]
    }

    var segments: [Segment] {
        let phases = TimePhase.allCases
        var result = [Segment(phase: .deepNight, start: 0, end: startHours[1])]
        for index in 1..<phases.count {
            result.append(Segment(phase: phases[index], start: startHours[index],
                                  end: index == phases.count - 1 ? sunsetHour : startHours[index + 1]))
        }
        result.append(Segment(phase: .deepNight, start: sunsetHour, end: 24))
        return result
    }

    func state(at hour: Double) -> (phase: TimePhase, next: TimePhase, progress: Double) {
        let normalized = Self.hourInDay(hour)
        let phases = TimePhase.allCases
        for index in phases.indices {
            let nextIndex = (index + 1) % phases.count
            let start = startHours[index]
            let end = startHours[nextIndex] + (index == 0 ? 24 : 0)
            let time = index == 0 && normalized < start ? normalized + 24 : normalized
            guard time >= start, time < end else { continue }
            let raw = (time - start) / (end - start)
            let hold = Self.paletteHolds[index]
            let progress = min(1, max(0, (raw - hold) / (1 - hold)))
            return (phases[index], phases[nextIndex], progress)
        }
        return (.deepNight, .preDawn, 0)
    }

    fileprivate func paletteChanges(from start: Double, to end: Double) -> [ClosedRange<Double>] {
        [-24.0, 0.0].flatMap { day in
            TimePhase.allCases.compactMap { phase in
                let index = phase.rawValue
                let next = (index + 1) % startHours.count
                let phaseStart = startHours[index] + day
                let phaseEnd = startHours[next] + (phase == .deepNight ? day + 24 : day)
                let blendStart = phaseStart + (phaseEnd - phaseStart) * Self.paletteHolds[index]
                let lower = max(start, blendStart)
                let upper = min(end, phaseEnd)
                return upper - lower > 0.000_000_01 ? lower...upper : nil
            }
        }.sorted { $0.lowerBound < $1.lowerBound }
    }

    static func hourInDay(_ hour: Double) -> Double {
        guard hour.isFinite else { return 0 }
        // Preserve exact boundaries already in today's range (no rounding via +24).
        let remainder = hour.truncatingRemainder(dividingBy: 24)
        return remainder < 0 ? remainder + 24 : remainder
    }

    fileprivate func interpolated(to other: Self, progress: Double) -> Self {
        let p = min(1, max(0, progress))
        if p == 0 { return self }
        if p == 1 { return other }
        return Self(startHours: zip(startHours, other.startHours).map { $0 + ($1 - $0) * p },
                    sunrise: sunriseHour + (other.sunriseHour - sunriseHour) * p,
                    sunset: sunsetHour + (other.sunsetHour - sunsetHour) * p)
    }

    private init(startHours: [Double], sunrise: Double, sunset: Double) {
        self.startHours = startHours
        sunriseHour = sunrise
        sunsetHour = sunset
    }
}

// MARK: - Blended Colors

struct BlendedPhaseColors: Equatable {
    var background1: Color
    var background2: Color
    var background3: Color
    var sunColor: Color
    var sunOpacity: Double
    var sunIndex: Int
    
    static func blend(from: TimePhaseColors, to: TimePhaseColors, progress: Double) -> BlendedPhaseColors {
        let p = min(max(progress, 0), 1)
        return BlendedPhaseColors(
            background1: Color.blend(from: from.background1, to: to.background1, amount: p),
            background2: Color.blend(from: from.background2, to: to.background2, amount: p),
            background3: Color.blend(from: from.background3, to: to.background3, amount: p),
            sunColor: Color.blend(from: from.sunColor, to: to.sunColor, amount: p),
            sunOpacity: (from.sunIndex >= 0 ? 1 - p : 0) + (to.sunIndex >= 0 ? p : 0),
            sunIndex: p < 0.5 ? from.sunIndex : to.sunIndex
        )
    }
}

// MARK: - Color Extension

extension Color {
    static func blend(from: Color, to: Color, amount: Double) -> Color {
        let fromUIColor = UIColor(from)
        let toUIColor = UIColor(to)
        
        var fromR: CGFloat = 0, fromG: CGFloat = 0, fromB: CGFloat = 0, fromA: CGFloat = 0
        var toR: CGFloat = 0, toG: CGFloat = 0, toB: CGFloat = 0, toA: CGFloat = 0
        
        fromUIColor.getRed(&fromR, green: &fromG, blue: &fromB, alpha: &fromA)
        toUIColor.getRed(&toR, green: &toG, blue: &toB, alpha: &toA)
        
        let r = fromR + (toR - fromR) * amount
        let g = fromG + (toG - fromG) * amount
        let b = fromB + (toB - fromB) * amount
        let a = fromA + (toA - fromA) * amount
        
        return Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }
}

// MARK: - Sun Position

struct SunPosition: Equatable {
    let x: CGFloat  // 0-1, 0=左, 1=右
    let y: CGFloat  // 0-1, 0=上, 1=下
    let visible: Bool
    let scale: CGFloat
    let blur: CGFloat
    
    static func calculate(hour: Double, sunrise: Double = 5, sunset: Double = 19) -> SunPosition {
        // Keep the same parabolic path, stretched between actual sunrise and sunset.

        guard sunset > sunrise, hour >= sunrise, hour <= sunset else {
            return SunPosition(x: hour < 12 ? 0.1 : 0.9, y: 1.2, visible: false, scale: 0.5, blur: 120)
        }

        // t: 0 = sunrise, 1 = sunset.
        let t = (hour - sunrise) / (sunset - sunrise)

        // x: 線性左→右
        let x: CGFloat = 0.1 + 0.8 * t

        // y: 拋物線，頂部在 t=0.5（正午 12:00），y=0.15
        // y = 2.8 * (t - 0.5)² + 0.15
        // t=0 → y=0.85, t=0.5 → y=0.15, t=1 → y=0.85
        let y: CGFloat = 2.8 * (t - 0.5) * (t - 0.5) + 0.15

        // scale: 正午最大，日出日落最小
        let noonFactor = 1.0 - 4.0 * (t - 0.5) * (t - 0.5)  // 0 at edges, 1 at noon
        let scale: CGFloat = 0.6 + 0.4 * noonFactor

        // blur: 正午最清晰，日出日落最模糊
        let blur: CGFloat = 60 + 20 * (1.0 - noonFactor)

        return SunPosition(x: x, y: y, visible: true, scale: scale, blur: blur)
    }
}

// Both normal updates and entrance frames sample the same timeline.
struct TimePhaseVisualState: Equatable {
    let hour: Double
    let phase: TimePhase
    let progress: Double
    let colors: BlendedPhaseColors
    let sun: SunPosition

    init(hour: Double, schedule: TimePhaseSchedule) {
        self.hour = TimePhaseSchedule.hourInDay(hour)
        let state = schedule.state(at: self.hour)
        phase = state.phase
        progress = state.progress
        colors = .blend(from: state.phase.colors, to: state.next.colors, progress: state.progress)
        sun = .calculate(hour: self.hour, sunrise: schedule.sunriseHour, sunset: schedule.sunsetHour)
    }
}

struct TimePhaseEntrance {
    let startHour: Double
    private let initialTargetHour: Double
    private var sourceSchedule: TimePhaseSchedule
    private(set) var targetSchedule: TimePhaseSchedule
    private var scheduleChangeProgress = 0.0
    private let paletteChanges: [ClosedRange<Double>]

    init(targetHour: Double, schedule: TimePhaseSchedule) {
        let target = TimePhaseSchedule.hourInDay(targetHour)
        initialTargetHour = target
        let phase = schedule.state(at: target).phase
        let previousIndex = (phase.rawValue - 1 + TimePhase.allCases.count) % TimePhase.allCases.count
        let previousStart = schedule.startHours[previousIndex]
        // Night should start in its own palette, even when sunset was yesterday.
        startHour = phase == .deepNight ? target : (previousStart > target ? previousStart - 24 : previousStart)
        sourceSchedule = schedule
        targetSchedule = schedule
        paletteChanges = schedule.paletteChanges(from: startHour, to: target)
    }

    /// Reserve part of the entrance for visible palette blends. Otherwise a long
    /// steady phase can hide most of the motion and compress the color changes.
    func playbackProgress(at elapsedFraction: Double) -> Double {
        let t = min(1, max(0, elapsedFraction))
        guard t > 0, t < 1 else { return t }
        let eased = t * t * (3 - 2 * t)
        let hours = initialTargetHour - startHour
        guard hours > 0, !paletteChanges.isEmpty else { return eased }

        let clockWeight = 0.48 / hours
        let changeWeight = 0.52 / Double(paletteChanges.count)
        var position = startHour
        var budget = eased
        for change in paletteChanges {
            let holdWeight = (change.lowerBound - position) * clockWeight
            if budget < holdWeight { return (position + budget / clockWeight - startHour) / hours }
            budget -= holdWeight
            let changeHours = change.upperBound - change.lowerBound
            let weight = changeHours * clockWeight + changeWeight
            if budget < weight {
                return (change.lowerBound + changeHours * budget / weight - startHour) / hours
            }
            budget -= weight
            position = change.upperBound
        }
        return min(1, (position + budget / clockWeight - startHour) / hours)
    }

    mutating func updateSchedule(_ schedule: TimePhaseSchedule, at progress: Double) {
        guard targetSchedule != schedule else { return }
        // Late sun-time responses blend into the remaining entrance, without a jump.
        sourceSchedule = scheduleAt(progress)
        targetSchedule = schedule
        scheduleChangeProgress = progress
    }

    func frame(progress: Double, targetHour: Double) -> TimePhaseVisualState {
        let p = min(1, max(0, progress))
        let normalized = TimePhaseSchedule.hourInDay(targetHour)
        let target = normalized + ((initialTargetHour - normalized) / 24).rounded() * 24
        let hour = p == 1 ? target : startHour + (target - startHour) * p
        return TimePhaseVisualState(hour: hour, schedule: scheduleAt(p))
    }

    private func scheduleAt(_ progress: Double) -> TimePhaseSchedule {
        let remaining = 1 - scheduleChangeProgress
        let p = remaining > 0 ? (progress - scheduleChangeProgress) / remaining : 1
        return sourceSchedule.interpolated(to: targetSchedule, progress: p)
    }
}

// MARK: - Time Phase Manager

class TimePhaseManager: ObservableObject {
    @Published private(set) var visualState: TimePhaseVisualState
    var currentPhase: TimePhase { visualState.phase }
    var phaseTransitionProgress: Double { visualState.progress }
    var blendedColors: BlendedPhaseColors { visualState.colors }
    var sunPosition: SunPosition { visualState.sun }
    var currentHour: Double { visualState.hour }
    
    private var updateTimer: Timer?
    private var hasStartedEntrance = false
    private var entranceDisplayLink: CADisplayLink?
    private var previewHour: Double? = nil  // 预览模式
    private let weatherService: WeatherService
    private var sunTimesSubscription: AnyCancellable?
    @Published private(set) var hasActualSunTimes = false
    
    // 动态阶段起始时间（基于真实日出日落）
    @Published private(set) var schedule: TimePhaseSchedule
    
    init(weatherService: WeatherService = .shared) {
        self.weatherService = weatherService
        let times = weatherService.getCurrentSunTimes()
        let initialSchedule = TimePhaseSchedule(civilDawn: times.civilDawnHour,
                                                sunrise: times.sunriseHour, sunset: times.sunsetHour)
        schedule = initialSchedule
        visualState = TimePhaseVisualState(hour: Self.localHour, schedule: initialSchedule)
        
        // 监听预览时间变化通知
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePreviewChanged(_:)),
            name: .timePhasePreviewChanged,
            object: nil
        )
        
        // 初始化动态时间
        updateDynamicTimes()
        hasActualSunTimes = weatherService.sunTimes != nil
        // Every preview shares the asynchronous result, not just the caller that fetched it.
        sunTimesSubscription = weatherService.$sunTimes.dropFirst().sink { [weak self] times in
            guard let self, let times else { return }
            self.updateDynamicTimes(times)
            if !self.hasActualSunTimes { self.hasActualSunTimes = true }
            self.update()
        }
        update()
    }

    var initialEntranceState: TimePhaseVisualState {
        guard !hasStartedEntrance, updateTimer == nil, !isEntranceAnimating else { return visualState }
        let entrance = TimePhaseEntrance(targetHour: currentHour, schedule: schedule)
        return entrance.frame(progress: 0, targetHour: currentHour)
    }
    
    @objc private func handlePreviewChanged(_ notification: Notification) {
        if let hour = notification.userInfo?["hour"] as? Double {
            setPreviewHour(hour)
        }
    }
    
    func start(animateEntranceOnFirstAppearance: Bool = false) {
        guard updateTimer == nil, !isEntranceAnimating else { return }
        if animateEntranceOnFirstAppearance && !hasStartedEntrance {
            startWithEntranceAnimation()
            return
        }
        updateDynamicTimes()
        update()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        timer.tolerance = 0.15
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
    }

    /// Advance a virtual clock along the normal palette and sun trajectory.
    func startWithEntranceAnimation(duration: TimeInterval = 5) {
        stop()
        hasStartedEntrance = true
        updateDynamicTimes()
        guard duration.isFinite, duration > 0 else { start(); return }
        let hour = TimePhaseSchedule.hourInDay(targetHour)
        var entrance = TimePhaseEntrance(targetHour: hour, schedule: schedule)
        guard entrance.startHour < hour else { start(); return }
        isEntranceAnimating = true
        apply(entrance.frame(progress: 0, targetHour: hour))
        var lastFrameTime = CACurrentMediaTime()
        var elapsed = 0.0
        var settleElapsed = 0.0
        var settleDuration = duration
        var settleStartProgress: Double?
        var previousProgress = 0.0
        let target = EntranceFrameTarget { [weak self] link in
            guard let self else { link.invalidate(); return }
            let now = link.targetTimestamp
            // A busy launch may miss a frame. Limit catch-up so the palette stays continuous.
            let step = min(1.0 / 24, max(0, now - lastFrameTime))
            lastFrameTime = now
            if entrance.targetSchedule != self.schedule {
                entrance.updateSchedule(self.schedule, at: previousProgress)
                // Even a response in the final frame gets a short, visible fade.
                let remaining = settleStartProgress == nil ? duration - elapsed : settleDuration - settleElapsed
                settleDuration = max(0.4, remaining)
                settleElapsed = 0
                settleStartProgress = previousProgress
            }
            let t: Double
            if let start = settleStartProgress {
                settleElapsed += step
                let fraction = min(settleElapsed / settleDuration, 1)
                t = start + (1 - start) * fraction
            } else {
                elapsed += step
                t = entrance.playbackProgress(at: elapsed / duration)
            }
            self.apply(entrance.frame(progress: t, targetHour: self.targetHour))
            previousProgress = t
            if t >= 1 {
                link.invalidate()
                self.entranceDisplayLink = nil
                self.isEntranceAnimating = false
                self.start()
            }
        }
        let link = CADisplayLink(target: target, selector: #selector(EntranceFrameTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        entranceDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    private var isEntranceAnimating = false
    
    func fetchSunTimes(for location: CLLocationCoordinate2D) {
        weatherService.fetchSunTimes(for: location) { [weak self] _ in
            self?.updateDynamicTimes()
            self?.update()
        }
    }
    
    func stop() {
        updateTimer?.invalidate()
        updateTimer = nil
        entranceDisplayLink?.invalidate()
        entranceDisplayLink = nil
        isEntranceAnimating = false
    }
    
    func setPreviewHour(_ hour: Double) {
        changePreview(to: hour)
    }
    
    func clearPreview() {
        changePreview(to: nil)
    }

    private func changePreview(to hour: Double?) {
        let wasAnimating = isEntranceAnimating
        if wasAnimating { stop() }
        previewHour = hour
        update()
        if wasAnimating { start() }
    }

    private var targetHour: Double {
        previewHour ?? Self.localHour
    }

    private static var localHour: Double {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: Date())
        return Double(components.hour ?? 0) + Double(components.minute ?? 0) / 60
            + Double(components.second ?? 0) / 3600 + Double(components.nanosecond ?? 0) / 3_600_000_000_000
    }
    
    // 根据日出日落时间计算动态阶段起始时间
    private func updateDynamicTimes(_ times: SunTimes? = nil) {
        // @Published emits before storage changes; use its emitted value in the subscription.
        let sunTimes = times ?? weatherService.getCurrentSunTimes()
        let updated = TimePhaseSchedule(civilDawn: sunTimes.civilDawnHour,
                                        sunrise: sunTimes.sunriseHour, sunset: sunTimes.sunsetHour)
        if schedule != updated { schedule = updated }
    }
    
    private func update() {
        guard !isEntranceAnimating else { return }
        apply(TimePhaseVisualState(hour: targetHour, schedule: schedule))
    }

    private func apply(_ state: TimePhaseVisualState) {
        if visualState != state { visualState = state }
    }
}

private final class EntranceFrameTarget: NSObject {
    let onFrame: (CADisplayLink) -> Void

    init(_ onFrame: @escaping (CADisplayLink) -> Void) { self.onFrame = onFrame }

    @objc func tick(_ link: CADisplayLink) { onFrame(link) }
}
