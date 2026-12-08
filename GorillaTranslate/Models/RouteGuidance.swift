import MapKit

@MainActor enum RouteGuidanceSpeech {
    static let enabledKey = "navigationSpeechEnabled"

    enum Sample: String, CaseIterable, Identifiable {
        case turnLeft, turnRight, roundabout, highwayExit, arrival

        var id: String { rawValue }

        var title: String.LocalizationValue {
            switch self {
            case .turnLeft: "向左轉"
            case .turnRight: "向右轉"
            case .roundabout: "迴旋處"
            case .highwayExit: "左側出口"
            case .arrival: "即將到達目的地"
            }
        }

        var distance: Int {
            switch self {
            case .turnLeft: 150
            case .turnRight: 80
            case .roundabout: 250
            case .highwayExit: 350
            case .arrival: 0
            }
        }

        var step: RouteJunctionStep {
            let symbol: RouteJunctionStep.Symbol = switch self {
            case .turnLeft: .left
            case .turnRight: .right
            case .roundabout: .roundabout(exit: 2, layout: nil, clockwise: nil)
            case .highwayExit: .exitLeft
            case .arrival: .arrive
            }
            let instruction = self == .turnLeft ? "Turn left onto Sha On St" : ""
            let site = self == .turnLeft ? MKMapPoint(.init(latitude: 22.42789, longitude: 114.24255)) : nil
            return .init(id: 0, instruction: instruction, distance: nil, symbol: symbol,
                         site: site, signedExit: self == .highwayExit ? "3A" : nil)
        }
    }

    static func speak(_ step: RouteJunctionStep, distance: Int) -> Bool {
        guard UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true else { return false }
        return play(step, distance: distance, preview: nil)
    }

    static func togglePreview(_ sample: Sample) {
        let store = TrafficCameraStore.shared
        if store.navigationPreview == sample {
            store.stopNavigationPreview()
        } else {
            _ = play(sample.step, distance: sample.distance, preview: sample)
        }
    }

    private static func play(_ step: RouteJunctionStep, distance: Int, preview: Sample?) -> Bool {
        let preferred = CameraSpeechLanguage.resolve(
            preference: UserDefaults.standard.string(forKey: CameraSpeechLanguage.preferenceKey) ?? "app",
            appLanguage: LanguageManager.languageCode, systemLanguages: Locale.preferredLanguages
        )
        let fallback: CameraSpeechLanguage? = switch preferred {
        case .traditionalChinese: .simplifiedChinese
        case .simplifiedChinese: .traditionalChinese
        default: nil
        }
        guard let voice = CameraSystemVoice.availableVoice(preferred)
                ?? fallback.flatMap(CameraSystemVoice.availableVoice) else { return false }
        let text = prompt(for: step, distance: distance, language: preferred)
        let approachingDestination = if case .arrive = step.symbol { true } else { false }
        return TrafficCameraStore.shared.speakNavigation(text, voice: voice,
            approachingDestination: approachingDestination, preview: preview)
    }

    static func prompt(for step: RouteJunctionStep, distance: Int, language: CameraSpeechLanguage) -> String {
        let code = language.rawValue
        let locale = Locale(identifier: language == .cantonese ? "zh-HK" : code)
        let bundle = LanguageManager.bundle(for: code)
        if case .arrive = step.symbol, distance == 0 {
            return String(localized: "即將到達目的地", bundle: bundle, locale: locale)
        }
        var parts: [String] = []
        if distance > 0 {
            let meters = Measurement(value: Double(distance), unit: UnitLength.meters)
                .formatted(.measurement(width: .wide, usage: .asProvided).locale(locale))
            parts.append(MapDisplayLanguage.isChinese(code)
                         ? meters + (language == .simplifiedChinese ? "后" : "後") : meters)
        }
        if MapDisplayLanguage.isChinese(code) {
            parts.append(chineseInstruction(for: step, language: language))
            return parts.joined(separator: "，")
        }
        parts.append(step.maneuverTitle(language: code))
        if case let .roundabout(exit?, _, _) = step.symbol {
            parts.append(String(localized: "第 \(exit) 個出口", bundle: bundle, locale: locale))
        } else if let exit = step.highwayExit {
            parts.append(String(localized: "出口 \(exit)", bundle: bundle, locale: locale))
        }
        if let road = step.roadName(language: code) {
            parts.append(road)
        }
        return parts.joined(separator: ", ")
    }

