import SwiftUI
import MapKit

private struct GuidanceEntry: Identifiable {
    struct Maneuver: Hashable {
        let routeID: UUID
        let stepID: Int
    }

    let step: RouteJunctionStep?
    let distance: Int?
    let routeID: UUID
    var progress: Double = 0
    var road: String = ""
    var hasRoadName: Bool { step?.roadName() != nil }

    var id: Int { step?.id ?? -1 }
    var maneuver: Maneuver { .init(routeID: routeID, stepID: id) }

    init(step: RouteJunctionStep, routeID: UUID, distance: Int?, aliases: [String: String]) {
        self.step = step
        self.routeID = routeID
        self.distance = distance.flatMap { $0 > 0 ? $0 : nil }
        road = Self.title(for: step, aliases: aliases)
    }

    init(cue: RouteGuidanceCue, aliases: [String: String]) {
        step = cue.step
        routeID = cue.routeID
        distance = cue.distance
        progress = cue.roundaboutProgress
        if let step { road = Self.title(for: step, aliases: aliases) }
    }

    private static func title(for step: RouteJunctionStep, aliases: [String: String]) -> String {
        guard let road = step.roadName() else { return step.maneuverTitle() }
        return aliases[road] ?? road
    }
}

struct RouteGuidanceOrigin: Equatable {
    let frame: CGRect
    let compact: Bool
    let phoneLandscape: Bool
    let overviewColumn: CGRect?
}

private enum GuidanceGlass {
    enum Split {
        case top(CGFloat), leading(CGFloat)
    }

    private static let ink = Color(red: 0.023, green: 0.031, blue: 0.040)
    private static let material = Glass.regular.tint(ink.opacity(0.62))
    static let card = RoundedRectangle(cornerRadius: 38, style: .continuous)

