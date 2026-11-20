import SwiftUI

enum FModeGPSStatus {
    case waiting, ready, weak, lost

    var title: LocalizedStringKey {
        switch self {
        case .waiting: "GPS Waiting"
        case .ready: "GPS Ready"
        case .weak: "GPS Weak"
        case .lost: "GPS Lost"
        }
    }

    fileprivate var ink: Color {
        switch self {
        case .ready: ClusterInk.green
        case .weak, .lost: ClusterInk.amber
        case .waiting: ClusterInk.muted
        }
    }
}

struct FModeSpeedometer: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let roller: NumberRoller
    let rolling: Bool
    let fallback: Double
    let unit: SpeedUnit
    let hiddenSpeed: Bool
    let gps: FModeGPSStatus
    let travelState: GorillaActivityState
    let parkingEntry: Date?
    let motion: GForceParallaxMotion
    let simulator: ACCarSample?
    let richLayout: Bool
    @Binding var didCheck: Bool
    @State private var checkStarted: ContinuousClock.Instant?

    private var checkEnabled: Bool { scenePhase == .active && !reduceMotion }
    private var moving: Bool { fallback >= 3 || (simulator == nil && travelState == .driving) }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                let shell = RoundedRectangle(cornerRadius: height * 0.096, style: .continuous)
                shell.fill(ClusterInk.housing)
                .overlay {
                    shell.strokeBorder(.linearGradient(
                        colors: [Color(hex: "2F2D29"), Color(hex: "171615"), Color(hex: "0B0B0B")],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ), lineWidth: max(0.6, height * 0.004))
                }
                .accessibilityHidden(true)

                if let checkStarted, checkEnabled, !moving {
                    TimelineView(.animation(minimumInterval: 1 / 60)) { _ in
                        let elapsed = checkStarted.duration(to: .now).components
                        let time = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                        instruments(width: width, height: height, ignition: ClusterIgnition(time: time))
                    }
                } else {
                    instruments(width: width, height: height,
                                ignition: checkEnabled && !didCheck && !moving ? ClusterIgnition(time: 0) : nil)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fModeSpeedometer")
        .task(id: checkEnabled) {
            guard checkEnabled, !didCheck else { return }
            didCheck = true
            guard !moving else { return }
            let start = ContinuousClock.now
            checkStarted = start
            try? await Task.sleep(for: .seconds(ClusterIgnition.duration))
            if checkStarted == start { checkStarted = nil }
        }
        .onChange(of: moving) { _, moving in
            if moving { checkStarted = nil }
        }
        .onDisappear { checkStarted = nil }
    }

    private func instruments(width: CGFloat, height: CGFloat, ignition: ClusterIgnition?) -> some View {
        let mainDiameter = width * 0.374
        let sideDiameter = width * 0.262
        let scale = width / 400

        return ZStack {
            if let simulator {
                AuxiliaryDials(force: simulator.gForce, rpm: simulator.rpm,
                               diameter: sideDiameter, ignition: ignition)
            } else {
                PhoneAuxiliaryDials(motion: motion, diameter: sideDiameter, ignition: ignition)
            }

            SpeedDial(roller: roller, rolling: rolling, fallback: fallback, unit: unit, hideSpeed: hiddenSpeed,
                      signal: gps == .ready || gps == .weak || simulator != nil,
                      parkingEntry: travelState == .parking && simulator == nil ? parkingEntry : nil,
                      bestLap: simulator?.bestLap, diameter: mainDiameter,
                      ignition: ignition)
                .frame(width: mainDiameter, height: mainDiameter)
                .position(x: width * 0.5, y: height * 0.525)

            statusLamps(scale: scale, ignition: ignition)
                .position(x: width * 0.140, y: height * 0.213)

            gearDisplay(scale: scale)
                .position(x: width * 0.292, y: height * 0.185)

            statusMessages(width: width, scale: scale, ignition: ignition)
                .position(x: width * 0.836, y: height * 0.236)

            ClusterTemperature(scale: scale)
                .opacity(ignition?.headerReveal ?? 1)
                .position(x: width * 0.381, y: height * 0.073)
            TimelineView(.everyMinute) { timeline in
                Text(timeline.date, format: .dateTime.hour().minute().locale(LanguageManager.locale))
                    .font(clusterFont(8 * scale, weight: .medium))
                    .foregroundStyle(ClusterInk.muted)
            }
            .opacity(ignition?.headerReveal ?? 1)
            .position(x: width * 0.619, y: height * 0.073)

            Text(verbatim: "READY")
                .font(clusterFont(7.6 * scale, weight: .bold))
                .tracking(0.3 * scale)
                .foregroundStyle(ClusterInk.green)
                .opacity(ignition?.readyReveal ?? 1)
                .position(x: width * 0.715, y: height * 0.073)
                .accessibilityLabel(Text("已準備好"))

            if richLayout {
                if let simulator {
                    pedalReadouts(sample: simulator, scale: scale)
                        .frame(width: width * 0.50)
                        .position(x: width * 0.50, y: height * 0.950)
                }
            }
        }
    }

    private func statusMessages(width: CGFloat, scale: CGFloat, ignition: ClusterIgnition?) -> some View {
        let phase = ignition?.messagePhase ?? 2
        let key: LocalizedStringKey
        let symbol: String
        let ink: Color
        switch phase {
        case 0:
            key = "感測器"
            symbol = "waveform.path"
            ink = ClusterInk.amber
        case 1:
            key = LocalizedStringKey(simulator == nil ? travelState.label : String(localized: "電腦遙測已連線"))
            symbol = simulator == nil ? travelState.symbol : "gamecontroller.fill"
            ink = simulator == nil && travelState == .parking ? ClusterInk.rose : ClusterInk.green
        default:
            key = simulator == nil ? gps.title : "遊戲遙測"
            symbol = simulator == nil ? (gps == .lost ? "location.slash" : "location.fill") : "gamecontroller.fill"
            ink = simulator == nil ? gps.ink : ClusterInk.green
        }
        return ClusterBadge(title: key, symbol: symbol, ink: ink,
                            width: width * 0.251, scale: scale,
                            solid: simulator == nil && gps != .ready)
            .opacity(ignition?.messageOpacity ?? 1)
    }

    private func gearDisplay(scale: CGFloat) -> some View {
        let gear: String
        let ink: Color
        let title: String
        if let simulator {
            gear = simulator.gearLabel
            ink = ClusterInk.amber
            title = String(localized: "遊戲遙測")
        } else {
            gear = travelState == .parking ? "P" : travelState == .driving ? "D" : "–"
            ink = travelState == .parking ? ClusterInk.rose : travelState == .driving ? ClusterInk.green : ClusterInk.muted
            title = travelState.localizedLabel(languageCode: LanguageManager.languageCode)
        }
        return VStack(spacing: 3 * scale) {
            Text(verbatim: title)
                .font(clusterFont(max(7, 8 * scale), weight: .semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.76)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4 * scale)
                .padding(.vertical, 2 * scale)
                .background(ink.opacity(0.09), in: Capsule())
                .overlay { Capsule().strokeBorder(ink.opacity(0.56), lineWidth: 0.6 * scale) }

            Text(verbatim: gear)
                .font(clusterFont(18 * scale, weight: .medium))
                .lineLimit(1)
                .frame(width: 23 * scale, height: 26 * scale)
                .background {
                    let recess = UnevenRoundedRectangle(topLeadingRadius: 6 * scale, bottomLeadingRadius: 8 * scale,
                                                        bottomTrailingRadius: 8 * scale, topTrailingRadius: 10 * scale)
                    recess.fill(ink.opacity(0.055))
                        .overlay { recess.strokeBorder(ink.opacity(0.75), lineWidth: 0.85 * scale) }
                }
        }
        .frame(maxWidth: 57 * scale)
        .foregroundStyle(ink)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fModeGear")
    }

    private func statusLamps(scale: CGFloat, ignition: ClusterIgnition?) -> some View {
        let stopped = simulator == nil && (travelState == .parking || travelState == .stationary)
        let active = simulator == nil && travelState == .driving
        let movingOnFoot = simulator == nil && (travelState == .walking || travelState == .cycling)
        let staying = simulator == nil && travelState == .nonAutomotiveParking
        return VStack(spacing: 2.2 * scale) {
            HStack(spacing: 2.6 * scale) {
                lamp("location.fill", ink: gps.ink, active: simulator == nil,
                     check: ignition, index: 0, scale: scale)
                lamp("parkingsign", ink: ClusterInk.rose, active: stopped && travelState == .parking,
                     check: ignition, index: 1, scale: scale)
                lamp("steeringwheel", ink: ClusterInk.green, active: active,
                     check: ignition, index: 2, scale: scale)
                lamp("gamecontroller.fill", ink: ClusterInk.amber, active: simulator != nil,
                     check: ignition, index: 3, scale: scale)
            }
            HStack(spacing: 2.6 * scale) {
                lamp("pause.fill", ink: ClusterInk.rose, active: stopped && travelState == .stationary,
                     check: ignition, index: 4, scale: scale)
                lamp(travelState == .cycling ? "bicycle" : "figure.walk", ink: ClusterInk.green, active: movingOnFoot,
                     check: ignition, index: 5, scale: scale)
                lamp("mappin", ink: ClusterInk.amber, active: staying,
                     check: ignition, index: 6, scale: scale)
            }
        }
        .accessibilityHidden(true)
    }

    private func lamp(_ symbol: String, ink: Color, active: Bool, check: ClusterIgnition?, index: Int, scale: CGFloat) -> some View {
        let settled = check?.settledLamps ?? 1
        let power = (check?.lampPower(index: index) ?? 0) * (1 - settled) + (active ? 1 : 0) * settled
        return Image(systemName: symbol)
            .font(.system(size: 8.7 * scale, weight: .bold))
            .foregroundStyle(ink.opacity(0.25 + 0.75 * power))
            .frame(width: 13.8 * scale, height: 13.8 * scale)
            .background {
                Circle().fill(ink.opacity(0.055 + 0.18 * power))
            }
    }

    private func pedalReadouts(sample: ACCarSample, scale: CGFloat) -> some View {
        HStack(spacing: 8 * scale) {
            pedal("煞車", value: sample.brake, ink: ClusterInk.rose, scale: scale)
            pedal("油門", value: sample.throttle, ink: ClusterInk.green, scale: scale)
        }
    }

    private func pedal(_ title: LocalizedStringKey, value: Double, ink: Color, scale: CGFloat) -> some View {
        HStack(spacing: 3 * scale) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .layoutPriority(1)
            GeometryReader { geometry in
                Capsule().fill(ink.opacity(0.18))
                    .overlay(alignment: .leading) {
                        Capsule().fill(ink).frame(width: geometry.size.width * min(1, max(0, value)))
                    }
            }
            .frame(minWidth: 14 * scale)
            .frame(height: 2 * scale)
            Text(value, format: .percent.precision(.fractionLength(0)))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .font(clusterFont(7.5 * scale, weight: .medium))
        .foregroundStyle(ink)
    }
}

