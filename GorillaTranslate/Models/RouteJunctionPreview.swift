import MapKit

struct RouteJunctionStep: Identifiable {
    enum Symbol {
        case start, arrive, straight, left, right, slightLeft, slightRight
        case forkLeft, forkRight, mergeLeft, mergeRight, exitLeft, exitRight, unknown
        case uTurn(left: Bool)
        case roundabout(exit: Int?, layout: RoundaboutLayout?, clockwise: Bool?)
    }

    struct RoundaboutLayout {
        struct Arm {
            // Angles relative to the incoming road. Zero points up the diagram.
            let connection: Double
            let outward: Double
            var canExit = true
        }

        let arms: [Arm]
        let entrance: Int
        let departure: Int
        let clockwise: Bool
        var twoLanes = false
        var oppositeEntranceLane: Int? = nil
        var entrySite: MKMapPoint? = nil
        var exitSite: MKMapPoint? = nil

        var alternativeExits: [Int] {
            arms.indices.filter { arms[$0].canExit && $0 != entrance && $0 != departure && $0 != oppositeEntranceLane }
        }
    }

    let id: Int
    let instruction: String
    let distance: CLLocationDistance?
    let symbol: Symbol
    let branches: [Double]
    let site: MKMapPoint?
    let approach: [MKMapPoint]
    let departure: [MKMapPoint]
    let following: [MKMapPoint]
    let signedExit: String?
    private let bilingualRoadNames: [String: MapDisplayLanguage.BilingualName]

    // TD Route 9 diagram and Road Centreline, Tolo Highway southbound divergence.
    private static let toloExit3A = MKMapPoint(CLLocationCoordinate2D(latitude: 22.4128755, longitude: 114.2127569))

    var highwayExit: String? {
        if let signedExit { return signedExit }
        if case .roundabout = symbol { return nil }
        if let marker = instruction.range(of: #"(?:第\s*)?([0-9]{1,3}[A-Z]?)\s*(?:號|号)?\s*出口|出口\s*([0-9]{1,3}[A-Z]?)(?![0-9A-Z])"#,
                                          options: [.regularExpression, .caseInsensitive]),
           let code = instruction[marker].range(of: #"[0-9]{1,3}[A-Z]?"#, options: [.regularExpression, .caseInsensitive]) {
            return instruction[code].uppercased()
        }
        let prefix = #"^(?:(?:take|use)\s+(?:the\s+)?)?exit\s+"#
        guard let marker = instruction.range(of: prefix, options: [.regularExpression, .caseInsensitive]),
              let number = instruction[marker.upperBound...].range(of: #"^\d{1,3}[A-Z]?\b"#,
                                                                  options: [.regularExpression, .caseInsensitive]) else { return nil }
        return instruction[number].uppercased()
    }

    var displayInstruction: String {
        roadName() ?? maneuverTitle()
    }

    var isHighwayExit: Bool {
        switch symbol {
        case .start, .arrive, .roundabout, .uTurn: false
        case .exitLeft, .exitRight: true
        default: highwayExit != nil
        }
    }

