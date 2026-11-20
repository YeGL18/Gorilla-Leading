import Foundation
import CoreLocation
import Combine
import UIKit

// MARK: - TimeSlot (4個 time bucket)
enum TripTimeSlot: Int, Codable, Hashable, CaseIterable, CustomStringConvertible {
    case morning     // 06-11
    case noon        // 11-14
    case afternoon   // 14-18
    case evening     // 18-22
    case lateNight   // 22-06

    var description: String {
        switch self {
        case .morning: return "朝早"
        case .noon: return "午間"
        case .afternoon: return "下午"
        case .evening: return "黃昏"
        case .lateNight: return "深夜"
        }
    }

    init(date: Date) {
        let cal = Calendar.current
        let h = cal.component(.hour, from: date)
        switch h {
        case 6..<11: self = .morning
        case 11..<14: self = .noon
        case 14..<18: self = .afternoon
        case 18..<22: self = .evening
        default: self = .lateNight
        }
    }
}

// MARK: - PlaceKind (named lot vs unnamed cluster)
enum PlaceKind: Int, Codable, Hashable {
    case namedLot   // 用戶改過名嘅停車場（最可靠）
    case addressCluster // 冇命名但 address + latlng 200m cluster
}

// MARK: - PlaceInfo (canonical 地點單位：named lot 優先)
struct PlaceInfo: Codable, Hashable, Identifiable, CustomStringConvertible {
    let key: String       // namedLot: "lot:\(lotID)"；addressCluster: "addr:\(lat4):\(lng4):\(streetPrefix)"
    var kind: PlaceKind
    var displayName: String    // named lot → lot name；addressCluster → address first line
    let latitude: Double
    let longitude: Double
    var lotID: UUID?      // named lot 先有
    var updatedAt: Date
    var nameSetByUser: Bool? = nil

    var id: String { key }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        CLLocation(latitude: latitude, longitude: longitude).distance(from:
            CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) <= 180
    }

    func isSameLocation(as other: PlaceInfo) -> Bool {
        key == other.key || (lotID != nil && lotID == other.lotID) || contains(other.coordinate)
    }

    var description: String {
        let prefix = kind == .namedLot ? "[Lot] " : "[Addr] "
        return "\(prefix)\(displayName)"
    }
}

// MARK: - TripPatternKey (from → weekday → timeSlot)
struct TripPatternKey: Codable, Hashable {
    let fromKey: String?       // 第一次出發冇 from place，nil
    let weekday: Int            // 1=Sun ... 7=Sat (Calendar.component(.weekday))
    let timeSlot: TripTimeSlot
    let twoGramFromFromKey: String? // 2-gram: 上上一個 place key，處理 multi-stop 路線
}

// MARK: - TripNextCandidate (counter + weight)
struct TripDepartureSample: Codable, Hashable {
    let arrivalID: UUID
    let departureMinute: Int
    let earlierDepartureMinute: Int?
    let earlierOriginKey: String?

    init(arrivalID: UUID, departure: Date, earlierDeparture: Date?, earlierOriginKey: String?) {
        self.arrivalID = arrivalID
        departureMinute = Self.minuteOfWeek(departure)
        earlierDepartureMinute = earlierDeparture.map(Self.minuteOfWeek)
        self.earlierOriginKey = earlierOriginKey
    }

    static func minuteOfWeek(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.weekday, .hour, .minute], from: date)
        return (((parts.weekday ?? 1) - 1) * 24 + (parts.hour ?? 0)) * 60 + (parts.minute ?? 0)
    }

    static func distance(from minute: Int, to other: Int) -> Int {
        let minutesInWeek = 7 * 24 * 60
        guard (0..<minutesInWeek).contains(minute), (0..<minutesInWeek).contains(other) else {
            return minutesInWeek
        }
        let difference = abs(minute - other)
        return min(difference, minutesInWeek - difference)
    }
}

struct TripNextCandidate: Codable, Hashable {
    var toPlaceKey: String
    var hitCount: Int                // 實際真實次數
    var correctFeedbackCount: Int    // user confirm 「係」次數 (weight 1.2)
    var denyCount: Int               // user 「唔係」次數 (penalty)

    var departures: [TripDepartureSample]? = nil

    var effectiveScore: Double {
        return max(0.0,
                   Double(hitCount) * 1.0 +
                   Double(correctFeedbackCount) * 1.2 -
                   Double(denyCount) * 1.8)
    }
}