private enum ClusterInk {
    static let housing = Color(hex: "030303")
    static let ivory = Color(hex: "F3F1EA")
    static let warmLabel = Color(hex: "FFF2BA")
    static let warmTick = Color(hex: "B9A738")
    static let warmGreen = Color(hex: "408A58")
    static let amber = Color(hex: "E6AD5A")
    static let green = Color(hex: "7EDB9C")
    static let rose = Color(hex: "EF6C77")
    static let muted = Color(hex: "B9B5AC")

    static func label(warmth: Double) -> Color { ivory.mix(with: warmLabel, by: warmth) }
    static func ticks(warmth: Double) -> Color { ivory.mix(with: warmTick, by: warmth) }
    static func greenTicks(warmth: Double) -> Color { ivory.mix(with: warmGreen, by: warmth) }
}

private func clusterFont(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
    .system(size: max(1, size), weight: weight).width(.condensed).monospacedDigit()
}

private struct ClusterTemperature: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @ObservedObject private var weather = WeatherService.shared
    let scale: CGFloat

    var body: some View {
        VStack(spacing: scale) {
            let reading = weather.observatoryTemperature
            let value = reading?.celsius.formatted(.number.precision(.fractionLength(0)).locale(locale))
            Text(verbatim: "\(value ?? "—") °C")
                .font(clusterFont(8 * scale, weight: .medium))
            Text(verbatim: "HKO")
                .font(clusterFont(4.8 * scale, weight: .medium))
                .opacity(0.65)
        }
        .foregroundStyle(ClusterInk.muted)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("香港天文台氣溫"))
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                weather.fetchTemperatureIfNeeded()
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
            }
        }
    }
}