    private static func chineseInstruction(for step: RouteJunctionStep, language: CameraSpeechLanguage) -> String {
        let code = language.rawValue
        let simplified = language == .simplifiedChinese
        let cantonese = language == .cantonese
        let action = step.maneuverTitle(language: code)
        let names = step.spokenNames(language: code)
        let road = names.road.flatMap { MapDisplayLanguage.containsHan($0) ? $0 : nil }
        let direction = names.direction.flatMap { MapDisplayLanguage.containsHan($0) ? $0 : nil }
        let destination = direction ?? road
        let toward = destination.map { "，前往\($0)" } ?? ""
        let from = cantonese ? "由" : simplified ? "从" : "從"
        let leave = simplified ? "驶出" : "駛出"

        if step.isHighwayExit {
            let exit: String
            if let number = step.highwayExit {
                exit = "\(number)\(simplified ? "号" : "號")出口"
            } else {
                exit = action
            }
            return from + exit + leave + toward
        }
        switch step.symbol {
        case .roundabout(let exit?, _, _):
            let at = cantonese ? "喺" : "在"
            let ordinal = "第\(exit)\(simplified ? "个" : "個")出口"
            return at + action + from + ordinal + leave + toward
        case .left, .right, .slightLeft, .slightRight:
            let enter = simplified ? "进入" : "進入"
            if let road { return action + enter + road }
            return action + toward
        case .arrive, .start:
            return action
        default:
            return action + (destination.map { "，\($0)" } ?? "")
        }
    }
}

struct RouteGuidanceCue: Equatable {
    let routeID: UUID
    let step: RouteJunctionStep?
    let distance: Int?
    let upcoming: ArraySlice<RouteJunctionStep>
    let roundaboutProgress: Double
    let diagramRevision: Int
    var legDistances: [Int: Int] = [:]

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.routeID == rhs.routeID && lhs.step?.id == rhs.step?.id && lhs.distance == rhs.distance &&
            lhs.upcoming.first?.id == rhs.upcoming.first?.id &&
            lhs.roundaboutProgress == rhs.roundaboutProgress && lhs.diagramRevision == rhs.diagramRevision
    }
}

struct RouteGuidanceDirection {
    let bearing: Double
    let weight: Double

    init?(location: CLLocation, heading: CLHeading?) {
        let phone = heading.flatMap { heading -> Double? in
            guard (0...25).contains(heading.headingAccuracy), (0..<360).contains(heading.trueHeading),
                  abs(heading.timestamp.timeIntervalSince(location.timestamp)) <= 2.5 else { return nil }
            return heading.trueHeading
        }
        if location.speed >= 2.5, (0..<360).contains(location.course),
           (0...35).contains(location.courseAccuracy) {
            let difference = phone.map { RouteJunctionStep.wrapped($0 - location.course) }
            bearing = location.course + (difference.map { abs($0) <= 40 ? $0 * 0.28 : 0 } ?? 0)
            weight = 16
        } else if let phone {
            bearing = phone
            // A handheld phone may face sideways. Use it only to break ties.
            weight = 6
        } else {
            return nil
        }
    }
}

final class RouteGuidanceProgress {
    private struct Segment {
        let start: MKMapPoint
        let end: MKMapPoint
        let offset: CLLocationDistance
        let length: CLLocationDistance
        let bearing: Double
    }

