import MapKit
import SwiftUI

struct RouteJunctionTestView: View {
    private enum Page: String, CaseIterable {
        case route, samples
    }

    private enum Pin: String, CaseIterable, Identifiable {
        case start, end
        var id: Self { self }
        var letter: String { self == .start ? "A" : "B" }
        var title: LocalizedStringKey { self == .start ? "起點" : "終點" }
        var tint: Color { self == .start ? .teal : .orange }
    }

    @State private var page: Page = .route
    @State private var selectedPin: Pin = .start
    @State private var start: CLLocationCoordinate2D?
    @State private var end: CLLocationCoordinate2D?
    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 22.426, longitude: 114.236),
                           latitudinalMeters: 4500, longitudinalMeters: 4500)
    )
    @State private var route: MKRoute?
    @State private var steps: [RouteJunctionStep] = []
    @State private var request: MKDirections?
    @State private var calculation: Task<Void, Never>?
    @State private var error: String?
    @State private var loadingRoads = false
    @State private var loadedRoads = false

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Picker("路口示意測試", selection: $page) {
                    Text("路線測試").tag(Page.route)
                    Text("圖示樣板").tag(Page.samples)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("routeJunctionPagePicker")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                switch page {
                case .route: routeSections
                case .samples: sampleSections
                }
            }
            .onChange(of: route != nil) { _, hasRoute in
                if hasRoute, page == .route { scroll.scrollTo("routeJunctionSummary", anchor: .top) }
            }
        }
        .navigationTitle("路口示意測試")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { cancelCalculation() }
    }

    @ViewBuilder
    private var routeSections: some View {
        Section {
            VStack(spacing: 12) {
                Picker("要設定嘅標點", selection: $selectedPin) {
                    Text("A · 起點").tag(Pin.start)
                    Text("B · 終點").tag(Pin.end)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("routeJunctionPinPicker")

                MapReader { proxy in
                    Map(position: $mapPosition, interactionModes: [.pan, .zoom]) {
                        if let route {
                            MapPolyline(route.polyline)
                                .stroke(Color.teal, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                        if let start {
                            Annotation("起點", coordinate: start, anchor: .bottom) {
                                pinBadge(.start)
                            }
                        }
                        if let end {
                            Annotation("終點", coordinate: end, anchor: .bottom) {
                                pinBadge(.end)
                            }
                        }
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                        guard let coordinate = proxy.convert(tap.location, from: .local) else { return }
                        setPin(coordinate)
                    })
                    .accessibilityIdentifier("routeJunctionMap")
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                HStack {
                    coordinateLabel(.start, coordinate: start)
                    Spacer(minLength: 8)
                    coordinateLabel(.end, coordinate: end)
                }
                HStack {
                    Button(action: calculate) {
                        Label("計算路線", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                    .disabled(start == nil || end == nil || request != nil)
                    .accessibilityIdentifier("routeJunctionCalculate")
                    Spacer()
                    Button(action: clear) { Text("清除標點") }
                        .buttonStyle(.borderless)
                        .disabled(start == nil && end == nil)
                }
                Button(action: useExample) {
                    Label("試行西沙路迴旋處", systemImage: "arrow.trianglehead.clockwise")
                }
                .buttonStyle(.borderless)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(request != nil)
                .accessibilityIdentifier("routeJunctionExample")
                if request != nil {
                    ProgressView("計算路線中")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("起點與終點")
        } footer: {
            Text("先揀 A 或 B，再點一下地圖落標點。拖動及縮放可以調整地圖。")
        }

        if let route {
            Section {
                LabeledContent("路線距離", value: distanceText(route.distance))
                    .id("routeJunctionSummary")
                Button(action: openInAppleMaps) {
                    Label("用同一組標點喺 Apple Maps 比較", systemImage: "arrow.up.right.square")
                }
            }
        }

        if !steps.isEmpty {
            Section {
                ForEach(steps) { step in
                    JunctionStepRow(step: step, distance: step.distance.map(distanceText))
                        .accessibilityIdentifier("routeJunctionStep-\(step.id)")
                }
            } header: {
                Text("逐步路線 · \(steps.count)")
                    .accessibilityIdentifier("routeJunctionSteps")
            } footer: {
                if loadingRoads {
                    Text("正在比對香港路口資料…")
                } else if loadedRoads {
                    Text("已配對嘅香港路口使用運輸署道路網絡。資料不足嘅步驟會顯示基本箭嘴。")
                } else {
                    Text("路線及指示由 MapKit 提供。灰色支路需要可配對嘅道路資料。")
                }
            }
        }
    }

    private var sampleSections: some View {
        Section {
            ForEach(Self.samples) { sample in
                JunctionStepRow(step: sample, distance: nil)
            }
        } header: {
            Text("轉向與路口")
        } footer: {
            Text("樣板以示意角度繪製，方便比較箭嘴、出口與灰色支路。")
        }
    }

    private func pinBadge(_ pin: Pin) -> some View {
        Text(pin.letter)
            .font(.subheadline.bold())
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(pin.tint, in: Circle())
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .accessibilityLabel(pin.title)
    }

    private func coordinateLabel(_ pin: Pin, coordinate: CLLocationCoordinate2D?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(pin.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pin.tint)
            if let coordinate {
                Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else {
                Text("尚未設定")
            }
        }
        .font(.caption)
        .accessibilityIdentifier("routeJunctionPin-\(pin.rawValue)")
    }

    private func setPin(_ point: CLLocationCoordinate2D) {
        cancelCalculation()
        resetResult()
        switch selectedPin {
        case .start:
            start = point
            if end == nil { selectedPin = .end }
        case .end:
            end = point
            if start == nil { selectedPin = .start }
        }
    }

    private func clear() {
        cancelCalculation()
        resetResult()
        start = nil
        end = nil
        selectedPin = .start
    }

    private func useExample() {
        start = CLLocationCoordinate2D(latitude: 22.4312, longitude: 114.23945)
        end = CLLocationCoordinate2D(latitude: 22.42856, longitude: 114.24208)
        calculate()
    }

    @MainActor
    private func calculate() {
        guard let start, let end else { return }
        cancelCalculation()
        resetResult()
        guard MKMapPoint(start).distance(to: MKMapPoint(end)) >= 10 else {
            error = String(localized: "起點同終點需要相距至少 10 m。")
            return
        }
        let query = MKDirections.Request()
        query.source = mapItem(start, name: String(localized: "起點"))
        query.destination = mapItem(end, name: String(localized: "終點"))
        query.transportType = .automobile
        query.requestsAlternateRoutes = false
        let directions = MKDirections(request: query)
        request = directions
        calculation = Task { @MainActor in
            do {
                let response = try await directions.calculate()
                guard !Task.isCancelled, request === directions else { return }
                request = nil
                guard let first = response.routes.first else {
                    error = String(localized: "搵唔到行車路線。試吓將標點放近行車道路。")
                    return
                }
                route = first
                let rect = first.polyline.boundingMapRect
                mapPosition = .rect(rect.insetBy(dx: -max(500, rect.width * 0.17), dy: -max(500, rect.height * 0.17)))
                let unannotated = RouteJunctionStep.make(from: first)
                steps = unannotated
                loadingRoads = true
                let roads = try? await RouteJunctionRoads.load(near: unannotated)
                guard !Task.isCancelled else { return }
                loadingRoads = false
                if let roads {
                    steps = unannotated.map(roads.annotate)
                    loadedRoads = true
                }
            } catch {
                guard !Task.isCancelled, request === directions else { return }
                request = nil
                self.error = error.localizedDescription
            }
        }
    }

    private func cancelCalculation() {
        calculation?.cancel()
        calculation = nil
        request?.cancel()
        request = nil
        loadingRoads = false
    }

    private func resetResult() {
        route = nil
        steps = []
        loadedRoads = false
        error = nil
    }

    private func mapItem(_ point: CLLocationCoordinate2D, name: String) -> MKMapItem {
        let item = MKMapItem(location: CLLocation(latitude: point.latitude, longitude: point.longitude), address: nil)
        item.name = name
        return item
    }

    private func openInAppleMaps() {
        guard let start, let end else { return }
        MKMapItem.openMaps(
            with: [mapItem(start, name: String(localized: "起點")), mapItem(end, name: String(localized: "終點"))],
            launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving]
        )
    }

    private func distanceText(_ meters: Double) -> String {
        if meters >= 1000 {
            return "\((meters / 1000).formatted(.number.precision(.fractionLength(0...1)))) km"
        }
        return "\(Int(meters.rounded())) m"
    }

    private static let samples: [RouteJunctionStep] = {
        typealias Layout = RouteJunctionStep.RoundaboutLayout
        typealias Symbol = RouteJunctionStep.Symbol
        let wide = Layout(arms: [
            .init(connection: 171, outward: 180), .init(connection: -129, outward: -142),
            .init(connection: -9, outward: -4), .init(connection: 81, outward: 96)
        ], entrance: 0, departure: 3, clockwise: true, twoLanes: true)
        let skewed = Layout(arms: [
            .init(connection: -167, outward: 180), .init(connection: -101, outward: -105),
            .init(connection: 36, outward: 43), .init(connection: 104, outward: 115)
        ], entrance: 0, departure: 2, clockwise: true)
        let cases: [(String, Symbol, [Double])] = [
            (String(localized: "雙線闊入口迴旋處"), .roundabout(exit: 3, layout: wide, clockwise: true), []),
            (String(localized: "斜向出口迴旋處"), .roundabout(exit: 2, layout: skewed, clockwise: true), []),
            (String(localized: "迴旋處 · 只有指示"), .roundabout(exit: 2, layout: nil, clockwise: true), []),
            (String(localized: "出發"), .start, []),
            (String(localized: "直行"), .straight, []),
            (String(localized: "向左轉"), .left, [0, 90]),
            (String(localized: "向右轉"), .right, [-90, 0]),
            (String(localized: "稍向左轉"), .slightLeft, [12]),
            (String(localized: "稍向右轉"), .slightRight, [-18]),
            (String(localized: "分岔靠左"), .forkLeft, [33]),
            (String(localized: "分岔靠右"), .forkRight, [-35]),
            (String(localized: "向左匯入"), .mergeLeft, []),
            (String(localized: "向右匯入"), .mergeRight, []),
            (String(localized: "左側出口"), .exitLeft, [0]),
            (String(localized: "右側出口"), .exitRight, [0]),
            (String(localized: "掉頭"), .uTurn(left: false), []),
            (String(localized: "掉頭"), .uTurn(left: true), []),
            (String(localized: "到達目的地"), .arrive, [])
        ]
        return cases.enumerated().map { index, entry in
            RouteJunctionStep(id: index, instruction: entry.0, distance: nil, symbol: entry.1, branches: entry.2)
        }
    }()
}

private struct JunctionStepRow: View {
    let step: RouteJunctionStep
    let distance: String?

    var body: some View {
        let title = step.displayInstruction
        HStack(spacing: 14) {
            JunctionGlyph(step: step)
                .frame(width: 92, height: 80)
                .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 16))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                if let distance, step.distance != 0 {
                    Text(distance)
                        .font(.title3.bold().monospacedDigit())
                }
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(distance == nil ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if case let .roundabout(exit, layout, _) = step.symbol {
                    if let exit {
                        Text("第 \(exit) 個出口")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.teal)
                    }
                    Text(layout == nil ? "基本迴旋處示意" : "按路口角度繪製")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else if let exit = step.highwayExit {
                    Text("出口 \(exit)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.teal)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text(title == step.instruction ? "" : step.instruction))
    }
}

struct JunctionGlyph: View, Animatable {
    let step: RouteJunctionStep
    var roundaboutProgress: Double = 0
    var animatableData: Double {
        get { roundaboutProgress }
        set { roundaboutProgress = newValue }
    }
    private let road = Color(white: 0.39)
    private let route = Color(white: 0.98)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / 116, size.height / 101)
            var drawing = context
            drawing.translateBy(x: size.width / 2, y: size.height / 2)
            drawing.scaleBy(x: scale, y: scale)
            switch step.symbol {
            case let .roundabout(_, layout, clockwise):
                roundabout(layout, clockwise: clockwise, in: drawing)
            default:
                intersection(in: drawing)
            }
        }
    }

    private func intersection(in context: GraphicsContext) {
        let symbol = step.symbol
        let joint = CGPoint(x: 0, y: 5)
        let stem = CGPoint(x: 0, y: 25)
        for branch in step.branches {
            let end = ray(branch, radius: 35, center: joint)
            stroke(context, from: joint, to: end, color: road, width: 6.5)
        }
        var path = Path()
        var tip = CGPoint(x: 0, y: -30)
        var heading = 0.0
        switch symbol {
        case .start:
            dot(context, at: CGPoint(x: 0, y: 21))
            path.move(to: CGPoint(x: 0, y: 8))
            path.addLine(to: tip)
        case .arrive:
            path.move(to: stem)
            path.addLine(to: CGPoint(x: 0, y: -9))
            dot(context, at: CGPoint(x: 0, y: -23))
            context.stroke(path, with: .color(route),
                           style: StrokeStyle(lineWidth: 8, lineCap: .round))
            return
        case .left, .right:
            let left = if case .left = symbol { true } else { false }
            let side: CGFloat = left ? -1 : 1
            tip = CGPoint(x: side * 34, y: -12)
            heading = left ? -90 : 90
            path.move(to: stem)
            path.addLine(to: CGPoint(x: 0, y: 9))
            path.addQuadCurve(to: CGPoint(x: side * 19, y: -12), control: CGPoint(x: 0, y: -12))
            path.addLine(to: tip)
        case .slightLeft, .slightRight, .forkLeft, .forkRight, .exitLeft, .exitRight:
            let left: Bool
            switch symbol {
            case .slightLeft, .forkLeft, .exitLeft: left = true
            default: left = false
            }
            heading = left ? -42 : 42
            switch symbol {
            case .forkLeft, .forkRight: heading = left ? -33 : 33
            case .exitLeft, .exitRight: heading = left ? -36 : 36
            default: break
            }
            tip = ray(heading, radius: 42, center: joint)
            path.move(to: stem)
            path.addQuadCurve(to: tip, control: CGPoint(x: 0, y: 5))
        case .mergeLeft, .mergeRight:
            let left = if case .mergeLeft = symbol { true } else { false }
            let side: CGFloat = left ? 1 : -1
            stroke(context, from: stem, to: CGPoint(x: 0, y: -8), color: road, width: 6.5)
            path.move(to: CGPoint(x: side * 25, y: stem.y))
            path.addCurve(to: CGPoint(x: 0, y: -16), control1: CGPoint(x: side * 22, y: 5),
                          control2: CGPoint(x: 0, y: 7))
            path.addLine(to: tip)
        case let .uTurn(left):
            let side: CGFloat = left ? -1 : 1
            heading = 180
            tip = CGPoint(x: side * 19, y: 24)
            path.move(to: CGPoint(x: -side * 19, y: stem.y))
            path.addLine(to: CGPoint(x: -side * 19, y: -10))
            path.addCurve(to: CGPoint(x: side * 19, y: -10), control1: CGPoint(x: -side * 19, y: -37),
                          control2: CGPoint(x: side * 19, y: -37))
            path.addLine(to: tip)
        case .straight:
            path.move(to: stem)
            path.addLine(to: tip)
        case .unknown, .roundabout:
            let box = CGRect(x: -10, y: -10, width: 20, height: 20)
            context.stroke(Path(ellipseIn: box), with: .color(route), lineWidth: 4)
            return
        }
        context.stroke(path, with: .color(route), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        arrow(context, tip: tip, heading: heading)
    }

    private func roundabout(_ layout: RouteJunctionStep.RoundaboutLayout?, clockwise: Bool?,
                             in context: GraphicsContext) {
        let center = CGPoint(x: 0, y: -3)
        let radius: CGFloat = 18
        let weight: CGFloat = layout?.twoLanes == true ? 10 : 7
        let box = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.stroke(Path(ellipseIn: box), with: .color(road), lineWidth: weight)
        if layout?.twoLanes == true {
            context.stroke(Path(ellipseIn: box), with: .color(Color(white: 0.19)),
                           style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        guard let layout else {
            stroke(context, from: ray(180, radius: radius + 10, center: center), to: ray(180, radius: radius, center: center),
                   color: route, width: 7.5)
            if let clockwise {
                let angle = clockwise ? 253.0 : 107.0
                var path = Path()
                path.addArc(center: center, radius: radius, startAngle: .degrees(90),
                            endAngle: .degrees(angle - 90), clockwise: !clockwise)
                drawRoundaboutRoute(path, tip: ray(angle, radius: radius, center: center),
                                    heading: angle + (clockwise ? 90 : -90), in: context)
            }
            return
        }

        func roadAngle(_ degrees: Double) -> Double {
            let axis = (degrees / 90).rounded() * 90
            return abs(degrees - axis) <= 8 ? axis : degrees
        }

        func sweep(to angle: Double, from entry: Double) -> Double {
            let delta = RouteJunctionStep.wrapped((angle - entry) * (layout.clockwise ? 1 : -1))
            return delta < 0 ? delta + 360 : delta
        }

        let entrance = layout.arms[layout.entrance]
        let exit = layout.arms[layout.departure]
        let ringSweep = sweep(to: exit.connection, from: entrance.connection)
        let roadSweep = sweep(to: roadAngle(exit.outward), from: 180)
        // Near the entrance, the arm's bearing can wrap to the other side of the ring.
        let exitSweep = min(337, max(23, abs(roadSweep - ringSweep) > 180 ? ringSweep : roadSweep))
        let exitAngle = 180 + (layout.clockwise ? exitSweep : -exitSweep)
        var drawnAngles = [180.0, exitAngle]
        for index in layout.alternativeExits {
            let angle = roadAngle(layout.arms[index].outward)
            guard drawnAngles.allSatisfy({ abs(RouteJunctionStep.wrapped(angle - $0)) >= 14 }) else { continue }
            stroke(context, from: ray(angle, radius: radius, center: center),
                   to: ray(angle, radius: radius + 12, center: center), color: road, width: weight)
            drawnAngles.append(angle)
        }

        let tip = ray(exitAngle, radius: radius + 20, center: center)
        var path = Path()
        path.move(to: ray(180, radius: radius + 10, center: center))
        path.addLine(to: ray(180, radius: radius, center: center))
        path.addArc(center: center, radius: radius, startAngle: .degrees(90),
                    endAngle: .degrees(exitAngle - 90), clockwise: !layout.clockwise)
        path.addLine(to: tip)
        drawRoundaboutRoute(path, tip: tip, heading: exitAngle, in: context)
    }

    private func drawRoundaboutRoute(_ path: Path, tip: CGPoint, heading: Double, in context: GraphicsContext) {
        let style = StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round)
        context.stroke(path, with: .color(route), style: style)
        if roundaboutProgress > 0 {
            let completed = path.trimmedPath(from: 0, to: min(1, roundaboutProgress))
            context.stroke(completed, with: .color(Color(uiColor: .systemGreen)), style: style)
        }
        arrow(context, tip: tip, heading: heading, color: roundaboutProgress >= 1 ? Color(uiColor: .systemGreen) : route)
    }

    private func ray(_ heading: Double, radius: CGFloat, center: CGPoint) -> CGPoint {
        let angle = heading * .pi / 180
        return CGPoint(x: center.x + sin(angle) * radius, y: center.y - cos(angle) * radius)
    }

    private func stroke(_ context: GraphicsContext, from start: CGPoint, to end: CGPoint,
                        color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    private func arrow(_ context: GraphicsContext, tip: CGPoint, heading: Double, color: Color? = nil) {
        var path = Path()
        path.move(to: ray(heading + 141, radius: 14, center: tip))
        path.addLine(to: tip)
        path.addLine(to: ray(heading - 141, radius: 14, center: tip))
        context.stroke(path, with: .color(color ?? route), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
    }

    private func dot(_ context: GraphicsContext, at point: CGPoint) {
        let bounds = CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)
        context.fill(Path(ellipseIn: bounds), with: .color(route))
    }
}