// MARK: - TripPatternRecord (儲存 pattern，俾 Settings 學習記錄 page 顯示)
struct TripPatternRecord: Codable, Hashable, Identifiable {
    var id: String { "\(key.fromKey ?? "")-\(key.weekday)-\(key.timeSlot)-\(key.twoGramFromFromKey ?? "")" }
    var key: TripPatternKey
    var candidates: [String: TripNextCandidate]
    var createdAt: Date
    var updatedAt: Date

    var totalSamples: Int { candidates.values.reduce(0) { $0 + $1.hitCount } }
    var totalEffectiveScore: Double { candidates.values.reduce(0) { $0 + $1.effectiveScore } }
    func confidence(for candidate: TripNextCandidate) -> Double {
        totalEffectiveScore > 0 ? candidate.effectiveScore / totalEffectiveScore : 0
    }
}

// MARK: - TripPredictionLevel (action decision)
enum TripPredictionAction: Equatable {
    case ignore
    case askConfirm(place: PlaceInfo, confidence: Double, totalSamples: Int, twoStepAhead: PlaceInfo?)
    case autoSwitchToast(place: PlaceInfo, confidence: Double, totalSamples: Int, twoStepAhead: PlaceInfo?)
}

// MARK: - TripPredictionResult
struct TripPredictionResult: Hashable {
    var place: PlaceInfo
    var confidence: Double          // top.score / sum(scores)
    var totalSamples: Int           // all candidates.hitCount 合計
    var twoStepAheadPlace: PlaceInfo?   // 複雜路線：再下一個大概率目的地（例如港島→屯門office→家 會預測最終家）
}

struct TripDestinationOption: Identifiable, Equatable {
    let place: PlaceInfo
    let patternKey: TripPatternKey
    var id: String { place.key }
}

// MARK: - PendingPrediction (UI 用)
struct PendingTripPrediction: Identifiable, Equatable {
    let id = UUID()
    var action: TripPredictionAction
    var predicted: PlaceInfo
    var confidence: Double
    var totalSamples: Int
    var twoStepAhead: PlaceInfo?
    var createdAt: Date
    var patternKey: TripPatternKey? = nil
    var alternatives: [TripDestinationOption] = []

    var primaryOption: TripDestinationOption? {
        patternKey.map { TripDestinationOption(place: predicted, patternKey: $0) }
    }
}

// MARK: - TripPredictor (main ObservableObject)
@MainActor
final class TripPredictor: ObservableObject {
    nonisolated(unsafe) static let shared = TripPredictor()

    @Published var placeCatalog: [String: PlaceInfo] = [:]
    @Published var patterns: [String: TripPatternRecord] = [:]
    @Published var recentPlaceHistory: [PlaceInfo] = [] // 最近 N 個 place，2-gram 3-gram 用

    @Published var pendingConfirm: PendingTripPrediction?   // 等待 user confirm sheet
    @Published var pendingToast: PendingTripPrediction?     // 自動切換 toast
    @Published var lastPredictionSummary: String? = nil

    private let catalogKey = "trip_predict_place_catalog_v1"
    private let patternsKey = "trip_predict_patterns_v1"
    private let historyKey = "trip_predict_recent_history_v1"

    private let maxHistoryLength = 10
    private var hasLoaded = false

    private init() {}

    func prepare() {
        guard !hasLoaded, UIApplication.shared.isProtectedDataAvailable else { return }
        loadState()
        hasLoaded = true
    }

    func reloadAfterRestore() {
        placeCatalog = [:]
        patterns = [:]
        recentPlaceHistory = []
        pendingConfirm = nil
        pendingToast = nil
        lastPredictionSummary = nil
        loadState()
    }

    // MARK: - Public APIs

