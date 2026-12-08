import SwiftUI
import UIKit

struct SpeechParticleField: UIViewRepresentable {
    let waveform: [Float]
    let spectrum: [Float]
    let transcript: String
    let highlightedPlace: String
    let textSize: CGFloat
    let accent: Color
    let isListening: Bool
    var displayFontTop: CGFloat = 14

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> UIView {
        SpeechParticleView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let view = uiView as? SpeechParticleView else { return }
        view.update(
            waveform: waveform,
            spectrum: spectrum,
            text: .init(transcript: transcript, place: highlightedPlace, size: textSize, top: displayFontTop),
            accent: UIColor(accent),
            dark: colorScheme == .dark,
            isListening: isListening,
            reduceMotion: reduceMotion
        )
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        (uiView as? SpeechParticleView)?.stop()
    }
}

@MainActor
private final class SpeechParticleView: UIView {
    private static let shades = 11
    private static let rows = 13
    private static let pitch: CGFloat = 4.15
    private static let compactSquare: CGFloat = 1.55
    private static let brightSquare: CGFloat = 2.00
    private static let flightBudget = 176
    private static let trailOffsets: [Double] = [0.012, 0.023, 0.034]
    private static let trailOpacities: [CGFloat] = [0.33, 0.21, 0.11]
    private static let grain: [CGFloat] = {
        var seed: UInt64 = 184_307
        return (0..<1_024).map { _ in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(seed >> 48) / 65_535
        }
    }()

    private let neutralLayers = (0..<shades).map { _ in CAShapeLayer() }
    private let accentLayers = (0..<shades).map { _ in CAShapeLayer() }
    private let lowGridHalo = CALayer()
    private let brightGridHalo = CALayer()
    private let neutralHalo = CALayer()
    private let accentHalo = CALayer()
    private let caption = SpeechCaptionView()
    private let particleLayer = CALayer()
    private var displayLink: CADisplayLink?
    private var samples: [Float] = []
    private var frequencyBands: [Float] = []
    private var averageBands: [Float] = []
    private var columnX: [CGFloat] = []
    private var gaussian: [CGFloat] = []
    private var levels: [CGFloat] = []
    private var targets: [CGFloat] = []
    private var streams: [GlyphStream] = []
    private var text: CaptionInput?
    private var previouslyAppliedText: CaptionInput?
    private var captionNeedsUpdate = false
    private var lastFrameTime: CFTimeInterval = 0
    private var accent = UIColor.systemOrange
    private var dark = false
    private var isListening = false
    private var reduceMotion = false

    private var particlesEnabled: Bool { isListening && !reduceMotion }