private struct ClusterBadge: View {
    let title: LocalizedStringKey
    let symbol: String
    let ink: Color
    let width: CGFloat
    let scale: CGFloat
    var solid = false

    var body: some View {
        HStack(spacing: 4 * scale) {
            Image(systemName: symbol)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(title)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.leading)
        }
        .font(clusterFont(max(7, 9 * scale)))
        .foregroundStyle(ink)
        .padding(.horizontal, 7 * scale)
        .padding(.vertical, 6.5 * scale)
        .frame(minHeight: 26 * scale)
        .frame(maxWidth: width, alignment: .leading)
        .background(ink.opacity(solid ? 0.10 : 0.055), in: .capsule)
        .overlay { Capsule().strokeBorder(ink.opacity(solid ? 0.85 : 0.46), lineWidth: max(0.6, 0.85 * scale)) }
    }
}

private struct ClusterIgnition {
    static let duration = 9.4
    let time: TimeInterval

    var returning: Double { ease(4.30, 6.86) }
    var heading: Double {
        let fromRest = ease(1.45, 2.28)
        let outward = ease(2.28, 4.12)
        return 90 + (SpeedDial.start - 90) * fromRest + SpeedDial.sweep * outward * (1 - returning)
    }

    var wordmark: Double { ease(0.37, 0.95) * (1 - ease(1.65, 2.28)) }
    var readout: Double { ease(2.38, 2.96) }
    var headerReveal: Double { ease(2.38, 3.08) }
    var readyReveal: Double { ease(6.55, 7.08) }
    // The reveal boundary is the return needle's exact angle.
    var scaleReveal: Double { returning }
    var sideReveal: Double { ease(5.35, 6.97) }
    var warmth: Double { 1 - ease(7.18, 9.24) }
    var settledLamps: Double { ease(4.65, 5.40) }
    var meterLabel: Double { ease(6.16, 7.03) * (1 - ease(8.12, 8.86)) }
    var meterRotation: Double { -8 * ease(6.16, 7.52) }
    var messagePhase: Int { time < 1.68 ? 0 : time < 3.46 ? 1 : 2 }

    var messageOpacity: Double {
        switch messagePhase {
        case 0: ease(0.08, 0.34) * (1 - ease(1.44, 1.68))
        case 1: ease(1.72, 1.96) * (1 - ease(3.20, 3.46))
        default: ease(3.50, 3.78)
        }
    }

    func meterDot(_ index: Int) -> Double {
        ease(5.78 + Double(index) * 0.16, 6.02 + Double(index) * 0.16)
    }

    func lampPower(index: Int) -> Double {
        let delay = Double(index) * 0.065
        let flicker = 0.48 + 0.52 * pow(cos((time - delay) * .pi * 2.2), 2)
        return ease(0.10 + delay, 0.33 + delay)
            * (1 - ease(3.72 + delay, 4.37 + delay))
            * (flicker + (1 - flicker) * ease(2.62, 3.35))
    }

    private func ease(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (time - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }
}

private struct SpeedDial: View {
    nonisolated static let start = 162.0
    nonisolated static let sweep = 216.0