    private struct Maneuver {
        var offset: CLLocationDistance
        var passedOffset: CLLocationDistance
        let section: ClosedRange<CLLocationDistance>

        var roundabout: ClosedRange<Double>? {
            passedOffset - offset >= 4 ? offset...passedOffset : nil
        }
    }

    private struct Curve {
        let start: Int
        var end: Int
        var turn: Double
        var samples: Int
    }

    private let id = UUID()
    let route: MKRoute
    private let segments: [Segment]
    private var maneuvers: [Maneuver]
    private var instructions: [RouteJunctionStep]
    private var traveled = 0.0
    private var nextIndex = 0
    private var lastMatch: Date?
    private var lastPosition: MKMapPoint?
    private var onRoute = false
    private var arrivalLeadDistance = 0.0
    private var diagramRevision = 0
    private var legDistances: [Int: Int] = [:]
    private var announcedStep: Int?
    private var announcedNear = false

    init(route: MKRoute) {
        self.route = route
        let steps = RouteJunctionStep.make(from: route)
        let stepsByID = Dictionary(uniqueKeysWithValues: steps.map { ($0.id, $0) })
        var segments: [Segment] = []
        var maneuvers: [Maneuver] = []
        var instructions: [RouteJunctionStep] = []
        var offset = 0.0
        for (index, step) in route.steps.enumerated() {
            let start = offset
            let points = step.polyline.points()
            for position in 1..<max(1, step.polyline.pointCount) {
                let a = points[position - 1]
                let b = points[position]
                let length = a.distance(to: b)
                guard length > 0.05 else { continue }
                segments.append(.init(start: a, end: b, offset: offset, length: length,
                                      bearing: RouteJunctionStep.bearing(from: a, to: b)))
                offset += length
            }
            if let instruction = stepsByID[index + 1] {
                var target = start
                var passed = start
                if case .arrive = instruction.symbol {
                    target = offset
                    passed = offset
                } else if case let .roundabout(_, _, clockwise) = instruction.symbol,
                          let arc = Self.roundaboutCurve(in: instruction.departure, clockwise: clockwise) {
                    target = min(offset, start + arc.lowerBound)
                    passed = min(offset, start + arc.upperBound)
                }
                maneuvers.append(.init(offset: target, passedOffset: passed, section: start...offset))
                instructions.append(instruction)
            }
        }
        if let last = steps.last, last.id > route.steps.count {
            maneuvers.append(.init(offset: offset, passedOffset: offset, section: offset...offset))
            instructions.append(last)
        }
        self.segments = segments
        self.maneuvers = maneuvers
        self.instructions = instructions
        updateLegDistances()
    }

    var junctionSteps: [RouteJunctionStep] {
        instructions
    }

    func apply(_ roads: RouteJunctionRoads) {
        for index in instructions.indices {
            let step = roads.annotate(instructions[index])
            instructions[index] = step
            guard case let .roundabout(_, layout?, _) = step.symbol else { continue }
            let section = maneuvers[index].section
            let search = max(0, section.lowerBound - 90)...(section.upperBound + 100)
            guard let entry = layout.entrySite.flatMap({ match($0, in: search, direction: nil) }),
                  let exit = layout.exitSite.flatMap({ match($0, in: search, direction: nil) }),
                  entry.distance < 18, exit.distance < 18,
                  (4...320).contains(exit.offset - entry.offset) else { continue }
            maneuvers[index].offset = entry.offset
            maneuvers[index].passedOffset = exit.offset
        }
        diagramRevision += 1
        updateLegDistances()
    }

    private func updateLegDistances() {
        for (index, step) in instructions.enumerated() {
            let previous = index == 0 ? 0 : maneuvers[index - 1].offset
            legDistances[step.id] = Int(max(0, maneuvers[index].offset - previous).rounded())
        }
    }