    static func background(split: Split? = nil, detail: Bool) -> some View {
        Color.clear
            .glassEffect(material, in: card)
            .overlay {
                ZStack(alignment: .topLeading) {
                    ink.opacity(detail ? 0.45 : 0)
                    // Keep the native material stable. Only the extra tint fades out.
                    switch split {
                    case .top(let height):
                        ink.opacity(detail ? 0 : 0.24).frame(height: height)
                            .frame(maxWidth: .infinity)
                    case .leading(let width):
                        ink.opacity(detail ? 0 : 0.24).frame(width: width)
                            .frame(maxHeight: .infinity)
                    case nil:
                        EmptyView()
                    }
                }
                .clipShape(card)
                .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}

private struct GuidanceSummaryLayout {
    let size: CGSize
    let compact: Bool
    let hasNext: Bool
    var forceVertical = false

    var padding: CGFloat { compact ? 11 : 17 }
    var top: CGFloat { compact ? 5 : 9 }
    var gripHeight: CGFloat { compact ? 21 : 26 }
    private var contentHeight: CGFloat {
        let footerReduction = !compact && hasNext ? RouteGuidancePlacement.twoStepFooterReduction : 0
        return size.height - top - gripHeight - 1 + footerReduction
    }
    var sideBySide: Bool { !forceVertical && compact && size.width >= 310 && hasNext }

    var glassSplit: GuidanceGlass.Split? {
        guard hasNext else { return nil }
        let first = row(0)
        if sideBySide { return .leading(first.maxX + 9.5) }
        return .top(first.maxY + (compact ? 4 : 9))
    }

    func row(_ index: Int) -> CGRect {
        let width = size.width - 2 * padding
        if sideBySide {
            let firstWidth = (width - 19) * 0.58
            return index == 0 ? CGRect(x: padding, y: top, width: firstWidth, height: contentHeight)
                : CGRect(x: padding + firstWidth + 19, y: top, width: width - firstWidth - 19, height: contentHeight)
        }
        let firstHeight = hasNext ? contentHeight * 0.57 : contentHeight
        let followingStepOffset: CGFloat = compact ? 3 : 6
        return index == 0 ? CGRect(x: padding, y: top, width: width, height: firstHeight)
            : CGRect(x: padding, y: top + firstHeight + 1 + followingStepOffset,
                     width: width, height: contentHeight - firstHeight)
    }
}

private struct GuidanceListLayout {
    let size: CGSize
    let count: Int
    var phoneColumn: CGRect?
    let gap: CGFloat = 10
    let top: CGFloat = 28
    let footer: CGFloat = 64

    var singlePhoneColumn: Bool { phoneColumn != nil }
    var wide: Bool { !singlePhoneColumn && size.width > size.height * 1.24 }
    var columns: Int { wide ? 2 : 1 }
    var isolatesLastCard: Bool { wide && count.isMultiple(of: 2) }
    private var totalRows: Int { (count + (isolatesLastCard ? 1 : 0) + columns - 1) / columns }
    var rows: Int { min(wide || singlePhoneColumn ? 2 : 4, totalRows) }
    var width: CGFloat { phoneColumn?.width ?? min(size.width, wide ? 820 : 540) }
    var centerX: CGFloat { phoneColumn?.midX ?? size.width / 2 }
    var edgeInset: CGFloat { singlePhoneColumn ? 0 : 16 }
    var peek: CGFloat { totalRows > rows ? (wide || singlePhoneColumn ? 40 : 65) : 0 }
    var cardWidth: CGFloat { (width - 2 * edgeInset - (wide ? gap : 0)) / CGFloat(columns) }
    var cardHeight: CGFloat {
        let available = size.height - top - footer - peek - gap * CGFloat(rows - 1)
        return min(wide ? 118 : 143, max(62, available / CGFloat(rows)))
    }
    var viewport: CGFloat { max(0, min(size.height - footer, top + cardHeight * CGFloat(rows) + gap * CGFloat(rows - 1) + peek)) }
    var bottomRoom: CGFloat { count > 1 ? max(0, viewport - top - cardHeight) : 0 }
    var compact: Bool { cardHeight < 100 || cardWidth < 312 }

    func card(_ index: Int, scrolledBy: CGFloat = 0) -> CGRect {
        let slot = isolatesLastCard && index == count - 1 ? index + 1 : index
        return CGRect(x: centerX - width / 2 + edgeInset + CGFloat(slot % columns) * (cardWidth + gap),
                      y: top + CGFloat(slot / columns) * (cardHeight + gap) - scrolledBy,
                      width: cardWidth, height: cardHeight)
    }

    func bottomPreview(at rowTop: CGFloat, weight: CGFloat = 1) -> GuidancePreviewAppearance {
        guard peek > 0 else { return .init(amount: 0, dip: 0) }
        let previewTop = viewport - peek + gap
        let travel = min(cardHeight * 0.80, wide || singlePhoneColumn ? 68 : 101)
        let fraction = min(1, max(0, (previewTop - rowTop) / travel))
        let down = min(1, fraction / 0.22)
        let up = max(0, (fraction - 0.22) / 0.78)
        let settling = 1 - (1 - down) * (1 - down) * (1 - down)
        let returning = up * up * (3 - 2 * up)
        let revealed = fraction * fraction * (3 - 2 * fraction)
        return .init(amount: (1 - revealed) * weight, dip: travel * 0.22 * settling * (1 - returning) * weight)
    }
}

private struct GuidancePreviewAppearance {
    let amount: CGFloat
    let dip: CGFloat

    var scale: CGFloat { 1 - amount * 0.28 }
    var blur: CGFloat { amount * 8.5 }
    var opacity: Double { 1 - Double(amount) * 0.38 }
}

private struct GuidanceMove: Identifiable {
    let id = UUID()
    let capsule: CGRect
    let compact: Bool
    let opening: Bool
    let scrollOffset: CGFloat
    let entries: [GuidanceEntry]

    var animation: Animation { .spring(duration: opening ? 0.54 : 0.42, bounce: 0.11) }
}

struct RouteGuidancePresentation: View {
    let cue: RouteGuidanceCue
    let origin: RouteGuidanceOrigin?
    let expanded: Bool
    let onExpand: () -> Void
    let onCollapse: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollOffset: CGFloat = 0
    @State private var move: GuidanceMove?
    @State private var showingDetail = false
    @State private var roadAliases: [String: String] = [:]
    @State private var roadAliasContext = ""
    @State private var lookedUpRoads: Set<String> = []

    private var entries: [GuidanceEntry] {
        [.init(cue: cue, aliases: roadAliases)] + cue.upcoming.map {
            GuidanceEntry(step: $0, routeID: cue.routeID, distance: cue.legDistances[$0.id], aliases: roadAliases)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let entries = move?.entries ?? self.entries
            let bounds = geometry.frame(in: .global)
            let frame = origin?.frame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            let overviewColumn = origin?.overviewColumn?.offsetBy(dx: -bounds.minX, dy: -bounds.minY) ?? frame
            let compact = origin?.compact ?? (geometry.size.height < 450)
            let layout = GuidanceListLayout(size: geometry.size, count: entries.count,
                                            phoneColumn: origin?.phoneLandscape == true ? overviewColumn : nil)
            ZStack {
                if move != nil || expanded {
                    overviewBackdrop(layout: layout)
                        .opacity(move == nil || showingDetail ? 0.80 : 0)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }

                if let move {
                    GuidanceMovingCards(move: move, layout: layout, showingDetail: showingDetail)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .transition(.identity)
                } else if expanded {
                    RouteGuidanceStepList(entries: entries, layout: layout, topOfFirstCard: bounds.minY + layout.top,
                                          scrollOffset: $scrollOffset)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("routeGuidanceOverview")
                    .accessibilityAction(.escape) { change(open: false, frame: frame, compact: compact) }
                    .transition(reduceMotion ? .opacity : .identity)
                } else if let frame {
                    RouteGuidanceCapsule(entries: entries, compact: compact, forceVertical: layout.singlePhoneColumn) { pull in
                        change(open: true, frame: frame, compact: compact, releaseOffset: pull)
                    }
                    .frame(width: frame.width, height: frame.height)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("routeGuidanceCapsule")
                    .position(x: frame.midX, y: frame.midY)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: frame)
                    .transition(reduceMotion ? .opacity : .identity)
                }
                if expanded || move != nil {
                    collapseButton { change(open: false, frame: frame, compact: compact) }
                        .reservesTrafficCameraWarningSpace()
                        .frame(height: layout.footer)
                        .position(x: layout.centerX, y: layout.viewport + layout.footer / 2)
                        .opacity(move == nil || showingDetail ? 1 : 0)
                        .allowsHitTesting(move == nil)
                        .accessibilityHidden(move != nil)
                        .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .task(id: move?.id) {
                guard let move else { return }
                // Lay out the first frame at the exact release position before animating.
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(move.animation, completionCriteria: .removed) {
                    showingDetail = move.opening
                } completion: {
                    guard self.move?.id == move.id else { return }
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        self.move = nil
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .task(id: "\(cue.routeID)-\(cue.step?.id ?? -1)-\(cue.diagramRevision)-\(expanded)-\(LanguageManager.languageCode)") {
            await resolveRoadNames()
        }
    }

    private func resolveRoadNames() async {
        let language = LanguageManager.languageCode
        let context = "\(cue.routeID)-\(language)"
        if roadAliasContext != context {
            roadAliasContext = context
            roadAliases.removeAll()
            lookedUpRoads.removeAll()
        }
        let steps = [cue.step].compactMap { $0 } + Array(cue.upcoming)
        guard MapDisplayLanguage.isChinese(language) else {
            let titles = Set(steps.compactMap { $0.roadName(language: language) })
            let aliases = await MapDisplayLanguage.aliases(for: titles, language: language)
            if !Task.isCancelled, roadAliasContext == context { roadAliases = aliases }
            return
        }

        let visibleSteps = expanded ? steps[...] : steps.prefix(3)
        for step in visibleSteps {
            guard !Task.isCancelled, roadAliasContext == context else { return }
            guard let title = step.roadName(language: language),
                  let road = title.components(separatedBy: " · ").first,
                  !MapDisplayLanguage.containsHan(road),
                  !lookedUpRoads.contains(title),
                  let point = step.following.last ?? step.departure.last,
                  MapRegionJudge.isMainland(point.coordinate) else { continue }
            let coordinate = point.coordinate.gcj02ToWGS84
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let address = await MapDisplayLanguage.reverseAddress(at: location, language: language)
            guard !Task.isCancelled, roadAliasContext == context else { return }
            lookedUpRoads.insert(title)
            guard let street = address?.placemark.thoroughfare,
                  MapDisplayLanguage.matchesRomanizedName(road, localized: street) else { continue }
            let localized = MapDisplayLanguage.normalize(street, language: language)
            roadAliases[title] = localized + String(title.dropFirst(road.count))
        }
    }

    @ViewBuilder private func overviewBackdrop(layout: GuidanceListLayout) -> some View {
        if let column = layout.phoneColumn, column.midX > layout.size.width / 2 + 16 {
            let feather = min(1, max(0.4, (column.minX + 24) / max(1, layout.size.width)))
            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0),
                .init(color: .black.opacity(0.64), location: feather * 0.50),
                .init(color: .black, location: feather)
            ], startPoint: .leading, endPoint: .trailing)
        } else {
            Color.black
        }
    }

    private func change(open: Bool, frame: CGRect?, compact: Bool, releaseOffset: CGFloat = 0) {
        guard move == nil else { return }
        if !reduceMotion, let frame {
            showingDetail = !open
            move = GuidanceMove(capsule: frame.offsetBy(dx: 0, dy: releaseOffset), compact: compact,
                                opening: open, scrollOffset: open ? 0 : scrollOffset, entries: entries)
        }
        if open {
            scrollOffset = 0
            onExpand()
        } else {
            onCollapse()
        }
    }

    private func collapseButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "chevron.up")
                .font(.system(size: 17, weight: .bold))
                .frame(width: 68, height: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.glass)
        .accessibilityLabel("收起路線")
        .accessibilityIdentifier("collapseRouteGuidance")
    }
}

private struct GuidanceSummary: View {
    let entries: [GuidanceEntry]
    let layout: GuidanceSummaryLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func transition(for index: Int) -> AnyTransition {
        let fade = reduceMotion ? AnyTransition.opacity : .opacity.combined(with: .modifier(
            active: GuidanceIconBlur(radius: 8), identity: GuidanceIconBlur(radius: 0)
        ))
        return .asymmetric(
            insertion: fade.animation(.easeOut(duration: 0.24).delay(index == 1 && !reduceMotion ? 0.41 : 0)),
            removal: fade.animation(.easeIn(duration: reduceMotion ? 0.16 : 0.19))
        )
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(entries.prefix(2).enumerated()), id: \.element.maneuver) { index, entry in
                let frame = layout.row(index)
                GuidanceRow(entry: entry, compact: layout.compact, emphasized: index == 0)
                    .frame(width: frame.width, height: frame.height, alignment: .leading)
                    .position(x: frame.midX, y: frame.midY)
                    .animation(reduceMotion ? nil : .timingCurve(0.28, 0.06, 0.23, 1, duration: 0.36).delay(0.18),
                               value: index)
                    .accessibilityIdentifier(index == 0 ? "routeGuidanceInstruction" : "routeGuidanceFollowing")
                    .transition(transition(for: index))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .animation(.easeInOut(duration: 0.19), value: entries.prefix(2).map(\.maneuver))
    }
}

private struct RouteGuidanceCapsule: View {
    let entries: [GuidanceEntry]
    let compact: Bool
    let forceVertical: Bool
    let onExpand: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var committed = false
    @State private var pull: CGFloat = 0