    let roller: NumberRoller
    let rolling: Bool
    let fallback: Double
    let unit: SpeedUnit
    let hideSpeed: Bool
    let signal: Bool
    let parkingEntry: Date?
    let bestLap: Int?
    let diameter: CGFloat
    let ignition: ClusterIgnition?

    private var metric: Bool { unit == .kilometresPerHour }

    var body: some View {
        ZStack {
            MechanicalBezel(diameter: diameter).equatable()

            let scale = RadialEngraving(kind: metric ? .kilometres : .miles,
                                       warmth: ignition?.warmth ?? 0).equatable()
            if let ignition, ignition.scaleReveal < 1 {
                scale.mask {
                    RadialReveal(start: Self.start, sweep: Self.sweep, progress: ignition.scaleReveal)
                }
            } else {
                scale
            }

            if rolling {
                RollingSpeedDial(roller: roller, dial: self)
            } else {
                reading(fallback)
            }

            if let ignition, ignition.wordmark > 0, !hideSpeed {
                Text(verbatim: "Gorilla")
                    .font(.system(size: diameter * 0.112, weight: .black, design: .serif).width(.condensed))
                    .foregroundStyle(ClusterInk.warmLabel)
                    .opacity(ignition.wordmark)
                    .accessibilityHidden(true)
            }

            lowerScale
                .opacity(ignition?.sideReveal ?? 1)
        }
    }

    fileprivate func reading(_ kmh: Double) -> some View {
        let speed = unit.value(fromKmh: kmh)
        let ratio = min(1, speed / (metric ? 240 : 150))
        let heading = ignition?.heading ?? (Self.start + Self.sweep * ratio)
        let number = Int(min(9999, speed.rounded()))
        return ZStack {
            DialPointer(angle: heading, root: 0.425, tip: 0.913, width: 0.031,
                        dimmed: !signal && ignition == nil, animated: ignition == nil,
                        smooth: rolling)
            VStack(spacing: diameter * 0.022) {
                ClusterNumerals(number: number, warmth: ignition?.warmth ?? 0)
                    .frame(width: diameter * 0.43, height: diameter * 0.134)
                    .accessibilityIdentifier("speedDigits")
                Text(verbatim: unit.symbol)
                    .font(clusterFont(diameter * 0.057))
                    .foregroundStyle(ClusterInk.label(warmth: ignition?.warmth ?? 0))
                    .accessibilityIdentifier("speedUnit")
            }
            .opacity(hideSpeed ? 0 : ignition?.readout ?? 1)
            .accessibilityHidden(hideSpeed)
            .offset(y: diameter * 0.014)
        }
    }

    private var lowerScale: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = size.width * 0.392
                var track = Path()
                track.addArc(center: center, radius: radius, startAngle: .degrees(53), endAngle: .degrees(127),
                             clockwise: false)
                context.stroke(track, with: .color(ClusterInk.ivory.opacity(0.30)), lineWidth: diameter * 0.004)
                for angle in [53.0, 72, 90, 108, 127] {
                    var mark = Path()
                    mark.move(to: radialPoint(center, radius, angle))
                    mark.addLine(to: radialPoint(center, radius - diameter * 0.018, angle))
                    context.stroke(mark, with: .color(ClusterInk.ivory.opacity(angle == 90 ? 0.68 : 0.41)),
                                   lineWidth: max(0.55, diameter * 0.004))
                }
            }
            .accessibilityHidden(true)

