import SwiftUI

struct DestinationPredictionSettingsView: View {
    @ObservedObject private var predictor = TripPredictor.shared
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var weekday: Int?

    private let weekdays = [2, 3, 4, 5, 6, 7, 1]
    private let accent = Color(uiColor: .systemBlue)
    private let cardColor = Color(uiColor: .secondarySystemGroupedBackground)
    private let labelColor = Color(uiColor: .label)
    private let secondaryLabelColor = Color(uiColor: .secondaryLabel)

    var body: some View {
        let learning = PredictionLearningSummary(patterns: predictor.patterns, places: predictor.placeCatalog)
        let routes = learning.routes(on: weekday)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                weekCard(learning)

                if routes.isEmpty {
                    ContentUnavailableView {
                        Label("No learned routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    } description: {
                        Text(LocalizedStringKey(learning.routes.isEmpty
                             ? "Routes appear here as the app learns from your drives."
                             : "There are no learned trips on this weekday."))
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    routeSection("Frequent routes", routes: routes.filter(\.isFrequent))
                    routeSection("Occasional routes", routes: routes.filter { !$0.isFrequent })
                }

                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Confidence compares destinations for the same origin, weekday and time period.")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("彈出確認卡").fontWeight(.semibold).foregroundStyle(.primary)
                            Text("\(String(localized: "≥ 1 次樣本")) · \(String(localized: "≥ 60% 信心度"))")
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Automatic destination selection").fontWeight(.semibold).foregroundStyle(.primary)
                            Text("\(String(localized: "≥ 3 次樣本")) · \(String(localized: "≥ 85% 信心度"))")
                        }
                        Text("When several routes are likely, the app asks you to choose.")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                } label: {
                    Text("How predictions work").foregroundStyle(labelColor)
                }
                .padding(16)
                .background(cardColor, in: .rect(cornerRadius: 24))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("目的地預測")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func weekCard(_ learning: PredictionLearningSummary) -> some View {
        let total = weekday.map { learning.weekdayCounts[$0, default: 0] } ?? learning.total
        let maximum = max(1, learning.weekdayCounts.values.max() ?? 0)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if let weekday {
                        Text(weekdayName(weekday)).font(.subheadline.weight(.semibold))
                    } else {
                        Text("Trips by weekday").font(.subheadline.weight(.semibold))
                    }
                    Text("Learned trips").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Text(total, format: .number)
                    .font(.title.weight(.semibold).monospacedDigit())
                    .contentTransition(.numericText())
            }
            ViewThatFits(in: .horizontal) {
                if !typeSize.isAccessibilitySize {
                    weekColumns(learning.weekdayCounts, maximum: maximum)
                }
                ScrollView(.horizontal) {
                    weekColumns(learning.weekdayCounts, maximum: maximum)
                }
                .scrollIndicators(.hidden)
            }
            if weekday != nil {
                Button("All days") { select(nil) }
                    .buttonStyle(.plain)
                    .foregroundStyle(accent)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
        .padding(16)
        .background(cardColor, in: .rect(cornerRadius: 24))
    }

    private func weekColumns(_ counts: [Int: Int], maximum: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(weekdays, id: \.self) { day in
                let count = counts[day, default: 0]
                let selected = weekday == day
                Button {
                    select(selected ? nil : day)
                } label: {
                    VStack(spacing: 5) {
                        Text(count, format: .number)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(.primary.opacity(0.055))
                            if count > 0 {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(accent.opacity(weekday == nil || selected ? 0.94 : 0.32))
                                    .frame(height: max(3, 58 * CGFloat(count) / CGFloat(maximum)))
                            }
                        }
                        .frame(width: 18, height: 58)
                        Text(weekdayName(day, short: true))
                            .font(.caption2.weight(selected ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 8)
                    .frame(minWidth: 44, maxWidth: .infinity)
                    .background(accent.opacity(selected ? 0.13 : 0), in: .rect(cornerRadius: 12))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(weekdayName(day)))
                .accessibilityValue(Text(count, format: .number))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("predictionWeekday\(day)")
            }
        }
    }

    @ViewBuilder private func routeSection(_ title: LocalizedStringKey,
                                           routes: [PredictionLearningSummary.Route]) -> some View {
        if !routes.isEmpty {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(routes) { route in
                DisclosureGroup {
                    VStack(spacing: 12) {
                        ForEach(route.observations(on: weekday)) { observation in
                            observationRow(observation)
                        }
                    }
                    .padding(.top, 14)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label {
                                Text(route.origin).font(.subheadline)
                            } icon: {
                                Image(systemName: "circle").font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(secondaryLabelColor)
                            Label {
                                Text(route.destination).font(.headline)
                            } icon: {
                                Image(systemName: "mappin.circle.fill").foregroundStyle(accent)
                            }
                            .foregroundStyle(labelColor)
                        }
                        Spacer(minLength: 6)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(route.count(on: weekday), format: .number)
                                .font(.title3.weight(.semibold).monospacedDigit())
                                .foregroundStyle(labelColor)
                            Text("樣本").font(.caption2).foregroundStyle(secondaryLabelColor)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                }
                .padding(16)
                .background(cardColor, in: .rect(cornerRadius: 24))
            }
        }
    }

    private func observationRow(_ sample: PredictionLearningSummary.Observation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(weekdayName(sample.id.weekday)) · \(sample.id.timeSlot.hours)")
                .font(.subheadline.weight(.medium))
            HStack {
                Text("信心度").font(.caption).foregroundStyle(secondaryLabelColor)
                Spacer()
                Text(sample.confidence, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(labelColor)
            }
            ProgressView(value: sample.confidence)
                .tint(accent)
                .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 12))
    }