    private var pullDown: some Gesture {
        DragGesture(minimumDistance: 7, coordinateSpace: .named("routeGuidancePull"))
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard !committed, !reduceMotion else { return }
                let vertical = value.translation.height
                guard vertical > abs(value.translation.width) else { pull = 0; return }
                pull = vertical / (1 + vertical / 124)
            }
            .onEnded { value in
                let drag = value.translation
                let opens = drag.height >= 22 && drag.height > abs(drag.width)
                    && value.predictedEndTranslation.height >= 44
                if opens {
                    committed = true
                    onExpand(pull)
                } else {
                    returnToRest(velocity: value.velocity.height)
                }
            }
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = GuidanceSummaryLayout(size: geometry.size, compact: compact, hasNext: entries.count > 1,
                                               forceVertical: forceVertical)
            GuidanceSummary(entries: entries, layout: layout)
                .overlay(alignment: .bottom) {
                    Button { onExpand(pull) } label: {
                        Capsule()
                            .fill(.white.opacity(0.40))
                            .frame(width: 40, height: 4)
                            .frame(maxWidth: .infinity)
                            .frame(height: layout.gripHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("展開路線")
                    .accessibilityIdentifier("expandRouteGuidance")
                }
                .background {
                    GuidanceGlass.background(split: layout.glassSplit, detail: false)
                        .background { CompactMapShadow(shape: GuidanceGlass.card) }
                }
                .contentShape(GuidanceGlass.card)
                .reservesTrafficCameraWarningSpace()
                .offset(y: pull)
        }
        .coordinateSpace(name: "routeGuidancePull")
        .highPriorityGesture(pullDown)
        .onChange(of: dragging) { _, dragging in
            if !dragging && pull > 0 && !committed { returnToRest() }
        }
        .accessibilityAction(named: Text("展開路線")) { onExpand(pull) }
    }