            if let parkingEntry {
                VStack(spacing: diameter * 0.008) {
                    Text("已泊車")
                        .lineLimit(1)
                        .minimumScaleFactor(0.64)
                    Text(timerInterval: min(parkingEntry, .now)...Date.distantFuture,
                         pauseTime: nil, countsDown: false, showsHours: true)
                        .lineLimit(1)
                        .minimumScaleFactor(0.70)
                        .multilineTextAlignment(.center)
                }
                .font(clusterFont(max(7, diameter * 0.056)))
                .foregroundStyle(ClusterInk.rose)
                .frame(width: diameter * 0.52)
                .position(x: diameter * 0.5, y: diameter * 0.754)
                .accessibilityElement(children: .combine)
            } else if let bestLap, bestLap > 0 {
                VStack(spacing: diameter * 0.008) {
                    Text("最佳")
                    Text(verbatim: ACPacket.lapTime(bestLap))
                }
                .font(clusterFont(max(7, diameter * 0.056)))
                .foregroundStyle(ClusterInk.amber)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .frame(width: diameter * 0.52)
                .position(x: diameter * 0.5, y: diameter * 0.754)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct RollingSpeedDial: View {
    @ObservedObject var roller: NumberRoller
    let dial: SpeedDial
    var body: some View { dial.reading(roller.display) }
}

private struct PhoneAuxiliaryDials: View {
    @ObservedObject var motion: GForceParallaxMotion
    let diameter: CGFloat
    let ignition: ClusterIgnition?

    var body: some View {
        AuxiliaryDials(force: motion.reading, rpm: nil, diameter: diameter, ignition: ignition)
    }
}

private struct AuxiliaryDials: View {
    @Environment(\.locale) private var locale
    let force: SpeedGForce?
    let rpm: Double?
    let diameter: CGFloat
    let ignition: ClusterIgnition?

    private var reveal: Double { ignition?.sideReveal ?? 1 }
    private var warmth: Double { ignition?.warmth ?? 0 }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                MechanicalBezel(diameter: diameter).equatable()
                ZStack {
                    RadialEngraving(kind: rpm == nil ? .longitudinal : .rpm, warmth: warmth).equatable()
                    if let rpm {
                        DialPointer(angle: 143 + 254 * min(1, rpm / 30_000), root: 0.406, tip: 0.895,
                                    width: 0.022, dimmed: false, animated: true, smooth: true)
                    } else if let force {
                        let angle = 270 + min(1, max(-1, force.longitudinal)) * 129
                        DialPointer(angle: angle, root: 0.406, tip: 0.895,
                                    width: 0.022, dimmed: false, animated: true, smooth: true)
                    }

                    let value = rpm?.formatted(.number.precision(.fractionLength(0)).locale(locale))
                        ?? force?.longitudinal.formatted(.number.precision(.fractionLength(2)).locale(locale)) ?? "—"
                    dialLabel(rpm == nil ? "縱向" : "RPM", value: value, suffix: rpm == nil ? "G" : nil)
                }
                .opacity(reveal)
            }
            .frame(width: diameter, height: diameter)
            .position(x: width * 0.166, y: height * 0.640)

            ZStack {
                MechanicalBezel(diameter: diameter).equatable()
                ZStack {
                    ForceGraticule(warmth: warmth).equatable()
                    if let force {
                        let lateral = min(1, max(-1, force.lateral))
                        let longitudinal = min(1, max(-1, force.longitudinal))
                        Circle().fill(ClusterInk.amber)
                            .frame(width: diameter * 0.050)
                            .shadow(color: ClusterInk.amber.opacity(0.63), radius: diameter * 0.024)
                            .position(x: diameter * (0.5 + 0.31 * lateral),
                                      y: diameter * (0.5 - 0.31 * longitudinal))
                            .accessibilityHidden(true)
                    }
                    VStack {
                        Text("G-force")
                        Spacer(minLength: 0)
                        if let force {
                            let value = force.magnitude.formatted(.number.precision(.fractionLength(2)).locale(locale))
                            Text(verbatim: "\(value) G")
                        } else {
                            Text(verbatim: "—")
                        }
                    }
                    .font(clusterFont(max(6.5, diameter * 0.067)))
                    .foregroundStyle(ClusterInk.label(warmth: warmth))
                    .padding(.vertical, diameter * 0.10)
                }
                .opacity(reveal)
            }
            .frame(width: diameter, height: diameter)
            .accessibilityElement(children: .combine)
            .position(x: width * 0.834, y: height * 0.640)

            GMeterEntrance(diameter: diameter, ignition: ignition)
                .frame(width: diameter * 1.4, height: diameter * 1.4)
                .position(x: width * 0.834, y: height * 0.640)
        }
    }

    private func dialLabel(_ title: LocalizedStringKey, value: String, suffix: String?) -> some View {
        VStack(spacing: diameter * 0.016) {
            Text(title)
                .font(clusterFont(max(6.5, diameter * 0.070)))
                .foregroundStyle(ClusterInk.label(warmth: warmth).opacity(0.83))
                .lineLimit(2)
                .minimumScaleFactor(0.74)
            Text(verbatim: suffix.map { "\(value) \($0)" } ?? value)
                .font(clusterFont(diameter * 0.111))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(ClusterInk.label(warmth: warmth))
        }
        .frame(width: diameter * 0.56)
        .accessibilityElement(children: .combine)
    }
}

private struct MechanicalBezel: View, Equatable {
    let diameter: CGFloat

    var body: some View {
        let circle = Circle()
        ZStack {
            circle.fill(Color(hex: "070605"))
                .shadow(color: .black.opacity(0.69), radius: diameter * 0.014, y: diameter * 0.011)
            circle.strokeBorder(.linearGradient(
                colors: [Color(hex: "27241F"), Color(hex: "11100E"), Color(hex: "4C463C")],
                startPoint: .top, endPoint: .bottom
            ), lineWidth: diameter * 0.039)
            circle.strokeBorder(.angularGradient(
                stops: [
                    .init(color: Color(hex: "28251F"), location: 0),
                    .init(color: Color(hex: "5D574A"), location: 0.17),
                    .init(color: Color(hex: "A59C87"), location: 0.25),
                    .init(color: Color(hex: "E5D6B7"), location: 0.32),
                    .init(color: Color(hex: "B1A38A"), location: 0.36),
                    .init(color: Color(hex: "524B3F"), location: 0.43),
                    .init(color: Color(hex: "211F1B"), location: 0.55),
                    .init(color: Color(hex: "494338"), location: 0.70),
                    .init(color: Color(hex: "28251F"), location: 1)
                ], center: .center, startAngle: .zero, endAngle: .degrees(360)
            ), lineWidth: diameter * 0.016)
                .padding(diameter * 0.022)
            circle.strokeBorder(.linearGradient(
                colors: [Color(hex: "413B30"), Color(hex: "15130F"), Color(hex: "A49B86")],
                startPoint: .topTrailing, endPoint: .bottomLeading
            ), lineWidth: max(0.45, diameter * 0.003))
                .padding(diameter * 0.034)
            circle.fill(.radialGradient(
                colors: [Color(hex: "100F0D"), Color(hex: "080807"), Color(hex: "030303")],
                center: UnitPoint(x: 0.44, y: 0.38), startRadius: 0, endRadius: diameter * 0.60
            ))
            .overlay { circle.strokeBorder(.black.opacity(0.76), lineWidth: max(0.45, diameter * 0.004)) }
            .padding(diameter * 0.038)
        }
        .accessibilityHidden(true)
    }
}