    private func select(_ day: Int?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { weekday = day }
    }

    private func weekdayName(_ day: Int, short: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return (short ? calendar.shortStandaloneWeekdaySymbols : calendar.standaloneWeekdaySymbols)[day - 1]
    }
}

private extension TripTimeSlot {
    var hours: String {
        switch self {
        case .morning: "06:00–11:00"
        case .noon: "11:00–14:00"
        case .afternoon: "14:00–18:00"
        case .evening: "18:00–22:00"
        case .lateNight: "22:00–06:00"
        }
    }
}

struct PredictionLearningSummary {
    struct Route: Identifiable {
        struct ID: Hashable {
            let origin: String
            let destination: String
        }

        let id: ID
        let origin: String
        let destination: String
        var samples: [Observation] = []

        var isFrequent: Bool { count(on: nil) >= 3 }

        func observations(on weekday: Int?) -> [Observation] {
            samples.filter { weekday == nil || $0.id.weekday == weekday }
        }

        func count(on weekday: Int?) -> Int {
            observations(on: weekday).reduce(0) { $0 + $1.count }
        }
    }

    struct Observation: Identifiable {
        let id: TripPatternKey
        let count: Int
        let confidence: Double
    }

    private(set) var weekdayCounts: [Int: Int] = [:]
    private(set) var routes: [Route] = []
    var total: Int { weekdayCounts.values.reduce(0, +) }

    init(patterns: [String: TripPatternRecord], places: [String: PlaceInfo]) {
        var byRoute: [Route.ID: Route] = [:]
        // Earlier-stop patterns contain the same trips as the direct routes.
        for pattern in patterns.values where pattern.key.twoGramFromFromKey == nil {
            let key = pattern.key
            guard (1...7).contains(key.weekday), let originKey = key.fromKey, let origin = places[originKey] else { continue }
            let candidates = pattern.candidates.values.compactMap { candidate -> (TripNextCandidate, PlaceInfo)? in
                guard candidate.hitCount > 0, let destination = places[candidate.toPlaceKey],
                      !destination.isSameLocation(as: origin) else { return nil }
                return (candidate, destination)
            }
            let score = candidates.reduce(0.0) { $0 + $1.0.effectiveScore }
            for (candidate, destination) in candidates {
                let id = Route.ID(origin: originKey, destination: destination.key)
                weekdayCounts[key.weekday, default: 0] += candidate.hitCount
                byRoute[id, default: Route(id: id, origin: origin.displayName, destination: destination.displayName)]
                    .samples.append(Observation(id: key, count: candidate.hitCount,
                                                confidence: score > 0 ? candidate.effectiveScore / score : 0))
            }
        }
        routes = byRoute.values.map { route in
            var route = route
            route.samples.sort {
                (($0.id.weekday + 5) % 7, $0.id.timeSlot.rawValue) <
                    (($1.id.weekday + 5) % 7, $1.id.timeSlot.rawValue)
            }
            return route
        }
    }

    func routes(on weekday: Int?) -> [Route] {
        routes.compactMap { route -> (route: Route, count: Int)? in
            let count = route.count(on: weekday)
            return count > 0 ? (route, count) : nil
        }.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return ($0.route.destination, $0.route.origin, $0.route.id.destination, $0.route.id.origin) <
                ($1.route.destination, $1.route.origin, $1.route.id.destination, $1.route.id.origin)
        }.map(\.route)
    }
}