    var cue: RouteGuidanceCue {
        let remaining = instructions.dropFirst(nextIndex)
        guard onRoute, let step = remaining.first else {
            return .init(routeID: id, step: nil, distance: nil, upcoming: remaining,
                         roundaboutProgress: 0, diagramRevision: diagramRevision,
                         legDistances: legDistances)
        }
        let maneuver = maneuvers[nextIndex]
        let distance = max(0, maneuver.offset - traveled)
        let increment = distance >= 1000 ? 100.0 : distance >= 100 ? 10.0 : 5.0
        let progress = maneuver.roundabout.map {
            min(1, max(0, (traveled - $0.lowerBound) / ($0.upperBound - $0.lowerBound)))
        } ?? 0
        let displayDistance = distance <= arrivalLeadDistance ? 0 : Int((distance / increment).rounded() * increment)
        return .init(routeID: id, step: step, distance: displayDistance,
                     upcoming: remaining.dropFirst(), roundaboutProgress: (progress * 100).rounded() / 100,
                     diagramRevision: diagramRevision, legDistances: legDistances)
    }

    var remainingDistance: CLLocationDistance? {
        guard lastMatch != nil, let last = segments.last else { return nil }
        return max(0, last.offset + last.length - traveled)
    }

    @MainActor func announce(_ cue: RouteGuidanceCue, speed: Double) {
        guard let step = cue.step, let distance = cue.distance else { return }
        let near = distance <= 35
        guard speed >= 1.7 || near && distance == 0 else { return }
        guard Double(distance) <= min(380, max(125, speed * 14)),
              announcedStep != step.id || near && !announcedNear,
              RouteGuidanceSpeech.speak(step, distance: distance) else { return }
        announcedStep = step.id
        announcedNear = near
    }

    func update(at point: MKMapPoint, accuracy: CLLocationAccuracy, time: Date,
                speed: Double, direction: RouteGuidanceDirection?) -> RouteGuidanceCue? {
        guard (0...60).contains(accuracy), lastMatch.map({ time >= $0 }) ?? true else { return nil }
        let elapsed = lastMatch.map { time.timeIntervalSince($0) } ?? 0
        let activeArc = maneuvers.indices.contains(nextIndex) ? maneuvers[nextIndex].roundabout : nil
        let nearRoundabout = activeArc.map { traveled >= $0.lowerBound - 45 } ?? false
        if nearRoundabout && accuracy > 35 && onRoute { return cue }
        let displacement = lastPosition.map { $0.distance(to: point) } ?? 0
        let lower = max(0, traveled - 40)
        let forward = nearRoundabout && lastPosition != nil
            ? max(10, min(220, max(displacement * 1.5, max(0, speed) * elapsed * 1.4) + 9))
            : min(2400, 160 + elapsed * 45)
        guard let match = match(point, in: lower...(traveled + forward), direction: nearRoundabout ? direction : nil),
              match.distance <= min(45, max(22, accuracy * 1.2)), !maneuvers.isEmpty else {
            if nearRoundabout && onRoute { return cue }
            onRoute = false
            return cue
        }
        // Turning the handset while parked must never advance the route.
        if lastPosition == nil || !nearRoundabout || (displacement >= 2 && (speed < 0 || speed >= 0.7)) {
            traveled = max(traveled, match.offset)
            lastPosition = point
            lastMatch = time
        }
        onRoute = true
        let approachingDestination = if case .arrive = instructions[nextIndex].symbol { true } else { false }
        arrivalLeadDistance = approachingDestination ? min(45, max(25, accuracy + max(0, speed)))
            : min(34, max(18, accuracy * 0.65 + max(0, speed) * 1.25))
        let passingTolerance = min(11, max(4, accuracy * 0.35))
        while nextIndex + 1 < maneuvers.count, traveled > maneuvers[nextIndex].passedOffset + passingTolerance {
            nextIndex += 1
        }
        return cue
    }