private struct RadialEngraving: View, Equatable {
    enum Kind {
        case kilometres, miles, longitudinal, rpm
        var start: Double {
            switch self {
            case .kilometres, .miles: SpeedDial.start
            case .longitudinal: 141
            case .rpm: 143
            }
        }
        var sweep: Double {
            switch self {
            case .kilometres, .miles: SpeedDial.sweep
            case .longitudinal: 258
            case .rpm: 254
            }
        }
        var marks: Int {
            switch self {
            case .kilometres: 120
            case .miles: 150
            case .longitudinal: 80
            case .rpm: 60
            }
        }
        var majorStep: Int {
            switch self {
            case .kilometres: 15
            case .miles: 25
            case .longitudinal: 20
            case .rpm: 10
            }
        }
        var mediumStep: Int { 5 }
        var main: Bool { self == .kilometres || self == .miles }

        func digit(_ index: Int) -> String {
            switch self {
            case .kilometres: String(index * 2)
            case .miles: String(index)
            case .rpm: String(index / 2)
            case .longitudinal:
                switch index {
                case 0: "−1"
                case 20: "−0.5"
                case 60: "0.5"
                case 40: "0"
                default: "1"
                }
            }
        }

    }

    let kind: Kind
    let warmth: Double

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width / 2
            for (ratio, alpha) in [(0.893, 0.44), (0.425, 0.32)] {
                var arc = Path()
                arc.addArc(center: center, radius: radius * ratio, startAngle: .degrees(kind.start),
                           endAngle: .degrees(kind.start + kind.sweep), clockwise: false)
                context.stroke(arc, with: .color(ClusterInk.ticks(warmth: warmth).opacity(alpha)),
                               lineWidth: max(0.4, radius * 0.0045))
            }