    private var neutral: UIColor {
        dark ? UIColor(red: 1, green: 0.99, blue: 0.97, alpha: 1)
            : UIColor(red: 0.42, green: 0.38, blue: 0.35, alpha: 1)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.masksToBounds = true
        layer.addSublayer(particleLayer)
        addSubview(caption)
        for halo in [lowGridHalo, brightGridHalo, neutralHalo, accentHalo] {
            halo.shadowOffset = .zero
            particleLayer.addSublayer(halo)
        }
        for dotLayer in neutralLayers + accentLayers {
            dotLayer.actions = ["path": NSNull(), "fillColor": NSNull()]
            particleLayer.addSublayer(dotLayer)
        }
        particleLayer.isHidden = true
        updateColors()
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationInactive),
            name: UIApplication.willResignActiveNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationActive),
            name: UIApplication.didBecomeActiveNotification, object: nil
        )
    }

    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        stop()
        wake()
    }

    private func createDisplayLink(for window: UIWindow) {
        let display = CADisplayLink(target: DisplayTarget(view: self), selector: #selector(DisplayTarget.tick(_:)))
        let screenRate = Float(window.windowScene?.screen.maximumFramesPerSecond ?? 60)
        let requestedRate = min(screenRate, 120)
        display.preferredFrameRateRange = CAFrameRateRange(
            minimum: requestedRate, maximum: requestedRate, preferred: requestedRate
        )
        display.add(to: .main, forMode: .common)
        displayLink = display
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if caption.frame != bounds { caption.frame = bounds }
        let totalSpan = min(312, max(0, bounds.width - 28))
        let columns = max(1, Int(totalSpan / Self.pitch) + 1)
        let firstX = (bounds.width - CGFloat(columns - 1) * Self.pitch) / 2
        let positions = (0..<columns).map { firstX + CGFloat($0) * Self.pitch }
        if positions != columnX {
            columnX = positions
            gaussian = positions.indices.map { index in
                let relative = columns > 1 ? 2 * CGFloat(index) / CGFloat(columns - 1) - 1 : 0
                let distance = relative / 0.35
                return exp(-0.5 * distance * distance)
            }
            targets = waveformLevels()
            levels = targets
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        particleLayer.frame = bounds
        for dotLayer in neutralLayers + accentLayers { dotLayer.frame = bounds }
        lowGridHalo.frame = bounds
        brightGridHalo.frame = bounds
        neutralHalo.frame = bounds
        accentHalo.frame = bounds
        CATransaction.commit()
        let now = CACurrentMediaTime()
        updateCaption(at: now)
        alignStreams()
        render(at: now)
        wake()
    }

    func update(waveform: [Float], spectrum: [Float], text: CaptionInput, accent: UIColor, dark: Bool,
                isListening: Bool, reduceMotion: Bool) {
        let colorsChanged = self.accent != accent || self.dark != dark
        let modeChanged = self.isListening != isListening || self.reduceMotion != reduceMotion
        captionNeedsUpdate = captionNeedsUpdate || text != self.text || colorsChanged || modeChanged
        self.text = text
        self.accent = accent
        self.dark = dark
        self.isListening = isListening
        self.reduceMotion = reduceMotion
        particleLayer.isHidden = !particlesEnabled

        if particlesEnabled, samples != waveform || frequencyBands != spectrum || modeChanged {
            samples = waveform
            frequencyBands = spectrum
            updateSpectrumAverage()
            targets = waveformLevels()
        }
        if colorsChanged { updateColors() }
        let now = CACurrentMediaTime()
        updateCaption(at: now)
        if !particlesEnabled {
            samples.removeAll()
            frequencyBands.removeAll()
            averageBands.removeAll()
            targets = Array(repeating: 0, count: columnX.count)
            levels = targets
            streams.removeAll()
            stop()
        } else if colorsChanged || modeChanged {
            render(at: now)
        }
        wake()
    }

    private func updateCaption(at now: CFTimeInterval) {
        guard captionNeedsUpdate, let text, caption.bounds.width > 32, !caption.bounds.isEmpty else { return }
        captionNeedsUpdate = false
        let previous = previouslyAppliedText?.transcript ?? ""
        previouslyAppliedText = text
        if !text.transcript.utf16.starts(with: previous.utf16) {
            streams.removeAll()
            caption.clearReveals()
        }
        caption.isHidden = text.transcript.isEmpty
        if caption.textContainerInset.top != text.top {
            var insets = caption.textContainerInset
            insets.top = text.top
            caption.textContainerInset = insets
        }
        let outline = caption.update(transcript: text.transcript, highlightedPlace: text.place,
                                     textSize: text.size, accent: accent, dark: dark, isListening: isListening,
                                     animated: particlesEnabled, at: now)
        guard particlesEnabled else { return }
        streams.removeAll { now >= $0.end }
        alignStreams()
        if !outline.isEmpty { appendStreams(outline, at: now) }
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTime = 0
    }

    @objc private func applicationInactive() {
        displayLink?.isPaused = true
        lastFrameTime = 0
    }

    @objc private func applicationActive() {
        wake()
    }

    private func wake() {
        guard particlesEnabled, let window else { return }
        let moving = !streams.isEmpty || caption.hasPendingReveal || zip(levels, targets).contains { abs($0 - $1) > 0.002 }
        let active = UIApplication.shared.applicationState == .active
        if active, displayLink == nil { createDisplayLink(for: window) }
        displayLink?.isPaused = !active || !moving
    }

    private func displayFrame(at timestamp: CFTimeInterval) {
        let delta = lastFrameTime > 0 ? min(0.05, timestamp - lastFrameTime) : 1.0 / 120
        lastFrameTime = timestamp
        let rise = CGFloat(1 - exp(-delta / 0.045))
        let fall = CGFloat(1 - exp(-delta / 0.10))
        for index in levels.indices {
            let difference = targets[index] - levels[index]
            levels[index] = abs(difference) < 0.002 ? targets[index]
                : levels[index] + difference * (difference > 0 ? rise : fall)
        }
        streams.removeAll { timestamp >= $0.end }
        _ = caption.advanceReveal(at: timestamp)
        render(at: timestamp)
        wake()
        if displayLink?.isPaused == true { lastFrameTime = 0 }
    }

    private func render(at time: CFTimeInterval) {
        guard particlesEnabled, !columnX.isEmpty else { return }
        var paths = Paths()
        let retiring = drawStreams(at: time, paths: &paths)

        for (column, x) in columnX.enumerated() {
            let sample = levels[column]
            let ceiling = columnHeight(column)
            for row in 0...min(Self.rows - 1, Int(ceil(ceiling))) {
                let coverage = row == 0 ? 1 : min(1, max(0, ceiling - CGFloat(row - 1)))
                let cellID = column * Self.rows + row
                guard !retiring.contains(cellID) else { continue }
                let grain = Self.grainValue(cellID)
                let side = Self.side(for: cellID)
                let isEdge = row > 0 && ceiling - CGFloat(row) < 0.44
                let isBright = !isEdge && side == Self.brightSquare && (row > 0 || sample > 0.25)
                let opacity: CGFloat
                if row == 0 {
                    let baseline = (0.11 + grain * 0.06) * (0.52 + 0.48 * gaussian[column])
                    opacity = baseline + sample * (isBright ? 0.65 : 0.32) * gaussian[column]
                } else {
                    let tier: CGFloat = isEdge ? 0.32 : (isBright ? 0.96 : 0.53)
                    opacity = tier * coverage * (0.8 + 0.2 * sample)
                }
                let point = CGPoint(x: x, y: baselineY - CGFloat(row) * Self.pitch)
                paths.add(point, side: side, opacity: opacity)
                paths.addGridHalo(point, side: side, opacity: opacity, bright: isBright)
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shade in 0..<Self.shades {
            setPath(paths.neutral[shade], on: neutralLayers[shade])
            setPath(paths.accent[shade], on: accentLayers[shade])
        }
        setHalo(lowGridHalo, path: paths.lowGridHalo, radius: 1.05, opacity: 0.25)
        setHalo(brightGridHalo, path: paths.brightGridHalo, radius: 1.55, opacity: 0.53)
        setHalo(neutralHalo, path: paths.neutralHalo, radius: paths.haloRadius, opacity: 0.40)
        setHalo(accentHalo, path: paths.accentHalo, radius: paths.haloRadius, opacity: 0.47)
        CATransaction.commit()
    }

    private func drawStreams(at time: CFTimeInterval, paths: inout Paths) -> Set<Int> {
        var retiring: Set<Int> = []
        let lastTrailOffset = Self.trailOffsets.last ?? 0
        for index in streams.indices {
            let elapsed = time - streams[index].start
            guard elapsed >= streams[index].timing.stagger else { continue }
            for flightIndex in streams[index].flights.indices {
                let flight = streams[index].flights[flightIndex]
                guard elapsed >= flight.launch else { continue }
                let source = flight.origin ?? origin(for: flight)
                if flight.origin == nil { streams[index].flights[flightIndex].origin = source }
                guard elapsed < flight.arrival + lastTrailOffset else { continue }
                let target = caption.viewportPoint(for: streams[index].aligned(flight.destination))
                if flight.path?.end != target, isVisible(target) {
                    streams[index].flights[flightIndex].path = FlightPath(from: source.point, to: target, bend: flight.bend)
                }
            }
            let stream = streams[index]
            let dissolve = min(1, max(0, (elapsed - stream.timing.revealStart) /
                (stream.timing.end - stream.timing.revealStart)))
            for flight in stream.flights {
                guard let origin = flight.origin else { continue }
                let destination = caption.viewportPoint(for: stream.aligned(flight.destination))
                guard isVisible(destination) else { continue }
                let pace = (elapsed - flight.launch) / (flight.arrival - flight.launch)
                if pace < 1 {
                    guard let path = flight.path else { continue }
                    if pace < 0.22 { retiring.insert(origin.cell) }
                    let point = path.point(atProgress: pace)
                    let opacity = 0.87 + 0.11 * CGFloat(1 - pace)
                    paths.add(point, side: origin.side, opacity: opacity, accent: stream.isAccent)
                    paths.addHalo(point, side: origin.side, accent: stream.isAccent, radius: 1.1, opacity: opacity)
                } else {
                    let opacity = 1 - CGFloat(dissolve * dissolve * (3 - 2 * dissolve))
                    // Glow broadens as the sharp squares subside into the settled glyph.
                    paths.add(destination, side: origin.side, opacity: opacity * (1 - 0.46 * CGFloat(dissolve)),
                              accent: stream.isAccent)
                    paths.addHalo(destination, side: origin.side, accent: stream.isAccent,
                                  radius: 1.1 + 2.65 * CGFloat(dissolve), opacity: opacity)
                }
                guard let path = flight.path else { continue }
                for (tap, lag) in Self.trailOffsets.enumerated() {
                    let trail = (elapsed - lag - flight.launch) / (flight.arrival - flight.launch)
                    guard trail > 0, trail < 1 else { continue }
                    let point = path.point(atProgress: trail)
                    paths.add(point, side: Self.compactSquare, opacity: Self.trailOpacities[tap], accent: stream.isAccent)
                }
            }
        }
        return retiring
    }

    private func setHalo(_ halo: CALayer, path: CGPath, radius: CGFloat, opacity: Float) {
        halo.shadowPath = path.isEmpty ? nil : path
        halo.shadowRadius = radius
        halo.shadowOpacity = path.isEmpty ? 0 : opacity
    }

    private func setPath(_ path: CGPath, on layer: CAShapeLayer) {
        if path.isEmpty {
            if layer.path != nil { layer.path = nil }
        } else {
            layer.path = path
        }
    }

    private func isVisible(_ center: CGPoint) -> Bool {
        bounds.insetBy(dx: 1, dy: 1).contains(center)
    }

    private func appendStreams(_ outline: [SpeechCaptionView.Point], at time: CFTimeInterval) {
        let grouped = Dictionary(grouping: outline, by: \.glyphOrder).sorted { $0.key < $1.key }
        guard let first = grouped.first?.value.first else { return }
        let firstLaunch = time + first.timing.stagger
        let stillFlying = streams.filter { $0.start + $0.timing.stagger + SpeechGlyphTiming.gather > firstLaunch }
            .reduce(0) { $0 + $1.flights.count }
        var available = max(grouped.count * 6, Self.flightBudget - stillFlying)

        let heights = levels.indices.map { columnHeight($0) }
        let crestThreshold = max(1.1, (heights.max() ?? 0) * 0.48)
        let crest = heights.indices.filter { heights[$0] >= crestThreshold }
        let columns = crest.isEmpty ? gaussian.indices.filter { gaussian[$0] >= 0.57 } : crest
        guard !columns.isEmpty else { return }

        for (index, group) in grouped.enumerated() {
            guard let glyph = group.value.first else { continue }
            let quota = min(group.value.count, 112, available / (grouped.count - index))
            guard quota > 0 else { continue }
            available -= quota
            let flights = (0..<quota).map { sample -> Flight in
                let targetIndex = (2 * sample + 1) * group.value.count / (2 * quota)
                let target = group.value[targetIndex]
                let grain = Self.grainValue(sample * 17 + glyph.characterRange.location * 37)
                let column = columns[min(columns.count - 1, Int(grain * CGFloat(columns.count)))]
                let rank = (Double(sample) + Double(grain)) / Double(quota)
                return Flight(
                    column: column, depth: sample % 5 == 0 ? 2 : sample % 2,
                    destination: target.center, bend: (grain - 0.5) * (sample % 7 == 0 ? 62 : 39),
                    launch: glyph.timing.stagger + rank * 0.105,
                    arrival: glyph.timing.stagger + SpeechGlyphTiming.gather - (1 - rank) * 0.048
                )
            }
            streams.append(GlyphStream(start: time, timing: glyph.timing, range: glyph.characterRange,
                                       originalFrame: glyph.glyphFrame, glyphFrame: glyph.glyphFrame,
                                       isAccent: glyph.isAccent, flights: flights))
        }
    }

    private func alignStreams() {
        guard !streams.isEmpty, let text else { return }
        let place = text.place.isEmpty ? nil : text.transcript.range(of: text.place, options: [.backwards, .literal])
        let placeRange = place.map { NSRange($0, in: text.transcript) }
        let length = caption.textStorage.length
        let manager = caption.layoutManager
        let container = caption.textContainer
        manager.ensureLayout(for: container)
        streams = streams.compactMap { active in
            guard NSMaxRange(active.range) <= length else { return nil }
            let glyphs = manager.glyphRange(forCharacterRange: active.range, actualCharacterRange: nil)
            let frame = manager.boundingRect(forGlyphRange: glyphs, in: container)
            guard !frame.isEmpty else { return nil }
            var aligned = active
            aligned.glyphFrame = frame
            aligned.isAccent = placeRange.map { NSIntersectionRange($0, active.range).length > 0 } ?? false
            return aligned
        }
    }

    private func origin(for flight: Flight) -> Origin {
        let column = min(flight.column, columnX.count - 1)
        let top = Int(columnHeight(column) + 0.74)
        let row = max(0, top - flight.depth)
        let id = column * Self.rows + row
        return Origin(cell: id, point: CGPoint(x: columnX[column], y: baselineY - CGFloat(row) * Self.pitch),
                      side: Self.side(for: id))
    }

    private static func grainValue(_ index: Int) -> CGFloat { grain[index % grain.count] }

    private static func side(for id: Int) -> CGFloat {
        grainValue(id) >= 0.58 ? brightSquare : compactSquare
    }

    private var baselineY: CGFloat { max(0, bounds.height - 9) }

    private func columnHeight(_ column: Int) -> CGFloat {
        CGFloat(Self.rows - 1) * levels[column]
    }

    private func updateSpectrumAverage() {
        let bands = frequencyBands.map { $0.isFinite ? min(1, max(0, $0)) : 0 }
        guard let peak = bands.max(), peak > 0.28 else { return }
        let normalized = bands.map { $0 / peak }
        if averageBands.count == normalized.count {
            for index in normalized.indices {
                averageBands[index] = 0.89 * averageBands[index] + 0.11 * normalized[index]
            }
        } else {
            averageBands = normalized
        }
    }

    private func waveformLevels() -> [CGFloat] {
        guard particlesEnabled, !samples.isEmpty else { return Array(repeating: 0, count: columnX.count) }
        let envelope = AudioProfile(samples)
        let spectrum = AudioProfile(frequencyBands)
        let averageSpectrum = AudioProfile(averageBands)
        let volume = min(0.90, 1.13 * (0.78 * envelope.rms + 0.22 * envelope.peak))
        let spectralStrength = min(1, spectrum.peak * 4)
        // Follow shifts in voice tone while discounting a persistent spectral tilt.
        let spectralBias = spectrum.bias - 0.85 * averageSpectrum.bias
        let center = max(-0.21, min(0.21, 0.46 * envelope.bias + 0.18 * spectralBias * spectralStrength))
        return columnX.indices.map { index in
            let position = AudioProfile.position(of: index, count: columnX.count)
            let envelopeDetail = envelope.detail(at: position / 0.82, sensitivity: 3.5)
            let spectralPosition = position / 0.70
            let spectralDetail = spectrum.detail(at: spectralPosition) - 0.85 * averageSpectrum.detail(at: spectralPosition)

            // Let local peaks and dips shape the mound within a soft, centrally weighted envelope.
            let detail = 1 + 0.50 * envelopeDetail + 0.30 * spectralDetail * spectralStrength
            let relative = (position - center) / 0.39
            let bell = exp(-0.5 * relative * relative)
            let edge = min(1, (1 - abs(position)) / 0.26)
            let taper = edge * edge * (3 - 2 * edge)
            return min(1, volume * bell * taper * detail)
        }
    }

    private struct AudioProfile {
        private let values: [CGFloat]
        private let mean: CGFloat
        let peak: CGFloat
        let rms: CGFloat
        let bias: CGFloat

        init(_ samples: [Float]) {
            let levels = samples.map { $0.isFinite ? CGFloat(min(1, max(0, $0))) : 0 }
            values = levels.indices.map { index in
                0.18 * levels[max(0, index - 1)] + 0.64 * levels[index] + 0.18 * levels[min(levels.count - 1, index + 1)]
            }
            let count = CGFloat(max(1, levels.count))
            mean = values.reduce(0, +) / count
            peak = levels.max() ?? 0
            var power: CGFloat = 0
            var weightedPower: CGFloat = 0
            for (index, level) in levels.enumerated() {
                let squared = level * level
                power += squared
                weightedPower += squared * Self.position(of: index, count: levels.count)
            }
            rms = sqrt(power / count)
            bias = power > 0 ? weightedPower / power : 0
        }

        static func position(of index: Int, count: Int) -> CGFloat {
            count > 1 ? 2 * CGFloat(index) / CGFloat(count - 1) - 1 : 0
        }

        func detail(at position: CGFloat, sensitivity: CGFloat = 1) -> CGFloat {
            guard mean > 0.001 else { return 0 }
            let offset = (min(1, max(-1, position)) + 1) * 0.5 * CGFloat(values.count - 1)
            let first = Int(offset)
            let second = min(first + 1, values.count - 1)
            let local = values[first] + (values[second] - values[first]) * (offset - CGFloat(first))
            return min(0.90, max(-0.80, sensitivity * (local - mean) / max(0.20, mean)))
        }
    }

    private func updateColors() {
        for shade in 0..<Self.shades {
            let opacity = CGFloat(shade + 1) / CGFloat(Self.shades)
            neutralLayers[shade].fillColor = neutral.withAlphaComponent(opacity).cgColor
            accentLayers[shade].fillColor = accent.withAlphaComponent(opacity).cgColor
        }
        lowGridHalo.shadowColor = neutral.cgColor
        brightGridHalo.shadowColor = neutral.cgColor
        neutralHalo.shadowColor = neutral.cgColor
        accentHalo.shadowColor = accent.cgColor
    }

    struct CaptionInput: Equatable {
        let transcript: String
        let place: String
        let size: CGFloat
        let top: CGFloat
    }

    private struct GlyphStream {
        let start: CFTimeInterval
        let timing: SpeechGlyphTiming
        let range: NSRange
        let originalFrame: CGRect
        var glyphFrame: CGRect
        var isAccent: Bool
        var flights: [Flight]

        var end: CFTimeInterval { start + timing.end }

        func aligned(_ point: CGPoint) -> CGPoint {
            CGPoint(x: glyphFrame.minX + (point.x - originalFrame.minX) * glyphFrame.width / originalFrame.width,
                    y: glyphFrame.minY + (point.y - originalFrame.minY) * glyphFrame.height / originalFrame.height)
        }
    }

    private struct Flight {
        let column: Int
        let depth: Int
        let destination: CGPoint
        let bend: CGFloat
        let launch: Double
        let arrival: Double
        var origin: Origin?
        var path: FlightPath?
    }

    private struct FlightPath {
        private static let samples = 12

        let end: CGPoint
        private let source: CGPoint
        private let lift: CGPoint
        private let reach: CGPoint
        private var lengths: [CGFloat] = [0]

        init(from source: CGPoint, to end: CGPoint, bend: CGFloat) {
            self.source = source
            self.end = end
            let rise = max(14, source.y - end.y)
            lift = CGPoint(x: source.x + bend, y: source.y - rise * 0.53)
            reach = CGPoint(x: end.x + (source.x - end.x) * 0.33 + bend * 0.38, y: end.y + rise * 0.10)

            // Sample distance along the curve once, so easing controls how far the particle travels.
            lengths.reserveCapacity(Self.samples + 1)
            var previous = source
            var length: CGFloat = 0
            for index in 1...Self.samples {
                let next = point(atParameter: CGFloat(index) / CGFloat(Self.samples))
                length += hypot(next.x - previous.x, next.y - previous.y)
                lengths.append(length)
                previous = next
            }
        }

        func point(atProgress progress: Double) -> CGPoint {
            let p = CGFloat(progress)
            let eased = 0.80 * p + 0.20 * p * p * (3 - 2 * p)
            let distance = lengths[Self.samples] * eased
            let upper = lengths.dropFirst().firstIndex { $0 >= distance } ?? Self.samples
            let lower = upper - 1
            let span = lengths[upper] - lengths[lower]
            let fraction = span > 0 ? (distance - lengths[lower]) / span : 0
            return point(atParameter: (CGFloat(lower) + fraction) / CGFloat(Self.samples))
        }

        private func point(atParameter t: CGFloat) -> CGPoint {
            let inverse = 1 - t
            let a = inverse * inverse * inverse
            let b = 3 * inverse * inverse * t
            let c = 3 * inverse * t * t
            let d = t * t * t
            return CGPoint(
                x: a * source.x + b * lift.x + c * reach.x + d * end.x,
                y: a * source.y + b * lift.y + c * reach.y + d * end.y
            )
        }
    }

    private struct Origin {
        let cell: Int
        let point: CGPoint
        let side: CGFloat
    }

    @MainActor
    private final class DisplayTarget: NSObject {
        weak var view: SpeechParticleView?

        init(view: SpeechParticleView) {
            self.view = view
        }

        @objc func tick(_ displayLink: CADisplayLink) {
            view?.displayFrame(at: displayLink.timestamp)
        }
    }

    @MainActor
    private struct Paths {
        let neutral = (0..<SpeechParticleView.shades).map { _ in CGMutablePath() }
        let accent = (0..<SpeechParticleView.shades).map { _ in CGMutablePath() }
        let lowGridHalo = CGMutablePath()
        let brightGridHalo = CGMutablePath()
        let neutralHalo = CGMutablePath()
        let accentHalo = CGMutablePath()
        var haloRadius: CGFloat = 1.1

        func add(_ center: CGPoint, side: CGFloat, opacity: CGFloat, accent isAccent: Bool = false) {
            let shade = Int((opacity * CGFloat(SpeechParticleView.shades)).rounded()) - 1
            guard shade >= 0 else { return }
            let path = (isAccent ? accent : neutral)[min(shade, SpeechParticleView.shades - 1)]
            path.addRect(Self.square(at: center, side: side))
        }

        func addGridHalo(_ center: CGPoint, side: CGFloat, opacity: CGFloat, bright: Bool) {
            guard opacity >= 0.07 else { return }
            (bright ? brightGridHalo : lowGridHalo).addRect(Self.square(at: center, side: side * sqrt(opacity)))
        }

        mutating func addHalo(_ center: CGPoint, side: CGFloat, accent isAccent: Bool, radius: CGFloat, opacity: CGFloat) {
            guard opacity >= 0.03 else { return }
            haloRadius = max(haloRadius, radius)
            (isAccent ? accentHalo : neutralHalo)
                .addRect(Self.square(at: center, side: side * sqrt(opacity)))
        }

        private static func square(at center: CGPoint, side: CGFloat) -> CGRect {
            CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        }
    }
}