    private func returnToRest(velocity: CGFloat = 0) {
        guard pull > 0 else { return }
        let springVelocity = Double(min(3, max(-3, -velocity / max(12, pull))))
        withAnimation(.interpolatingSpring(duration: 0.32, bounce: 0.22, initialVelocity: springVelocity)) { pull = 0 }
    }
}

private struct GuidanceMovingCards: View {
    let move: GuidanceMove
    let layout: GuidanceListLayout
    let showingDetail: Bool

    var body: some View {
        let capsule = move.capsule
        let entries = move.entries
        let summary = GuidanceSummaryLayout(size: capsule.size, compact: move.compact, hasNext: entries.count > 1,
                                            forceVertical: layout.singlePhoneColumn)
        let firstRow = max(0, Int(move.scrollOffset / (layout.cardHeight + layout.gap)))
        let firstVisible = min(entries.count - 1, firstRow * layout.columns)
        let visible = firstVisible..<min(entries.count, firstVisible + (layout.rows + 1) * layout.columns)
        let visibleHeight = min(layout.size.height, max(capsule.maxY + 2, layout.viewport))

        ZStack(alignment: .topLeading) {
            ForEach(visible, id: \.self) { index in
                let order = index - firstVisible
                let start = order == 0 ? capsule
                    : summary.row(1).offsetBy(dx: capsule.minX, dy: capsule.minY).insetBy(dx: 0, dy: 3)
                let target = layout.card(index, scrolledBy: move.scrollOffset)
                movingCard(entries[index], start: start, target: target, summary: summary, primary: order == 0)
                    .animation(move.animation.delay(move.opening ? min(Double(order) * 0.028, 0.14) : 0),
                               value: showingDetail)
            }

            ForEach(Array(entries.prefix(2).enumerated()), id: \.offset) { index, entry in
                let source = summary.row(index).offsetBy(dx: capsule.minX, dy: capsule.minY)
                let target = layout.card(firstVisible + index, scrolledBy: move.scrollOffset)
                    .insetBy(dx: layout.compact ? 13 : 19, dy: 0)
                let position = showingDetail ? target : source
                GuidanceRow(entry: entry, compact: move.compact, emphasized: index == 0)
                    .frame(width: source.width, height: source.height, alignment: .leading)
                    .position(x: position.minX + source.width / 2, y: position.midY)
                    .opacity(showingDetail ? 0 : 1)
            }

            Capsule().fill(.white.opacity(0.40))
                .frame(width: 40, height: 4)
                .position(x: capsule.midX, y: capsule.maxY - summary.gripHeight / 2)
                .opacity(showingDetail ? 0 : 1)
        }
        .frame(width: layout.size.width, height: visibleHeight, alignment: .topLeading)
        .clipped()
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private func movingCard(_ entry: GuidanceEntry, start: CGRect, target: CGRect,
                            summary: GuidanceSummaryLayout, primary: Bool) -> some View {
        let frame = showingDetail ? target : start
        let backgroundSize = primary ? frame.size : target.size
        let preview = layout.bottomPreview(at: target.minY)
        let pastTop = min(1, max(0, (layout.top - target.minY - 2) / 100))

        return ZStack {
            // Keep the extra glass cards at their final size while animating their transforms.
            GuidanceGlass.background(split: primary ? summary.glassSplit : nil, detail: showingDetail || !primary)
                .background {
                    if primary {
                        CompactMapShadow(shape: GuidanceGlass.card).opacity(showingDetail ? 0 : 1)
                    }
                }
                .frame(width: backgroundSize.width, height: backgroundSize.height)
                .scaleEffect(x: frame.width / max(1, backgroundSize.width),
                             y: frame.height / max(1, backgroundSize.height))

            GuidanceRow(entry: entry, compact: layout.compact, expanded: true)
                .padding(.horizontal, layout.compact ? 13 : 19)
                .frame(width: target.width, height: target.height)
                .opacity(showingDetail ? 1 : 0)
        }
        .frame(width: frame.width, height: frame.height)
        .scaleEffect(showingDetail ? preview.scale : 1)
        .blur(radius: showingDetail ? max(preview.blur, pastTop * 10) : 0)
        .opacity(showingDetail ? preview.opacity * (1 - Double(pastTop)) : (primary ? 1 : 0))
        .reservesTrafficCameraWarningSpace()
        .position(x: frame.midX, y: frame.midY + (showingDetail ? preview.dip : 0))
    }
}

private struct RouteGuidanceStepList: View {
    let entries: [GuidanceEntry]
    let layout: GuidanceListLayout
    let topOfFirstCard: CGFloat
    @Binding var scrollOffset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: layout.gap), count: layout.columns),
                          spacing: layout.gap) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        if layout.isolatesLastCard && index == entries.count - 1 {
                            Color.clear.frame(height: layout.cardHeight).accessibilityHidden(true)
                        }
                        card(entry)
                            .visualEffect { content, proxy in
                                let pastTop = topOfFirstCard - proxy.frame(in: .global).minY
                                let rowTop = proxy.frame(in: .named("routeGuidanceScroll")).minY
                                let atTop = min(1, max(0, (pastTop - 2) / 100))
                                let preview = layout.bottomPreview(at: rowTop)
                                return content.scaleEffect(reduceMotion ? 1 : preview.scale)
                                    .offset(y: reduceMotion ? 0 : preview.dip)
                                    .blur(radius: max(atTop * 10, preview.blur))
                                    .opacity((1 - Double(atTop)) * preview.opacity)
                            }
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? .easeOut(duration: 0.16) : .smooth(duration: 0.27), value: entries.first?.maneuver)
                .padding(.horizontal, layout.edgeInset)
                .padding(.top, layout.top)
                .padding(.bottom, layout.bottomRoom)
            }
            .accessibilityIdentifier("routeGuidanceStepList")
            .coordinateSpace(name: "routeGuidanceScroll")
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                scrollOffset = offset
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .frame(width: layout.width, height: layout.viewport)
            .clipped()
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: layout.top)
                    Color.black
                    if layout.peek > 0 {
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 18)
                    }
                }
            }
        }
        .reservesTrafficCameraWarningSpace()
        .position(x: layout.centerX, y: layout.viewport / 2)
    }

    private func card(_ entry: GuidanceEntry) -> some View {
        GuidanceRow(entry: entry, compact: layout.compact, expanded: true)
            .padding(.horizontal, layout.compact ? 13 : 19)
            .frame(height: layout.cardHeight)
            .background { GuidanceGlass.background(detail: true) }
            .accessibilityIdentifier("routeGuidanceOverviewStep-\(entry.id)")
    }
}