            var primary = [Path(), Path(), Path()]
            var secondary = [Path(), Path(), Path()]
            for index in 0...kind.marks {
                let angle = kind.start + kind.sweep * Double(index) / Double(kind.marks)
                let major = index.isMultiple(of: kind.majorStep)
                let medium = index.isMultiple(of: kind.mediumStep)
                let rank = major ? 0 : medium ? 1 : 2
                let segments = [0.776, 0.829, 0.861]
                let inner = radialPoint(center, radius * segments[rank], angle)
                let outer = radialPoint(center, radius * 0.890, angle)
                if kind == .longitudinal && index < kind.marks / 2 {
                    secondary[rank].move(to: outer)
                    secondary[rank].addLine(to: inner)
                } else {
                    primary[rank].move(to: outer)
                    primary[rank].addLine(to: inner)
                }

                if major && (!kind.main || index != 0) {
                    let label = Text(verbatim: kind.digit(index))
                        .font(clusterFont(radius * (kind.main ? 0.160 : 0.153)))
                        .foregroundColor(ClusterInk.label(warmth: warmth))
                    context.draw(label, at: radialPoint(center, radius * 0.677, angle))
                }
            }
            for (paths, ink) in [(primary, ClusterInk.ticks(warmth: warmth)),
                                 (secondary, ClusterInk.greenTicks(warmth: warmth))] {
                for (rank, path) in paths.enumerated() {
                    let width = [0.014, 0.0075, 0.0042][rank]
                    let alpha = [1.0, 0.93, 0.85][rank]
                    context.stroke(path, with: .color(ink.opacity(alpha)),
                                   style: StrokeStyle(lineWidth: max(0.42, radius * width), lineCap: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct RadialReveal: View {
    let start: Double
    let sweep: Double
    let progress: Double

    var body: some View {
        Canvas { context, size in
            guard progress > 0 else { return }
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var sector = Path()
            sector.move(to: center)
            sector.addArc(center: center, radius: size.width / 2 + 1,
                          startAngle: .degrees(start + sweep * (1 - progress)),
                          // The final label is centred on the last tick and
                          // extends past it. Only the leading edge follows the needle.
                          endAngle: .degrees(start + sweep + 20), clockwise: false)
            sector.closeSubpath()
            context.fill(sector, with: .color(.white))
        }
    }
}

private struct GMeterEntrance: View {
    let diameter: CGFloat
    let ignition: ClusterIgnition?

    var body: some View {
        Canvas { context, size in
            // The larger canvas includes the lettering outside the bezel.
            // Geometry stays relative to the dial, independent of that padding.
            let center = CGPoint(x: size.width / 2 + diameter * 0.012,
                                 y: size.height / 2 - diameter * 0.012)
            let radius = diameter * 0.550
            let rotation = ignition?.meterRotation ?? -8

            for index in 0..<6 {
                let power = ignition?.meterDot(index) ?? 1
                guard power > 0 else { continue }
                let position = radialPoint(center, radius, -57 + Double(index) * 5.9)
                let d = diameter * 0.024 * (0.7 + 0.3 * power)
                let dot = Path(ellipseIn: CGRect(x: position.x - d / 2, y: position.y - d / 2, width: d, height: d))
                let tint = index < 2 ? ClusterInk.green : ClusterInk.ticks(warmth: 1)
                let color = ClusterInk.warmLabel.mix(with: tint, by: power)
                context.fill(dot, with: .color(color.opacity(power * (0.88 - Double(index) * 0.075))))
            }

            let labelPower = ignition?.meterLabel ?? 0
            guard labelPower > 0 else { return }
            for (index, glyph) in "G·METER".enumerated() {
                let reveal = min(1, max(0, labelPower * 4 - Double(index) * 0.24))
                let angle = -51 + Double(index) * 6.0 + rotation
                let position = radialPoint(center, radius + diameter * 0.062, angle)
                var letter = context
                letter.translateBy(x: position.x, y: position.y)
                letter.rotate(by: .degrees(angle + 90))
                let text = Text(verbatim: String(glyph))
                    .font(clusterFont(diameter * 0.071, weight: .bold))
                    .foregroundColor(ClusterInk.warmLabel.opacity(reveal))
                letter.draw(text, at: .zero)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ForceGraticule: View, Equatable {
    let warmth: Double

    var body: some View {
        Canvas { context, size in
            let lineInk = ClusterInk.ticks(warmth: warmth)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width * 0.31
            let arm = radius * 0.29
            let points: [CGPoint] = [
                .init(x: -arm, y: -radius), .init(x: arm, y: -radius), .init(x: arm, y: -arm),
                .init(x: radius, y: -arm), .init(x: radius, y: arm), .init(x: arm, y: arm),
                .init(x: arm, y: radius), .init(x: -arm, y: radius), .init(x: -arm, y: arm),
                .init(x: -radius, y: arm), .init(x: -radius, y: -arm), .init(x: -arm, y: -arm)
            ]
            var outline = Path()
            outline.addLines(points.map { CGPoint(x: center.x + $0.x, y: center.y + $0.y) })
            outline.closeSubpath()
            context.fill(outline, with: .color(lineInk.opacity(0.025)))
            context.stroke(outline, with: .color(lineInk.opacity(0.53)), lineWidth: max(0.4, size.width * 0.0045))

            var ticks = Path()
            for index in -10...10 where abs(index) > 3 {
                let offset = radius * Double(index) / 10
                let length = arm * (index.isMultiple(of: 5) ? 0.45 : 0.23)
                ticks.move(to: CGPoint(x: center.x + offset, y: center.y - arm))
                ticks.addLine(to: CGPoint(x: center.x + offset, y: center.y - arm + length))
                ticks.move(to: CGPoint(x: center.x + offset, y: center.y + arm))
                ticks.addLine(to: CGPoint(x: center.x + offset, y: center.y + arm - length))
                ticks.move(to: CGPoint(x: center.x - arm, y: center.y + offset))
                ticks.addLine(to: CGPoint(x: center.x - arm + length, y: center.y + offset))
                ticks.move(to: CGPoint(x: center.x + arm, y: center.y + offset))
                ticks.addLine(to: CGPoint(x: center.x + arm - length, y: center.y + offset))
            }
            context.stroke(ticks, with: .color(lineInk.opacity(0.91)), lineWidth: max(0.4, size.width * 0.0045))
            for angle in [0.0, 90, 180, 270] {
                let label = Text(verbatim: "1")
                    .font(clusterFont(size.width * 0.064))
                    .foregroundColor(ClusterInk.label(warmth: warmth))
                context.draw(label, at: radialPoint(center, radius * 0.89, angle))
            }

            var zero = Path()
            zero.move(to: CGPoint(x: center.x - arm * 0.49, y: center.y))
            zero.addLine(to: CGPoint(x: center.x + arm * 0.49, y: center.y))
            zero.move(to: CGPoint(x: center.x, y: center.y - arm * 0.49))
            zero.addLine(to: CGPoint(x: center.x, y: center.y + arm * 0.49))
            context.stroke(zero, with: .color(lineInk.opacity(0.72)), lineWidth: max(0.4, size.width * 0.0045))
        }
        .accessibilityHidden(true)
    }
}

private struct DialPointer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let angle: Double
    let root: Double
    let tip: Double
    let width: Double
    let dimmed: Bool
    let animated: Bool
    let smooth: Bool

    var body: some View {
        NeedleArtwork(root: root, tip: tip, width: width).equatable()
            .rotationEffect(.degrees(angle))
            .animation(animated && !reduceMotion
                       ? (smooth ? .linear(duration: 0.11) : .smooth(duration: 0.26)) : nil, value: angle)
            .opacity(dimmed ? 0.42 : 1)
            .accessibilityHidden(true)
    }
}

private struct NeedleArtwork: View, Equatable {
    let root: Double
    let tip: Double
    let width: Double

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2
            let x = size.width / 2 + radius * root
            let end = size.width / 2 + radius * tip
            let y = size.height / 2
            let thick = radius * width
            let thin = thick * 0.45
            var blade = Path()
            blade.move(to: CGPoint(x: x + thick, y: y - thick))
            blade.addLine(to: CGPoint(x: end - thin, y: y - thin))
            blade.addQuadCurve(to: CGPoint(x: end - thin, y: y + thin), control: CGPoint(x: end + thin, y: y))
            blade.addLine(to: CGPoint(x: x + thick, y: y + thick))
            blade.addQuadCurve(to: CGPoint(x: x + thick, y: y - thick), control: CGPoint(x: x - thick, y: y))
            blade.closeSubpath()
            context.fill(blade, with: .linearGradient(
                Gradient(colors: [Color(hex: "F8AE8B"), Color(hex: "DE8362"), Color(hex: "B4634D")]),
                startPoint: CGPoint(x: x, y: y - thick), endPoint: CGPoint(x: end, y: y + thin)
            ))
        }
    }
}

private func radialPoint(_ center: CGPoint, _ radius: CGFloat, _ angle: Double) -> CGPoint {
    let radians = angle * .pi / 180
    return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
}

/// Monoline, squarish digits for the centre display. All other labels use the
/// system font so localized scripts retain their own glyphs and spacing.
private struct ClusterNumerals: View {
    @Environment(\.locale) private var locale
    let number: Int
    let warmth: Double

    var body: some View {
        Canvas { context, size in
            let digits = String(number).compactMap(\.wholeNumberValue)
            let advance = min(size.height * 0.81, size.width / CGFloat(max(1, digits.count)))
            let height = min(size.height, advance / 0.79)
            let width = height * 0.62
            let dx = (size.width - advance * CGFloat(digits.count - 1) - width) / 2
            let dy = (size.height - height) / 2
            var outlines = Path()
            for (index, digit) in digits.enumerated() {
                let shape = Self.glyph(digit).applying(
                    CGAffineTransform(a: width, b: 0, c: 0, d: height,
                                      tx: dx + advance * CGFloat(index), ty: dy)
                )
                outlines.addPath(shape)
            }
            let weight = max(0.82, height * 0.112)
            let ink = ClusterInk.label(warmth: warmth)
            context.stroke(outlines, with: .color(ink.opacity(0.15)),
                           style: StrokeStyle(lineWidth: weight + 1.3, lineCap: .round, lineJoin: .round))
            context.stroke(outlines, with: .color(ink),
                           style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
        }
        .accessibilityLabel(Text(verbatim: number.formatted(.number.grouping(.never).locale(locale))))
    }

    private static func glyph(_ digit: Int) -> Path {
        Path { path in
            func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
            func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
            func curve(_ x: CGFloat, _ y: CGFloat, via cx: CGFloat, _ cy: CGFloat) {
                path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
            }

            switch digit {
            case 0:
                path.addRoundedRect(in: CGRect(x: 0.06, y: 0.07, width: 0.88, height: 0.86),
                                    cornerSize: CGSize(width: 0.32, height: 0.22))
            case 1:
                move(0.24, 0.24); line(0.56, 0.07); line(0.56, 0.93)
            case 2:
                move(0.08, 0.22); curve(0.51, 0.07, via: 0.15, 0.07)
                curve(0.92, 0.27, via: 0.94, 0.07); curve(0.71, 0.51, via: 0.90, 0.37)
                line(0.08, 0.93); line(0.94, 0.93)
            case 3:
                move(0.11, 0.17); curve(0.54, 0.07, via: 0.26, 0.07)
                curve(0.92, 0.27, via: 0.94, 0.07); curve(0.62, 0.47, via: 0.91, 0.45)
                line(0.41, 0.47); move(0.62, 0.47); curve(0.94, 0.68, via: 0.94, 0.47)
                curve(0.51, 0.93, via: 0.94, 0.93); curve(0.08, 0.81, via: 0.20, 0.93)
            case 4:
                move(0.68, 0.07); line(0.06, 0.64); line(0.95, 0.64)
                move(0.73, 0.07); line(0.73, 0.93)
            case 5:
                move(0.89, 0.07); line(0.16, 0.07); line(0.11, 0.47)
                curve(0.55, 0.40, via: 0.26, 0.40)
                curve(0.94, 0.65, via: 0.94, 0.40); curve(0.51, 0.93, via: 0.94, 0.93)
                curve(0.07, 0.81, via: 0.20, 0.93)
            case 6:
                move(0.85, 0.13); curve(0.52, 0.07, via: 0.70, 0.07)
                curve(0.08, 0.38, via: 0.08, 0.07); line(0.08, 0.67)
                curve(0.50, 0.93, via: 0.08, 0.93); curve(0.94, 0.67, via: 0.94, 0.93)
                curve(0.52, 0.43, via: 0.94, 0.43); curve(0.08, 0.59, via: 0.18, 0.43)
            case 7:
                move(0.08, 0.07); line(0.94, 0.07); line(0.39, 0.93)
            case 8:
                path.addRoundedRect(in: CGRect(x: 0.11, y: 0.07, width: 0.78, height: 0.41),
                                    cornerSize: CGSize(width: 0.28, height: 0.20))
                path.addRoundedRect(in: CGRect(x: 0.06, y: 0.48, width: 0.88, height: 0.45),
                                    cornerSize: CGSize(width: 0.32, height: 0.21))
            default:
                move(0.15, 0.87); curve(0.48, 0.93, via: 0.30, 0.93)
                curve(0.92, 0.62, via: 0.92, 0.93); line(0.92, 0.33)
                curve(0.50, 0.07, via: 0.92, 0.07); curve(0.06, 0.33, via: 0.06, 0.07)
                curve(0.48, 0.57, via: 0.06, 0.57); curve(0.92, 0.41, via: 0.82, 0.57)
            }
        }
    }
}