    private func match(_ point: MKMapPoint, in range: ClosedRange<Double>,
                       direction: RouteGuidanceDirection?) -> (offset: Double, distance: Double)? {
        var lo = 0
        var hi = segments.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if segments[mid].offset + segments[mid].length < range.lowerBound { lo = mid + 1 } else { hi = mid }
        }

        var best: (offset: Double, distance: Double)?
        var bestScore = Double.infinity
        for segment in segments[lo...] {
            if segment.offset > range.upperBound { break }
            let x = segment.end.x - segment.start.x
            let y = segment.end.y - segment.start.y
            let projection = ((point.x - segment.start.x) * x + (point.y - segment.start.y) * y) / (x * x + y * y)
            let fraction = min(1, max(0, projection))
            let offset = segment.offset + fraction * segment.length
            guard range.contains(offset) else { continue }
            let snapped = MKMapPoint(x: segment.start.x + fraction * x, y: segment.start.y + fraction * y)
            let distance = point.distance(to: snapped)
            let alignment = direction.map {
                abs(RouteJunctionStep.wrapped(segment.bearing - $0.bearing)) / 180 * $0.weight
            } ?? 0
            if distance + alignment + 1 < bestScore {
                bestScore = distance + alignment
                best = (offset, distance)
            }
        }
        return best
    }

    private static func roundaboutCurve(in points: [MKMapPoint], clockwise: Bool?) -> ClosedRange<Double>? {
        // MapKit can announce a roundabout on the approach. Look for a sustained
        // bend in that step so the cue stays visible through the roundabout.
        let spacing = 5.0
        let points = Array(RouteJunctionStep.sampled(points, spacing: spacing).prefix(65))
        guard points.count >= 5 else { return nil }
        var curves: [Curve] = []
        for index in 1..<(points.count - 1) {
            let incoming = RouteJunctionStep.bearing(from: points[index - 1], to: points[index])
            let outgoing = RouteJunctionStep.bearing(from: points[index], to: points[index + 1])
            let turn = RouteJunctionStep.wrapped(outgoing - incoming)
            guard (5...120).contains(abs(turn)) else { continue }
            if let last = curves.indices.last, index - curves[last].end <= 3, curves[last].turn.sign == turn.sign {
                curves[last].end = index
                curves[last].turn += turn
                curves[last].samples += 1
            } else {
                curves.append(.init(start: index, end: index, turn: turn, samples: 1))
            }
        }
        guard let curve = curves.first(where: { curve in
            curve.samples >= 3 && abs(curve.turn) >= 45 && (clockwise.map { $0 == (curve.turn > 0) } ?? true)
        }) else { return nil }
        return (Double(curve.start - 1) * spacing)...(Double(curve.end + 1) * spacing)
    }

}

enum RouteGuidancePlacement {
    static let gap: CGFloat = 10
    static let twoStepFooterReduction: CGFloat = 10