private struct GuidanceIconBlur: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View { content.blur(radius: radius) }
}

private struct GuidanceDistanceDigits: View {
    let meters: Int
    let rollsIndividualMeters: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var roller = NumberRoller()

    private var rolling: Bool { rollsIndividualMeters && meters < 100 && !reduceMotion }
    private var shownMeters: Int { rolling ? max(1, Int(roller.display)) : meters }

    var body: some View {
        Text(distanceText)
            .contentTransition(.numericText(value: Double(shownMeters)))
            .animation(reduceMotion ? nil : .easeInOut(duration: rolling ? 0.05 : 0.22), value: shownMeters)
            .onAppear { roller.setDisplay(Double(meters)) }
            .onChange(of: meters) { previous, current in
                if rolling && previous <= 120 {
                    roller.roll(to: Double(current))
                } else {
                    roller.stop()
                    roller.setDisplay(Double(current))
                }
            }
            .onChange(of: rollsIndividualMeters) { _, _ in
                roller.stop()
                roller.setDisplay(Double(meters))
            }
            .onDisappear { roller.stop() }
    }

    private var distanceText: String {
        let locale = LanguageManager.locale
        if shownMeters >= 1000 {
            return "\((Double(shownMeters) / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(locale))) km"
        }
        return "\(shownMeters.formatted(.number.locale(locale))) m"
    }
}