    /// One departure prediction per visit, including driving before CLVisit reports departure.
    func predictDrivingDeparture(from visit: LocationManager.VisitRecord, at date: Date = Date(),
                                 previousVisit: LocationManager.VisitRecord? = nil, currentCoordinate: CLLocationCoordinate2D? = nil,
                                 presentsPrediction: Bool = true) {
        guard UIApplication.shared.isProtectedDataAvailable else { return }
        let token = visit.id.uuidString
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: "trip_prediction_departure_visit_v1") != token else { return }
        var departures = defaults.dictionary(forKey: "trip_observed_driving_departures_v1") ?? [:]
        departures[token] = date
        defaults.set(departures, forKey: "trip_observed_driving_departures_v1")
        defaults.set(token, forKey: "trip_prediction_departure_visit_v1")
        guard presentsPrediction else { return }
        let place = ParkingFloorStore.shared.resolvePlace(coordinate: CLLocationCoordinate2D(
            latitude: visit.latitude, longitude: visit.longitude), address: visit.address)
        pendingConfirm = nil
        pendingToast = nil
        let previousKey = previousVisit.map {
            ParkingFloorStore.shared.resolvePlace(coordinate: CLLocationCoordinate2D(
                latitude: $0.latitude, longitude: $0.longitude), address: $0.address).key
        }
        _ = predictNext(currentPlace: place, atDate: date, currentCoordinate: currentCoordinate, previousPlaceKey: previousKey)
    }

    func observedDrivingDeparture(for visit: LocationManager.VisitRecord, before arrival: Date) -> Date? {
        let departures = UserDefaults.standard.dictionary(forKey: "trip_observed_driving_departures_v1")
        guard let date = departures?[visit.id.uuidString] as? Date,
              date >= visit.arrivalDate, date < arrival else { return nil }
        return date
    }

    func postponeDeparturePrediction() {
        guard pendingConfirm != nil else { return }
        pendingConfirm = nil
        let defaults = UserDefaults.standard
        if let token = defaults.string(forKey: "trip_prediction_departure_visit_v1") {
            var departures = defaults.dictionary(forKey: "trip_observed_driving_departures_v1") ?? [:]
            departures.removeValue(forKey: token)
            defaults.set(departures, forKey: "trip_observed_driving_departures_v1")
        }
        defaults.removeObject(forKey: "trip_prediction_departure_visit_v1")
    }

    /// Learn each observed leg. Upgrade existing samples with timing without increasing their counts.
    @discardableResult
    func recordLearning(fromPlace: PlaceInfo, toPlace: PlaceInfo, atDate: Date,
                        arrivalID: UUID, previousPlace: PlaceInfo?, earlierDeparture: Date?,
                        timingOnly: Bool = false) -> Bool {
        if !timingOnly {
            upsertPlaceInCatalog(toPlace)
            upsertPlaceInCatalog(fromPlace)
            if recentPlaceHistory.last?.key != toPlace.key {
                recentPlaceHistory.append(toPlace)
                if recentPlaceHistory.count > maxHistoryLength { recentPlaceHistory.removeFirst() }
            }
        }

        let weekday = Calendar.current.component(.weekday, from: atDate)
        let slot = TripTimeSlot(date: atDate)
        let directKey = TripPatternKey(fromKey: fromPlace.key, weekday: weekday, timeSlot: slot,
                                       twoGramFromFromKey: nil)
        let sample = TripDepartureSample(arrivalID: arrivalID, departure: atDate, earlierDeparture: earlierDeparture,
                                         earlierOriginKey: previousPlace?.key)
        var changed = recordSample(sample, key: directKey, to: toPlace.key, timingOnly: timingOnly)
        if let previousPlace, !previousPlace.isSameLocation(as: fromPlace) {
            let contextualKey = TripPatternKey(fromKey: fromPlace.key, weekday: weekday, timeSlot: slot,
                                               twoGramFromFromKey: previousPlace.key)
            changed = recordSample(sample, key: contextualKey, to: toPlace.key, timingOnly: timingOnly) || changed
        }
        return changed
    }

    func persistLearnedTrips() { saveState() }

    func predictNext(
        currentPlace: PlaceInfo,
        atDate: Date = Date(),
        currentCoordinate: CLLocationCoordinate2D? = nil,
        previousPlaceKey: String? = nil
    ) -> TripPredictionAction {
        pendingConfirm = nil
        pendingToast = nil
        lastPredictionSummary = nil
        upsertPlaceInCatalog(currentPlace)

        guard let prediction = makePrediction(from: currentPlace, at: atDate, currentCoordinate: currentCoordinate,
                                              previousPlaceKey: previousPlaceKey, preview: false) else { return .ignore }
        switch prediction.action {
        case .autoSwitchToast: pendingToast = prediction
        case .askConfirm: pendingConfirm = prediction
        case .ignore: break
        }
        var summary = "預測：\(prediction.predicted.displayName) 信心 \(Int(prediction.confidence * 100))% (樣本 \(prediction.totalSamples))"
        if let ahead = prediction.twoStepAhead { summary += " 再下一步: \(ahead.displayName)" }
        lastPredictionSummary = summary
        return prediction.action
    }

    /// Inspect the learned suggestions without publishing an automatic action or recording a departure.
    func previewNext(from place: PlaceInfo?, at date: Date, currentCoordinate: CLLocationCoordinate2D?,
                     previousPlaceKey: String? = nil) -> PendingTripPrediction? {
        let origin = place ?? currentCoordinate.flatMap { coordinate in
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let learnedOrigins = Set(patterns.values.compactMap { $0.key.fromKey })
            return learnedOrigins.compactMap { key -> (place: PlaceInfo, distance: CLLocationDistance)? in
                guard let known = placeCatalog[key] else { return nil }
                let distance = location.distance(from: CLLocation(latitude: known.latitude, longitude: known.longitude))
                return distance <= 180 ? (known, distance) : nil
            }.min { $0.distance == $1.distance ? $0.place.key < $1.place.key : $0.distance < $1.distance }?.place
        }
        guard let origin else { return nil }
        return makePrediction(from: origin, at: date, currentCoordinate: currentCoordinate,
                              previousPlaceKey: previousPlaceKey, preview: true)
    }

    private func makePrediction(from currentPlace: PlaceInfo, at atDate: Date,
                                currentCoordinate: CLLocationCoordinate2D?, previousPlaceKey: String?,
                                preview: Bool) -> PendingTripPrediction? {
        let direct = rankedDestinations(from: currentPlace, previousKey: nil, near: atDate, coordinate: currentCoordinate)
        let contextual = previousPlaceKey.map {
            rankedDestinations(from: currentPlace, previousKey: $0, near: atDate, coordinate: currentCoordinate)
        } ?? []
        let scored = contextual.reduce(0, { $0 + $1.samples }) >= 3 ? contextual : direct
        guard let best = scored.first else { return nil }
        let totalHits = scored.reduce(0) { $0 + $1.samples }
        let conf = best.score / scored.reduce(0) { $0 + $1.score }
        let bestPlace = best.option.place

        var alternatives: [RankedDestination] = []
        for candidate in Array(scored.dropFirst()) + direct
            where !candidate.option.place.isSameLocation(as: bestPlace) {
            if !alternatives.contains(where: { $0.option.place.isSameLocation(as: candidate.option.place) }) {
                alternatives.append(candidate)
            }
            if alternatives.count == 2 { break }
        }
        let credibleAlternative = alternatives.contains { $0.samples >= 2 && $0.score >= best.score / 9 }
        guard preview || conf >= 0.6 || credibleAlternative else { return nil }

        // Later stops are compared using the time the earlier leg began. The
        // next prediction uses the real departure time once that stop ends.
        let onward = rankedDestinations(from: bestPlace, previousKey: currentPlace.key, near: atDate,
                                         coordinate: nil, followingEarlierDeparture: true)
        var twoStepAhead: PlaceInfo?
        if let next = onward.first, onward.reduce(0, { $0 + $1.samples }) >= 3,
           next.score / onward.reduce(0, { $0 + $1.score }) >= 0.7 {
            twoStepAhead = next.option.place
        }

        let automatic = !preview && totalHits >= 3 && conf >= 0.85 && !credibleAlternative
        let action: TripPredictionAction = automatic
            ? .autoSwitchToast(place: bestPlace, confidence: conf, totalSamples: totalHits, twoStepAhead: twoStepAhead)
            : .askConfirm(place: bestPlace, confidence: conf, totalSamples: totalHits, twoStepAhead: twoStepAhead)
        return PendingTripPrediction(action: action, predicted: bestPlace, confidence: conf,
                                     totalSamples: totalHits, twoStepAhead: twoStepAhead, createdAt: .now,
                                     patternKey: best.option.patternKey, alternatives: alternatives.map(\.option))
    }

    private struct RankedDestination {
        let option: TripDestinationOption
        var samples: Int
        var score: Double
        var strongestScore: Double
    }

    private func rankedDestinations(from origin: PlaceInfo, previousKey: String?, near date: Date,
                                    coordinate: CLLocationCoordinate2D?,
                                    followingEarlierDeparture: Bool = false) -> [RankedDestination] {
        let minute = TripDepartureSample.minuteOfWeek(date)
        let weekday = Calendar.current.component(.weekday, from: date)
        let slot = TripTimeSlot(date: date)
        var timed: [String: RankedDestination] = [:]
        var legacy: [String: RankedDestination] = [:]

        let patternContext = followingEarlierDeparture ? nil : previousKey
        for pattern in patterns.values where pattern.key.fromKey == origin.key && pattern.key.twoGramFromFromKey == patternContext {
            for candidate in pattern.candidates.values {
                guard candidate.hitCount > 0, candidate.effectiveScore > 0, let place = placeCatalog[candidate.toPlaceKey],
                      !place.isSameLocation(as: origin), coordinate.map({ !place.contains($0) }) ?? true else { continue }
                let option = TripDestinationOption(place: place, patternKey: pattern.key)
                let departures = candidate.departures ?? []
                if departures.isEmpty && !followingEarlierDeparture && pattern.key.weekday == weekday && pattern.key.timeSlot == slot {
                    legacy[place.key] = RankedDestination(option: option, samples: candidate.hitCount,
                                                          score: candidate.effectiveScore, strongestScore: candidate.effectiveScore)
                    continue
                }

                let distances = departures.compactMap { sample -> Int? in
                    if followingEarlierDeparture && sample.earlierOriginKey != previousKey { return nil }
                    let recorded = followingEarlierDeparture ? sample.earlierDepartureMinute : sample.departureMinute
                    guard let recorded else { return nil }
                    let distance = TripDepartureSample.distance(from: minute, to: recorded)
                    return distance <= 90 ? distance : nil
                }
                guard !distances.isEmpty else { continue }
                let weight = distances.reduce(0.0) { $0 + 1 - Double($1) / 120 }
                let score = weight * candidate.effectiveScore / Double(candidate.hitCount)
                if let existing = timed[place.key] {
                    let strongest = score > existing.strongestScore
                        || (score == existing.strongestScore && patternID(option.patternKey) < patternID(existing.option.patternKey))
                        ? option : existing.option
                    timed[place.key] = RankedDestination(option: strongest, samples: existing.samples + distances.count,
                                                         score: existing.score + score, strongestScore: max(score, existing.strongestScore))
                } else {
                    timed[place.key] = RankedDestination(option: option, samples: distances.count, score: score, strongestScore: score)
                }
            }
        }
        return (timed.isEmpty ? legacy : timed).values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.option.id < $1.option.id
        }
    }

    func applyUserFeedback(prediction: PendingTripPrediction, selected: TripDestinationOption?) {
        var changed = false
        if let key = prediction.patternKey, selected?.id != prediction.predicted.key {
            changed = recordFeedback(for: prediction.predicted.key, in: key, accepted: false)
        }
        if let selected {
            changed = recordFeedback(for: selected.id, in: selected.patternKey, accepted: true) || changed
        }
        if changed { saveState() }
        pendingConfirm = nil
        pendingToast = nil
    }

    private func recordFeedback(for placeKey: String, in key: TripPatternKey, accepted: Bool) -> Bool {
        let id = patternID(key)
        guard var pattern = patterns[id], var candidate = pattern.candidates[placeKey] else { return false }
        if accepted { candidate.correctFeedbackCount += 1 } else { candidate.denyCount += 1 }
        pattern.candidates[placeKey] = candidate
        pattern.updatedAt = .now
        patterns[id] = pattern
        return true
    }

    // MARK: - Place Resolution helpers

    /// 根據 latlng / named lot / address 解析 PlaceInfo
    /// named lot 優先（if lot 在 180m 半徑內有 name）；否則 address cluster（200m grid + street prefix）
    func resolvePlace(
        coordinate: CLLocationCoordinate2D,
        address: String,
        parkingLots: [ParkingLotRecord]
    ) -> PlaceInfo {
        // 1) named lot nearby?
        let named = parkingLots.filter { lot in
            guard VisitPlaceName.cleaned(lot.name) != nil,
                  lot.nameSetByUser == true || !VisitPlaceName.isBroad(lot.name, localities: [lot.locality]) else { return false }
            if let boundary = lot.boundaryVertices, ParkingBoundaryGeometry.isValid(boundary) {
                return ParkingBoundaryGeometry.contains(coordinate, vertices: boundary)
            }
            return lot.centerDistance(to: coordinate) <= min(70, lot.radiusMeters)
        }.min { $0.centerDistance(to: coordinate) < $1.centerDistance(to: coordinate) }
        if let n = named, let name = n.name {
            let key = "lot:\(n.id.uuidString)"
            let now = Date()
            if var existing = placeCatalog[key] {
                if existing.displayName != name {
                    existing.displayName = name
                    existing.updatedAt = now
                    placeCatalog[key] = existing
                }
                return PlaceInfo(
                    key: key, kind: .namedLot,
                    displayName: name,
                    latitude: n.centerLatitude ?? coordinate.latitude,
                    longitude: n.centerLongitude ?? coordinate.longitude,
                    lotID: n.id, updatedAt: now
                )
            }
            return PlaceInfo(
                key: key, kind: .namedLot,
                displayName: name,
                latitude: n.centerLatitude ?? coordinate.latitude,
                longitude: n.centerLongitude ?? coordinate.longitude,
                lotID: n.id, updatedAt: Date()
            )
        }
        // 2) address cluster
        let lat4 = round(coordinate.latitude * 10000) / 10000
        let lng4 = round(coordinate.longitude * 10000) / 10000
        let prefix = address
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .first(where: { !$0.isEmpty }) ?? String(format: "%.4f,%.4f", lat4, lng4)
        let clusterKey = String(format: "addr:%.4f:%.4f:\(prefix)", lat4, lng4)
        let display = address.isEmpty ? prefix : address
        return PlaceInfo(
            key: clusterKey, kind: .addressCluster,
            displayName: display,
            latitude: coordinate.latitude, longitude: coordinate.longitude,
            lotID: nil, updatedAt: Date()
        )
    }

    // MARK: - Internal

    private func patternID(_ k: TripPatternKey) -> String {
        let w = k.weekday
        let t = k.timeSlot.rawValue
        let f = k.fromKey ?? "nil"
        let ff = k.twoGramFromFromKey ?? "nil"
        return "\(f)|\(ff)|\(w)|\(t)"
    }

    private func recordSample(_ sample: TripDepartureSample, key: TripPatternKey,
                              to placeKey: String, timingOnly: Bool) -> Bool {
        let id = patternID(key)
        let now = Date()
        var pattern = patterns[id] ?? TripPatternRecord(key: key, candidates: [:], createdAt: now, updatedAt: now)
        var candidate = pattern.candidates[placeKey] ?? TripNextCandidate(
            toPlaceKey: placeKey, hitCount: 0, correctFeedbackCount: 0, denyCount: 0)
        var departures = candidate.departures ?? []
        guard !departures.contains(where: { $0.arrivalID == sample.arrivalID }) else { return false }
        if timingOnly {
            guard departures.count < min(candidate.hitCount, 48) else { return false }
        } else {
            candidate.hitCount += 1
        }
        departures.append(sample)
        candidate.departures = Array(departures.suffix(48))
        pattern.candidates[placeKey] = candidate
        pattern.updatedAt = now
        patterns[id] = pattern
        return true
    }

    private func upsertPlaceInCatalog(_ p: PlaceInfo) {
        if var existing = placeCatalog[p.key] {
            existing.updatedAt = Date()
            if existing.nameSetByUser != true && VisitPlaceName.isBroad(existing.displayName)
                && !VisitPlaceName.isBroad(p.displayName) {
                existing.displayName = p.displayName
            }
            if p.lotID != nil && existing.lotID == nil {
                existing.lotID = p.lotID
            }
            placeCatalog[p.key] = existing
        } else {
            placeCatalog[p.key] = p
        }
    }

    // MARK: - Place Rename

    /// 統一改名：更新 placeCatalog 中的 displayName
    /// 同步更新對應嘅 ParkingLotRecord（如果存在）
    func renamePlace(key: String, newName: String) {
        guard var place = placeCatalog[key] else { return }
        place.displayName = newName
        place.nameSetByUser = true
        place.updatedAt = Date()
        placeCatalog[key] = place
        saveState()
        // 如果係地址叢集，同步更新對應嘅停車場
        if key.hasPrefix("addr:") {
            let coord = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            ParkingFloorStore.shared.syncLotName(near: coord, newName: newName)
        }
    }

    /// 根據 lotID 更新 placeCatalog 中對應的 displayName
    func renameLotPlace(lotID: UUID, newName: String) {
        let key = "lot:\(lotID.uuidString)"
        if var place = placeCatalog[key] {
            place.displayName = newName
            place.updatedAt = Date()
            placeCatalog[key] = place
            saveState()
        }
    }

    /// 刪除學習地點（移出 placeCatalog）—— soft delete，記錄由 ParkingFloorStore 回收桶保存
    func removePlace(key: String) {
        guard placeCatalog.removeValue(forKey: key) != nil else { return }
        saveState()
    }

    /// 還原學習地點（放返入 placeCatalog，key／預測記錄引用都會跟返）
    func restorePlace(_ place: PlaceInfo) {
        placeCatalog[place.key] = place
        saveState()
    }

    /// 同步地址叢集名稱：搵到同一位置嘅 addr: 記錄並更新 displayName
    func syncClusterName(nearLatitude lat: Double, longitude lng: Double, newName: String?) {
        let loc = CLLocation(latitude: lat, longitude: lng)
        for (key, place) in placeCatalog {
            guard key.hasPrefix("addr:") else { continue }
            let placeLoc = CLLocation(latitude: place.latitude, longitude: place.longitude)
            if placeLoc.distance(from: loc) <= 70, let newName {
                var updated = place
                updated.displayName = newName
                updated.nameSetByUser = true
                updated.updatedAt = Date()
                placeCatalog[key] = updated
            }
        }
        saveState()
    }

    // MARK: - Persistence

    private func saveState() {
        if let d = try? JSONEncoder().encode(placeCatalog) {
            UserDefaults.standard.set(d, forKey: catalogKey)
        }
        if let d = try? JSONEncoder().encode(patterns) {
            UserDefaults.standard.set(d, forKey: patternsKey)
        }
        if let d = try? JSONEncoder().encode(recentPlaceHistory) {
            UserDefaults.standard.set(d, forKey: historyKey)
        }
        UserDefaults.standard.synchronize()
    }

    private func loadState() {
        if let d = UserDefaults.standard.data(forKey: catalogKey),
           let v = try? JSONDecoder().decode([String: PlaceInfo].self, from: d) {
            placeCatalog = v
        }
        if let d = UserDefaults.standard.data(forKey: patternsKey),
           let v = try? JSONDecoder().decode([String: TripPatternRecord].self, from: d) {
            patterns = v
        }
        if let d = UserDefaults.standard.data(forKey: historyKey),
           let v = try? JSONDecoder().decode([PlaceInfo].self, from: d) {
            recentPlaceHistory = v
        }
        reconcilePlaceNames(with: ParkingFloorStore.shared.lots)
    }

    /// 舊資料有機會將同一位置分別保存成 POI 停車點及地區地址叢集。
    /// 載入時以停車點使用的名稱為準，令地圖與「地點管理」保持一致。
    func reconcilePlaceNames(with parkingLots: [ParkingLotRecord]) {
        refineLearnedNames(with: parkingLots)
    }

    func refineLearnedNames(with parkingLots: [ParkingLotRecord], visits: [LocationManager.VisitRecord] = [],
                            resolvedName: String? = nil, resolvedLocation: CLLocation? = nil,
                            localities: [String?] = []) {
        let regions = parkingLots.map(\.locality) + localities
        var candidates = parkingLots.compactMap { lot -> (CLLocation, String)? in
            guard let name = VisitPlaceName.cleaned(lot.name), !VisitPlaceName.isBroad(name, localities: regions) else { return nil }
            return (CLLocation(latitude: lot.centerLatitude, longitude: lot.centerLongitude), name)
        }
        candidates += visits.prefix(300).compactMap {
            guard let name = VisitPlaceName.cleaned($0.address), !VisitPlaceName.isBroad(name, localities: regions) else { return nil }
            return (CLLocation(latitude: $0.latitude, longitude: $0.longitude), name)
        }
        if let resolvedLocation, let resolvedName = VisitPlaceName.cleaned(resolvedName),
           !VisitPlaceName.isBroad(resolvedName, localities: regions) {
            candidates.insert((resolvedLocation, resolvedName), at: 0)
        }
        var changed = false
        for (key, place) in placeCatalog where place.kind == .addressCluster && place.nameSetByUser != true {
            guard VisitPlaceName.isBroad(place.displayName, localities: regions) else { continue }
            let placeLocation = CLLocation(latitude: place.latitude, longitude: place.longitude)
            let nearby = candidates.lazy.map { ($0.1, placeLocation.distance(from: $0.0)) }.filter { $0.1 <= 70 }
            guard let preferredName = nearby.min(by: { $0.1 < $1.1 })?.0,
                  preferredName != place.displayName else { continue }
            var updated = place
            updated.displayName = preferredName
            placeCatalog[key] = updated
            changed = true
        }
        if changed { saveState() }
    }
}