    static func phoneLandscape(in bounds: CGRect, below header: CGFloat, address: CGRect, preview: CGRect,
                               mapVisible: Bool, leadingInset: CGFloat, expandedAddressWidth: CGFloat,
                               centerX: CGFloat, extraTopSpacing: CGFloat = 0,
                               alignWithAddressWithin window: CGRect? = nil,
                               keepsPreviewCentered: Bool = false) -> (capsule: CGRect?, preview: CGRect) {
        let width = min(expandedAddressWidth, bounds.width / 2)
        let rightColumnX = bounds.maxX - 16 - width
        let targetX = mapVisible ? rightColumnX : centerX - width / 2
        let x: CGFloat
        if let window {
            // The expanded address can slide beyond the default map column.
            x = max(bounds.minX + 16, min(address.midX - width / 2, window.maxX - 16 - width))
        } else {
            x = max(bounds.minX + 16, min(targetX, rightColumnX))
        }
        let safeTop = bounds.minY + 6
        let overlapsAddress = address.minX < x + width + gap && address.maxX > x - gap
        let bottom = min(bounds.maxY - gap, overlapsAddress ? address.minY - gap : bounds.maxY)
        let height = min(126, bottom - safeTop)
        guard height >= 84 else { return (nil, preview) }
        let y = max(safeTop, min(header + gap + extraTopSpacing, bottom - height))
        let capsule = CGRect(x: x, y: y, width: width, height: height)
        guard mapVisible else { return (capsule, preview) }
        if keepsPreviewCentered {
            let centered = mapPreview(preview, below: capsule)
            if centered.width >= 128 { return (capsule, centered) }
        }

        let left = bounds.minX + leadingInset
        let right = capsule.minX - gap
        let availableWidth = right - left
        guard availableWidth > 0, preview.width > 0, preview.height > 0 else { return (capsule, preview) }
        let aspect = preview.width / preview.height
        let previewBottom = min(preview.maxY, address.minX < right && address.maxX > left
                                ? address.minY - gap : bounds.maxY - gap)
        let previewWidth = min(preview.width, availableWidth, max(1, previewBottom - safeTop) * aspect)
        let previewHeight = previewWidth / aspect
        let leftPreview = CGRect(x: left + (availableWidth - previewWidth) / 2, y: previewBottom - previewHeight,
                                 width: previewWidth, height: previewHeight)
        return (capsule, leftPreview)
    }

    static func frame(in bounds: CGRect, below header: CGFloat, avoiding obstacles: [CGRect],
                      compact: Bool, narrow: Bool = false, hasFollowingStep: Bool = false) -> CGRect? {
        let width: CGFloat = compact ? 354 : 394
        let minimumWidth: CGFloat = narrow ? 152 : compact ? 190 : 212
        let height: CGFloat = compact ? 112 : 184 - (hasFollowingStep ? twoStepFooterReduction : 0)
        guard bounds.width >= minimumWidth + 24 else { return nil }
        let safe = bounds.insetBy(dx: 12, dy: 0)
        let top = max(bounds.minY + 42, header + gap)
        let lastTop = min(bounds.maxY - height - gap, bounds.minY + max(125, bounds.height * (narrow ? 0.55 : 0.40)))
        let rows = ([top] + obstacles.map { $0.maxY + gap }).sorted()
        for y in rows where y >= top && y <= lastTop {
            var slots = [safe.minX...safe.maxX]
            for obstacle in obstacles where y < obstacle.maxY + gap && y + height > obstacle.minY - gap {
                let left = obstacle.minX - gap
                let right = obstacle.maxX + gap
                slots = slots.flatMap { slot -> [ClosedRange<CGFloat>] in
                    if left >= slot.upperBound || right <= slot.lowerBound { return [slot] }
                    var remaining: [ClosedRange<CGFloat>] = []
                    if left > slot.lowerBound { remaining.append(slot.lowerBound...left) }
                    if right < slot.upperBound { remaining.append(right...slot.upperBound) }
                    return remaining
                }
            }
            let candidates = slots.compactMap { slot -> CGRect? in
                let available = min(width, slot.upperBound - slot.lowerBound)
                guard available >= minimumWidth else { return nil }
                let x = max(slot.lowerBound, min(bounds.midX - available / 2, slot.upperBound - available))
                return CGRect(x: x, y: y, width: available, height: height)
            }
            if let centered = candidates.min(by: { abs($0.midX - bounds.midX) < abs($1.midX - bounds.midX) }) {
                return centered
            }
        }
        return nil
    }

    static func mapPreview(_ preview: CGRect, below guidance: CGRect) -> CGRect {
        guard preview.intersects(guidance.insetBy(dx: -gap, dy: -gap)) else { return preview }
        let height = max(1, min(preview.height, preview.maxY - guidance.maxY - gap))
        let width = preview.width * height / max(1, preview.height)
        return CGRect(x: preview.midX - width / 2, y: preview.maxY - height, width: width, height: height)
    }
}