private struct GuidanceRow: View {
    let entry: GuidanceEntry
    let compact: Bool
    var expanded = false
    var emphasized = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var distanceFont: Font {
        if compact { return emphasized ? .title3 : .subheadline }
        return emphasized ? .title : .headline
    }

    private var roadFont: Font {
        if compact { return emphasized ? .subheadline : .caption }
        return emphasized ? .title3 : .footnote
    }

    var body: some View {
        HStack(alignment: .center, spacing: compact ? 6 : 9) {
            maneuverIcon
            if let step = entry.step {
                VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                    HStack(spacing: 6) {
                        if let distance = entry.distance {
                            distanceLabel(distance, step: step)
                                .font(distanceFont.weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .layoutPriority(1)
                        }
                        if expanded {
                            exitBadge(step, reservesSpace: true)
                        } else {
                            exitBadge(step)
                        }
                    }
                    if !isArrivalNotice(step), entry.distance != 0 || entry.hasRoadName {
                        Text(entry.road)
                            .font(roadFont.weight(.semibold))
                            .foregroundStyle(Color(red: 0.68, green: 0.70, blue: 0.74))
                            .lineLimit(expanded || emphasized ? 2 : 1)
                            .minimumScaleFactor(0.86)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.22), value: entry.road)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("前往路線")
                    .font(distanceFont.weight(.bold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: expanded ? .infinity : nil)
        .overlay(alignment: .topTrailing) {
            if expanded, let step = entry.step {
                exitBadge(step).padding(.top, compact ? 8 : 12)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }

    private func isArrivalNotice(_ step: RouteJunctionStep) -> Bool {
        if case .arrive = step.symbol { return entry.distance == 0 }
        return false
    }

    private func distanceLabel(_ distance: Int, step: RouteJunctionStep) -> some View {
        Group {
            if distance == 0 {
                Text(imminentInstruction(for: step))
                    .transition(.opacity)
            } else {
                GuidanceDistanceDigits(meters: distance, rollsIndividualMeters: emphasized && !expanded)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.17), value: distance == 0)
    }

    private func imminentInstruction(for step: RouteJunctionStep) -> String {
        if isArrivalNotice(step) { return String(localized: "即將到達目的地") }
        let language = LanguageManager.languageCode
        let action = step.maneuverTitle(language: language)
        if language.hasPrefix("zh") || language == "yue" {
            return String(localized: "即將") + action
        }
        return action
    }

    private var maneuverIcon: some View {
        let size: CGFloat = compact ? (expanded ? 55 : emphasized ? 43 : 36)
            : (expanded ? 74 : emphasized ? 65 : 51)
        let transition: AnyTransition = reduceMotion ? .opacity : .opacity.combined(with: .modifier(
            active: GuidanceIconBlur(radius: 6), identity: GuidanceIconBlur(radius: 0)
        ))
        return ZStack {
            glyph(size: size)
                .frame(width: size, height: size)
                .id(entry.maneuver)
                .transition(transition)
        }
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.24), value: entry.maneuver)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func glyph(size: CGFloat) -> some View {
        if let step = entry.step {
            JunctionGlyph(step: step, roundaboutProgress: entry.progress)
                .animation(reduceMotion ? nil : .linear(duration: 0.24), value: entry.progress)
        } else {
            Image(systemName: "location.fill")
                .font(.system(size: size * 0.42, weight: .semibold))
        }
    }

    @ViewBuilder
    private func exitBadge(_ step: RouteJunctionStep, reservesSpace: Bool = false) -> some View {
        if case let .roundabout(exit?, _, _) = step.symbol {
            badge(Text("第 \(exit) 個出口"), reservesSpace: reservesSpace)
        } else if let exit = step.highwayExit {
            badge(Text("出口 \(exit)"), reservesSpace: reservesSpace)
        }
    }

    @ViewBuilder
    private func badge(_ title: Text, reservesSpace: Bool) -> some View {
        let label = title.font(compact ? .caption2.bold() : .subheadline.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .padding(.horizontal, compact ? 5 : 8)
            .padding(.vertical, compact ? 3 : 5)
        if reservesSpace {
            label.hidden().accessibilityHidden(true)
        } else {
            label.glassEffect(.regular.tint(.black.opacity(0.28)), in: RoundedRectangle(cornerRadius: 9))
        }
    }

}