    func spokenNames(language: String) -> (road: String?, direction: String?) {
        let names = roadName(language: language)?.components(separatedBy: " · ") ?? []
        if signedExit == "3A" { return (names.first, names.dropFirst().first) }

        guard let sourceDirection = providerSignpostedDirection else { return (names.first, nil) }
        let sourceRoad = providerRoadName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let namesOnlyDirection = sourceRoad == sourceDirection ||
            (sourceRoad?.hasSuffix(sourceDirection) == true &&
             sourceRoad?.range(of: #"^(?:前往|通往|往|朝向)"#, options: .regularExpression) != nil)
        let road = namesOnlyDirection ? nil : names.first
        let direction = MapDisplayLanguage.normalize(sourceDirection, language: language)
        guard MapDisplayLanguage.isChinese(language), !MapDisplayLanguage.containsHan(direction),
              site.map({ MapRegionJudge.isHongKongGeometric($0.coordinate) }) == true else { return (road, direction) }

        // Match every name on the sign before announcing its direction.
        let namesOnSign = sourceDirection.replacingOccurrences(of: #"(?i)\s+and\s+|\s*/\s*"#,
                                                                with: ",", options: .regularExpression)
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let localized = namesOnSign.compactMap { MapDisplayLanguage.hongKongPlaceName($0, language: language) }
        let destination = !localized.isEmpty && localized.count == namesOnSign.count ? localized.joined(separator: "、") : nil
        return (road, destination)
    }

    private var providerSignpostedDirection: String? {
        let patterns = [
            #"(?i)\btowards?\s+"#,
            #"(?i)\bexit\s+[0-9]{1,3}[A-Z]?\s+to\s+"#,
            #"(?:^|(?<=出口)|(?<=駛出)|(?<=驶出)|(?<=[左右][轉转])|(?<=[，,；;]))\s*(?:前往|通往|往|朝向)\s*"#
        ]
        for pattern in patterns {
            guard let marker = instruction.range(of: pattern, options: .regularExpression) else { continue }
            let direction = instruction[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !direction.isEmpty { return direction }
        }
        return nil
    }

    func roadName(language: String = LanguageManager.languageCode) -> String? {
        if signedExit == "3A" {
            return String(localized: "大老山公路 · 馬鞍山、九龍（東）", bundle: LanguageManager.bundle(for: language),
                          locale: Locale(identifier: language))
        }
        guard let name = providerRoadName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        // MapKit sometimes describes an unnamed link instead of supplying a street name.
        if name.range(of: #"(?i)^(?:(?:the|a|an)\s+)?(?:road|ramp|slip road|motorway|highway|exit)\.?$"#,
                      options: .regularExpression) != nil { return nil }
        let inHongKong = site.map { MapRegionJudge.isHongKongGeometric($0.coordinate) } == true
        if !inHongKong && bilingualRoadNames.isEmpty {
            if let site, MapRegionJudge.isMainland(site.coordinate) {
                return name.components(separatedBy: " · ").map { part in
                    let localized = MapDisplayLanguage.mainlandSearchLabel(part, language: language)
                    return localized.range(of: #"[A-Za-z]"#, options: .regularExpression) == nil
                        ? localized : MapDisplayLanguage.normalize(part, language: language)
                }.joined(separator: " · ")
            }
            return MapDisplayLanguage.normalize(name, language: language)
        }
        return name.components(separatedBy: " · ").map { part in
            let matched = bilingualRoadNames[MapDisplayLanguage.roadKey(part)]?.name(for: language)
            let bundled = inHongKong && matched == nil ? MapDisplayLanguage.hongKongRoadName(part, language: language) : nil
            return matched ?? bundled ?? MapDisplayLanguage.normalize(part, language: language)
        }.joined(separator: " · ")
    }

    fileprivate var providerRoadName: String? {
        switch symbol {
        case .start, .arrive: return nil
        default: break
        }
        let englishManeuver = #"^(?:at (?:the )?roundabout[,，]?\s+)?(?:turn|keep|merge|bear|continue|take|exit|stay|head)\b"#
        if let maneuver = instruction.range(of: englishManeuver, options: [.regularExpression, .caseInsensitive]) {
            let remainder = instruction[maneuver.upperBound...]
            let sign = remainder.range(of: #"\s+towards?\s+"#, options: [.regularExpression, .caseInsensitive])
            let roadClause = remainder[..<(sign?.lowerBound ?? remainder.endIndex)]
            if let roadPrefix = roadClause.range(of: #"\b(?:onto|on to)\s+|^\s*(?:straight\s+)?on\s+(?!the\s+(?:left|right)\b)"#,
                                                 options: [.regularExpression, .caseInsensitive]) {
                let road = String(roadClause[roadPrefix.upperBound...])
                if let sign, highwayExit != nil || instruction.range(of: #"\bmerge\b"#,
                                                                     options: [.regularExpression, .caseInsensitive]) != nil {
                    return "\(road) · \(remainder[sign.upperBound...])"
                }
                return road
            }
            if let sign {
                return String(remainder[sign.upperBound...])
            }
            if let direction = remainder.range(of: #"\bto\s+(?!(?:turn|merge|continue|stay|keep|exit)\b)"#,
                                                options: [.regularExpression, .caseInsensitive]) {
                return String(remainder[direction.upperBound...])
            }
        }
        let chineseRoadSuffix = #"(?<=駛入|驶入|進入|进入|轉入|转入|匯入|汇入|併入|并入)\s*[^，,。；;]+[。.]?$"#
        if let match = instruction.range(of: chineseRoadSuffix, options: .regularExpression) {
            let road = instruction[match].trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            if !road.isEmpty { return road }
        }
        let chineseRoadPrefix = #"^(?:在(?:迴旋處|回旋處|環島|环岛|圓環|圆环)[，,、]?\s*)?(?:從第[^，,。]{1,8}出口|从第[^，,。]{1,8}出口|取第[^，,。]{1,8}出口|(?:稍?向|靠|往)?[左右](?:轉彎|转弯|轉|转)?|繼續直行|继续直行|直行)[，,、]?\s*(?:駛入|驶入|進入|进入|轉入|转入|匯入|汇入|併入|并入|到|上)?\s*"#
        if let prefix = instruction.range(of: chineseRoadPrefix, options: .regularExpression) {
            let road = instruction[prefix.upperBound...]
            // Standalone directions and distance-only instructions carry no road name.
            if road.range(of: #"^[\p{L}0-9].*(?:路|街|道|徑|径|巷|公路|大道|隧道|大橋|大桥|快速公路|出口)"#,
                          options: .regularExpression) != nil {
                return String(road)
            }
        }
        return nil
    }

    func maneuverTitle(language: String = LanguageManager.languageCode) -> String {
        let key: String.LocalizationValue = switch symbol {
        case .start: "出發"
        case .arrive: "到達目的地"
        case .straight: "直行"
        case .unknown: "沿路線行駛"
        case .left: "向左轉"
        case .right: "向右轉"
        case .slightLeft: "稍向左轉"
        case .slightRight: "稍向右轉"
        case .forkLeft: "分岔靠左"
        case .forkRight: "分岔靠右"
        case .mergeLeft: "向左匯入"
        case .mergeRight: "向右匯入"
        case .exitLeft: "左側出口"
        case .exitRight: "右側出口"
        case .uTurn: "掉頭"
        case .roundabout: "迴旋處"
        }
        return String(localized: key, bundle: LanguageManager.bundle(for: language), locale: Locale(identifier: language))
    }

    init(id: Int, instruction: String, distance: CLLocationDistance?, symbol: Symbol,
         branches: [Double] = [], site: MKMapPoint? = nil,
         approach: [MKMapPoint] = [], departure: [MKMapPoint] = [], following: [MKMapPoint] = [],
         signedExit: String? = nil, bilingualRoadNames: [String: MapDisplayLanguage.BilingualName] = [:]) {
        self.id = id
        self.instruction = instruction
        self.distance = distance
        self.symbol = symbol
        self.branches = branches
        self.site = site
        self.approach = approach
        self.departure = departure
        self.following = following
        self.signedExit = signedExit
        self.bilingualRoadNames = bilingualRoadNames
    }

    static func make(from route: MKRoute) -> [Self] {
        let steps = route.steps
        let paths = steps.map { step in
            (0..<step.polyline.pointCount).map { step.polyline.points()[$0] }
        }
        var result = [Self(id: 0, instruction: String(localized: "出發"), distance: nil, symbol: .start)]
        for (index, step) in steps.enumerated() {
            let instruction = step.instructions.trimmingCharacters(in: .whitespacesAndNewlines)
            let incoming = index > 0 ? Array(paths[index - 1].reversed()) : []
            let approach = Array(nearby(incoming, limit: 155).reversed())
            let site = paths[index].first ?? approach.last
            let mainland = site.map { MapRegionJudge.isMainland($0.coordinate) } ?? false
            let symbol = classify(instruction, approach: approach, departure: paths[index], mainland: mainland)
            if !instruction.isEmpty {
                let departure: [MKMapPoint]
                let following: [MKMapPoint]
                if case .roundabout = symbol {
                    departure = nearby(paths[index], limit: 4000)
                    following = index + 1 < paths.count ? nearby(paths[index + 1], limit: 100) : []
                } else {
                    departure = nearby(paths[index], limit: 70)
                    following = []
                }
                // The distance covers the segment governed by this instruction.
                var maneuver = Self(id: index + 1, instruction: instruction, distance: step.distance,
                                    symbol: symbol, site: site,
                                    approach: approach, departure: departure, following: following)
                if maneuver.highwayExit == "7", Self.usesToloExit3A(approach: approach, departure: paths[index]) {
                    // MapKit can describe the Route 2 exit for the parallel ramp to the same road.
                    // Keep the signed Route 9 exit, at the actual Tolo Highway divergence.
                    if result.last?.highwayExit == "3A" { result.removeLast() }
                    maneuver = Self(id: maneuver.id, instruction: instruction, distance: step.distance,
                                    symbol: .exitLeft, site: Self.toloExit3A, approach: approach,
                                    departure: departure, following: following, signedExit: "3A")
                }
                result.append(maneuver)
            }
        }
        if case .arrive = result.last?.symbol {} else {
            result.append(Self(id: steps.count + 1, instruction: String(localized: "到達目的地"),
                               distance: nil, symbol: .arrive))
        }
        return result
    }

    private static func usesToloExit3A(approach: [MKMapPoint], departure: [MKMapPoint]) -> Bool {
        let upstream = MKMapPoint(CLLocationCoordinate2D(latitude: 22.41405, longitude: 114.21298))
        let ramp = MKMapPoint(CLLocationCoordinate2D(latitude: 22.41155, longitude: 114.21275))
        guard let start = departure.first, start.distance(to: toloExit3A) <= 58 else { return false }
        let incoming = sampled(approach, spacing: 8)
        let outgoing = sampled(nearby(departure, limit: 250), spacing: 8)
        return incoming.contains { $0.distance(to: upstream) <= 26 }
            && outgoing.contains { $0.distance(to: ramp) <= 20 }
    }

    private static func nearby(_ points: [MKMapPoint], limit: Double) -> [MKMapPoint] {
        guard let start = points.first else { return [] }
        var selected = [start]
        var length = 0.0
        for point in points.dropFirst() {
            guard let previous = selected.last else { break }
            let distance = previous.distance(to: point)
            if length + distance > limit, distance > 0 {
                let fraction = (limit - length) / distance
                selected.append(MKMapPoint(x: previous.x + (point.x - previous.x) * fraction,
                                           y: previous.y + (point.y - previous.y) * fraction))
                break
            }
            selected.append(point)
            length += distance
        }
        return selected
    }

    static func sampled(_ points: [MKMapPoint], spacing: Double) -> [MKMapPoint] {
        guard let first = points.first else { return [] }
        var result = [first]
        var remaining = spacing
        for (a, b) in zip(points, points.dropFirst()) {
            let distance = a.distance(to: b)
            while remaining < distance {
                let fraction = remaining / distance
                result.append(MKMapPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction))
                remaining += spacing
            }
            remaining -= distance
        }
        if let last = points.last, last.distance(to: result[result.count - 1]) > 0.5 { result.append(last) }
        return result
    }

    static func bearing(from: MKMapPoint, to: MKMapPoint) -> Double {
        atan2(to.x - from.x, from.y - to.y) * 180 / .pi
    }

    static func wrapped(_ degrees: Double) -> Double {
        ((degrees + 180).truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360) - 180
    }

    fileprivate var approachBearing: Double? {
        guard let end = approach.last,
              let upstream = approach.reversed().first(where: { $0.distance(to: end) >= 10 }) else { return nil }
        return Self.bearing(from: upstream, to: end)
    }

    static func classify(_ instruction: String, approach: [MKMapPoint], departure: [MKMapPoint], mainland: Bool) -> Symbol {
        let text = instruction.lowercased()
        func has(_ phrases: [String]) -> Bool { phrases.contains { text.contains($0) } }
        if has(["arrive", "destination is", "目的地を", "到達目的地", "到达目的地", "抵達目的地", "抵达目的地"]) {
            return .arrive
        }
        if has(["roundabout", "迴旋處", "回旋處", "环岛", "環島", "環形交叉", "环形交叉", "圓環",
                "圆环", "ロータリー", "ラウンドアバウト", "회전교차로", "rond-point", "kreisel",
                "kreisverkehr", "rotonda", "rotatória", "rotonde", "rondo", "кругов", "วงเวียน",
                "bùng binh", "bulatan"]) {
            return .roundabout(exit: exitOrdinal(text), layout: nil, clockwise: !mainland)
        }
        if has(["u-turn", "u turn", "掉頭", "掉头", "迴轉", "回转", "调头", "調頭", "uターン"]) {
            let explicitSide = text.range(of: #"[左右](?:轉|转)?(?:掉[頭头]|調頭|调头|迴轉|回转)"#, options: .regularExpression)
            return .uTurn(left: explicitSide.map { text[$0].first == "左" } ?? mainland)
        }
        if text.range(of: #"^turn\s+left\b|^(?:向|往)?左(?:轉|转)"#, options: .regularExpression) != nil { return .left }
        if text.range(of: #"^turn\s+right\b|^(?:向|往)?右(?:轉|转)"#, options: .regularExpression) != nil { return .right }

        let incoming = nearby(Array(approach.reversed()), limit: 28)
        let outbound = nearby(departure, limit: 28)
        let turn: Double? = if let a = incoming.last, let b = incoming.first, a.distance(to: b) >= 4,
                               let c = outbound.first, let d = outbound.last, c.distance(to: d) >= 4 {
            wrapped(bearing(from: c, to: d) - bearing(from: a, to: b))
        } else { nil }
        let left = has(["left", "左", "gauche", "links"])
        let right = has(["right", "右", "droite", "rechts"])
        let direction = left == right ? turn.map { $0 < 0 } : left
        if let direction {
            if has(["merge", "匯入", "并入", "併入", "合流"]) { return direction ? .mergeLeft : .mergeRight }
            if has(["keep ", "fork", "靠左", "靠右", "分岔", "分叉", "岔路"]) { return direction ? .forkLeft : .forkRight }
            if has(["off-ramp", "take exit", "take the exit", "exit onto", "出口", "駛離", "驶出"]) {
                return direction ? .exitLeft : .exitRight
            }
            if has(["slight", "bear ", "稍向", "偏左", "偏右"]) { return direction ? .slightLeft : .slightRight }
        }
        if has(["continue straight", "go straight", "直行", "直走"]) { return .straight }
        if let turn {
            switch abs(turn) {
            case ..<23: return left != right ? (left ? .slightLeft : .slightRight) : .straight
            case ..<58: return turn < 0 ? .slightLeft : .slightRight
            case 155...: return left != right ? (left ? .left : .right) : .uTurn(left: mainland)
            default: return (direction ?? (turn < 0)) ? .left : .right
            }
        }
        if left != right { return left ? .left : .right }
        return .unknown
    }

    private static func exitOrdinal(_ text: String) -> Int? {
        let words = ["first", "second", "third", "fourth", "fifth",
                     "sixth", "seventh", "eighth", "ninth", "tenth"]
        if let index = words.firstIndex(where: { text.contains("\($0) exit") }) { return index + 1 }
        if let range = text.range(of: #"\b\d{1,2}(?:st|nd|rd|th)?\s+exit\b|第\s*\d{1,2}\s*(?:個|个)?\s*出口"#,
                                  options: .regularExpression),
           let digits = text[range].range(of: #"\d{1,2}"#, options: .regularExpression) {
            return Int(text[digits])
        }
        let numerals = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
        if let index = numerals.firstIndex(where: { text.contains("第\($0)個出口") ||
            text.contains("第\($0)个出口") || text.contains("第\($0)出口") }) { return index + 1 }
        return nil
    }

    fileprivate func replacing(symbol: Symbol, branches: [Double] = [],
                               roadNames: [String: MapDisplayLanguage.BilingualName] = [:]) -> Self {
        Self(id: id, instruction: instruction, distance: distance, symbol: symbol, branches: branches,
             site: site, approach: approach, departure: departure, following: following,
             signedExit: signedExit, bilingualRoadNames: roadNames)
    }
}

struct RouteJunctionRoads {
    private struct Road {
        let id: Int
        let points: [MKMapPoint]
        let oneWay: Bool
        let elevation: Int
        let streetCode: Int?
    }

    private struct Circle {
        let center: MKMapPoint
        let segmentIDs: Set<Int>
        let type: Int
    }

    private struct Arm {
        let node: MKMapPoint
        let outer: MKMapPoint
        let canEnter: Bool
        let canLeave: Bool
        let streetCode: Int?
    }

    private struct FeatureCollection: Decodable {
        let features: [Feature]
    }

    private struct Feature: Decodable {
        struct Geometry: Decodable {
            let point: [Double]?
            let lines: [[[Double]]]

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                switch try container.decode(String.self, forKey: .type) {
                case "Point":
                    point = try container.decode([Double].self, forKey: .coordinates)
                    lines = []
                case "LineString":
                    point = nil
                    lines = [try container.decode([[Double]].self, forKey: .coordinates)]
                case "MultiLineString":
                    point = nil
                    lines = try container.decode([[[Double]]].self, forKey: .coordinates)
                default:
                    point = nil
                    lines = []
                }
            }

            private enum CodingKeys: String, CodingKey { case type, coordinates }
        }

        let geometry: Geometry?
        struct Property: Decodable {
            let number: Int?
            let text: String?

            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                number = try? value.decode(Int.self)
                text = try? value.decode(String.self)
            }
        }

        let properties: [String: Property]

        func property(_ key: String) -> Int? { properties[key]?.number }

        var streetName: MapDisplayLanguage.BilingualName? {
            guard let english = properties["STREET_ENAME"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let chinese = properties["STREET_CNAME"]?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !MapDisplayLanguage.roadKey(english).isEmpty, !MapDisplayLanguage.roadKey(chinese).isEmpty else { return nil }
            return .init(english: english.capitalized, chinese: chinese)
        }
    }

    private let circles: [Circle]
    private let roads: [Road]
    private let roadNames: [String: MapDisplayLanguage.BilingualName]

    static func covers(_ point: MKMapPoint) -> Bool {
        let coordinate = point.coordinate
        return (22.135...22.565).contains(coordinate.latitude) &&
            (113.825...114.5).contains(coordinate.longitude) && !MapRegionJudge.isMainland(coordinate)
    }

    static func load(near steps: [RouteJunctionStep]) async throws -> Self? {
        let samples = steps.flatMap { step -> [MKMapPoint] in
            switch step.symbol {
            case .start, .arrive, .unknown, .uTurn: return []
            case .roundabout:
                // MapKit can describe the next roundabout before reaching it.
                return RouteJunctionStep.sampled(step.departure, spacing: 125)
            default:
                return step.site.map { [$0] } ?? []
            }
        }
        // Both screens request the same coarse neighborhoods around the route's junctions.
        var seen: Set<String> = []
        let points = samples.filter(covers).compactMap { point -> MKMapPoint? in
            let lat = (point.coordinate.latitude * 1000).rounded()
            let lon = (point.coordinate.longitude * 1000).rounded()
            guard seen.insert("\(lat),\(lon)").inserted else { return nil }
            return MKMapPoint(.init(latitude: lat / 1000, longitude: lon / 1000))
        }
        return try await load(aroundJunctions: points)
    }

    private static func load(aroundJunctions points: [MKMapPoint]) async throws -> Self? {
        guard !points.isEmpty else { return nil }
        var circleFeatures: [Feature] = []
        var roadFeatures: [Feature] = []
        for start in stride(from: 0, to: points.count, by: 48) {
            try Task.checkCancellation()
            let batch = Array(points[start..<min(start + 48, points.count)])
            async let circles = query(layer: 4, near: batch, distance: 150,
                                      fields: "R_ABOUT_TYPE," + (1...10).map { "RD_ID_\($0)" }.joined(separator: ","))
            async let roads = query(layer: 10, near: batch, distance: 210,
                                    fields: "ROUTE_ID,TRAVEL_DIRECTION,ELEVATION,ST_CODE,STREET_ENAME,STREET_CNAME")
            let (circleBatch, roadBatch) = try await (circles, roads)
            circleFeatures += circleBatch
            roadFeatures += roadBatch
        }
        var candidates: [String: Set<MapDisplayLanguage.BilingualName>] = [:]
        for name in roadFeatures.compactMap(\.streetName) {
            candidates[MapDisplayLanguage.roadKey(name.english), default: []].insert(name)
            candidates[MapDisplayLanguage.roadKey(name.chinese), default: []].insert(name)
        }
        let roadNames = candidates.compactMapValues { $0.count == 1 ? $0.first : nil }
        return Self(circles: circleFeatures.compactMap { feature in
            guard let raw = feature.geometry?.point, let center = mapPoint(raw) else { return nil }
            let ids = Set((1...10).compactMap { feature.property("RD_ID_\($0)") })
            guard !ids.isEmpty else { return nil }
            return Circle(center: center, segmentIDs: ids, type: feature.property("R_ABOUT_TYPE") ?? 0)
        }, roads: roadFeatures.flatMap { feature -> [Road] in
            guard let id = feature.property("ROUTE_ID") else { return [] }
            let elevation = feature.property("ELEVATION") ?? 0
            return (feature.geometry?.lines ?? []).compactMap { line in
                let points = line.compactMap(mapPoint)
                guard points.count >= 2 else { return nil }
                return Road(id: id, points: points, oneWay: feature.property("TRAVEL_DIRECTION") == 3,
                            elevation: elevation, streetCode: feature.property("ST_CODE"))
            }
        }, roadNames: roadNames)
    }

    private static func mapPoint(_ coordinate: [Double]) -> MKMapPoint? {
        guard coordinate.count >= 2 else { return nil }
        let point = CLLocationCoordinate2D(latitude: coordinate[1], longitude: coordinate[0])
        return CLLocationCoordinate2DIsValid(point) ? MKMapPoint(point) : nil
    }

    private static func query(layer: Int, near points: [MKMapPoint], distance: Int, fields: String) async throws -> [Feature] {
        let coordinates = points.map { [ $0.coordinate.longitude, $0.coordinate.latitude ] }
        let geometry = try JSONEncoder().encode(Multipoint(points: coordinates))
        var url = URLComponents()
        url.scheme = "https"
        url.host = "portal.csdi.gov.hk"
        url.path = "/server/rest/services/common/td_rcd_1638949160594_2844/FeatureServer/\(layer)/query"
        url.queryItems = [
            URLQueryItem(name: "where", value: "1=1"),
            URLQueryItem(name: "geometry", value: String(decoding: geometry, as: UTF8.self)),
            URLQueryItem(name: "geometryType", value: "esriGeometryMultipoint"),
            URLQueryItem(name: "inSR", value: "4326"), URLQueryItem(name: "outSR", value: "4326"),
            URLQueryItem(name: "distance", value: String(distance)),
            URLQueryItem(name: "units", value: "esriSRUnit_Meter"),
            URLQueryItem(name: "outFields", value: fields), URLQueryItem(name: "f", value: "geojson")
        ]
        guard let address = url.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: address, timeoutInterval: 12))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(FeatureCollection.self, from: data).features
    }

    private struct Multipoint: Encodable { let points: [[Double]] }

    func annotate(_ step: RouteJunctionStep) -> RouteJunctionStep {
        guard let site = step.site, Self.covers(site) else { return step }
        var matchedNames: [String: MapDisplayLanguage.BilingualName] = [:]
        for part in step.providerRoadName?.components(separatedBy: " · ") ?? [] {
            let key = MapDisplayLanguage.roadKey(part)
            matchedNames[key] = roadNames[key]
        }
        switch step.symbol {
        case let .roundabout(exit, _, _):
            let layout = roundabout(for: step)
            let symbol = layout.map { RouteJunctionStep.Symbol.roundabout(exit: exit, layout: $0, clockwise: true) }
                ?? step.symbol
            return step.replacing(symbol: symbol, roadNames: matchedNames)
        case .start, .arrive, .unknown, .uTurn:
            return step.replacing(symbol: step.symbol, branches: step.branches, roadNames: matchedNames)
        default:
            return step.replacing(symbol: step.symbol, branches: sideBranches(at: site, for: step), roadNames: matchedNames)
        }
    }

    private func roundabout(for step: RouteJunctionStep) -> RouteJunctionStep.RoundaboutLayout? {
        let departure = RouteJunctionStep.sampled(step.departure, spacing: 4)
        let candidates = circles.compactMap { circle -> (circle: Circle, ring: [Road], score: Int)? in
            guard [1, 2].contains(circle.type),
                  departure.contains(where: { $0.distance(to: circle.center) < 55 }) else { return nil }
            let ring = roads.filter { circle.segmentIDs.contains($0.id) }
            let score = departure.filter { point in
                ring.contains { road in
                    zip(road.points, road.points.dropFirst()).contains { a, b in
                        distanceFromSegment(point, a, b) < 6
                    }
                }
            }.count
            guard score >= 3 else { return nil }
            return (circle, ring, score)
        }.sorted { $0.score > $1.score }
        for candidate in candidates {
            if let layout = roundabout(candidate.circle, ring: candidate.ring, for: step) { return layout }
        }
        return nil
    }

    private func roundabout(_ circle: Circle, ring: [Road],
                            for step: RouteJunctionStep) -> RouteJunctionStep.RoundaboutLayout? {
        let ringNodes = ring.flatMap { [$0.points[0], $0.points[$0.points.count - 1]] }
        guard ringNodes.count >= 4 else { return nil }
        let radius = ringNodes.map { $0.distance(to: circle.center) }.sorted()[ringNodes.count / 2]
        let arms = incidentArms(nodes: ringNodes, excluding: circle.segmentIDs, elevation: ring.first?.elevation)
        guard (2...12).contains(arms.count) else { return nil }
        let route = RouteJunctionStep.sampled(step.approach + step.departure + step.following, spacing: 4)
        let inside = route.indices.filter { route[$0].distance(to: circle.center) <= radius + 6 }
        guard let first = inside.first, let last = inside.last, first < last,
              !route[first...last].contains(where: { $0.distance(to: circle.center) > radius + 14 }),
              let entrance = matchingArm(arms, in: Array(route.prefix(first + 1)), entering: true,
                                         center: circle.center, radius: radius),
              let exit = matchingArm(arms, in: Array(route.suffix(from: last)), entering: false,
                                     center: circle.center, radius: radius),
              entrance != exit else { return nil }
        let input = RouteJunctionStep.bearing(from: arms[entrance].outer, to: arms[entrance].node)
        let bearings = arms.map { arm in
            RouteJunctionStep.RoundaboutLayout.Arm(
                connection: RouteJunctionStep.wrapped(RouteJunctionStep.bearing(from: circle.center, to: arm.node) - input),
                outward: RouteJunctionStep.wrapped(RouteJunctionStep.bearing(from: arm.node, to: arm.outer) - input),
                canExit: arm.canLeave
            )
        }
        let approach = arms[entrance]
        var oppositeEntranceLane: Int?
        // Join the two carriageways of one approach in the diagram when the match is unambiguous.
        if !approach.canLeave, let streetCode = approach.streetCode, streetCode > 0 {
            let candidates = arms.indices.filter { index in
                let arm = arms[index]
                return arm.canLeave && !arm.canEnter && arm.streetCode == streetCode &&
                    abs(RouteJunctionStep.wrapped(bearings[index].outward - bearings[entrance].outward)) <= 45 &&
                    abs(RouteJunctionStep.wrapped(bearings[index].connection - bearings[entrance].connection)) <= 65
            }
            if candidates.count == 1 { oppositeEntranceLane = candidates.first }
        }
        return .init(arms: bearings, entrance: entrance, departure: exit, clockwise: true,
                     oppositeEntranceLane: oppositeEntranceLane, entrySite: approach.node, exitSite: arms[exit].node)
    }

    private func matchingArm(_ arms: [Arm], in route: [MKMapPoint], entering: Bool,
                             center: MKMapPoint, radius: Double) -> Int? {
        guard route.count >= 2 else { return nil }
        let proximity = entering ? Array(route.reversed()) : route
        let samples = Array(proximity.lazy.filter {
            let distance = $0.distance(to: center)
            return (radius + 3...radius + 105).contains(distance)
        }.prefix(9))
        guard samples.count >= 3 else { return nil }
        let candidates = arms.indices.compactMap { index -> (Int, Double)? in
            let arm = arms[index]
            guard entering ? arm.canEnter : arm.canLeave else { return nil }
            let distances = samples.prefix(6).map { distanceFromSegment($0, arm.node, arm.outer) }
            let score = distances.reduce(0, +) / Double(distances.count)
            guard score < 11 else { return nil }
            return (index, score)
        }.sorted { $0.1 < $1.1 }
        guard let match = candidates.first, candidates.dropFirst().first.map({ $0.1 - match.1 >= 2 }) ?? true else {
            return nil
        }
        return match.0
    }

    private func sideBranches(at site: MKMapPoint, for step: RouteJunctionStep) -> [Double] {
        guard let incoming = step.approachBearing,
              let origin = step.departure.first,
              let ahead = step.departure.first(where: { $0.distance(to: origin) >= 12 }) else { return [] }
        let outgoing = RouteJunctionStep.bearing(from: origin, to: ahead)
        let nearbyNodes = roads.flatMap { road in [road.points[0], road.points[road.points.count - 1]] }
        guard let junction = nearbyNodes.min(by: { $0.distance(to: site) < $1.distance(to: site) }),
              junction.distance(to: site) <= 9 else { return [] }
        let arms = incidentArms(nodes: [junction], excluding: [], elevation: nil)
        let directions = arms.map { RouteJunctionStep.bearing(from: $0.node, to: $0.outer) }
        let matches = directions.contains { abs(RouteJunctionStep.wrapped($0 - incoming - 180)) < 26 }
            && directions.contains { abs(RouteJunctionStep.wrapped($0 - outgoing)) < 26 }
        guard matches else { return [] }
        return directions.filter {
            abs(RouteJunctionStep.wrapped($0 - incoming - 180)) >= 26 &&
                abs(RouteJunctionStep.wrapped($0 - outgoing)) >= 26
        }.map { RouteJunctionStep.wrapped($0 - incoming) }
    }

    private func incidentArms(nodes: [MKMapPoint], excluding: Set<Int>, elevation: Int?) -> [Arm] {
        var result: [Arm] = []
        for road in roads where !excluding.contains(road.id) && (elevation == nil || road.elevation == elevation) {
            let ends = [road.points[0], road.points[road.points.count - 1]]
            for (end, node) in ends.enumerated() where nodes.contains(where: { $0.distance(to: node) <= 2.5 }) {
                let points = end == 0 ? road.points : Array(road.points.reversed())
                let outer = RouteJunctionStep.sampled(points, spacing: 32).dropFirst().first
                guard let outer, outer.distance(to: node) >= 4 else { continue }
                if result.contains(where: { $0.node.distance(to: node) < 2.5 && $0.outer.distance(to: outer) < 4 }) { continue }
                result.append(Arm(node: node, outer: outer, canEnter: !road.oneWay || end == 1,
                                  canLeave: !road.oneWay || end == 0, streetCode: road.streetCode))
            }
        }
        return result
    }

    private func distanceFromSegment(_ point: MKMapPoint, _ a: MKMapPoint, _ b: MKMapPoint) -> Double {
        let x = b.x - a.x, y = b.y - a.y
        let denominator = x * x + y * y
        guard denominator > 0 else { return point.distance(to: a) }
        let fraction = min(1, max(0, ((point.x - a.x) * x + (point.y - a.y) * y) / denominator))
        return point.distance(to: MKMapPoint(x: a.x + fraction * x, y: a.y + fraction * y))
    }
}
