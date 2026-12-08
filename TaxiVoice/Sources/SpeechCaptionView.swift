import UIKit

struct SpeechGlyphTiming {
    static let gather: TimeInterval = 0.235
    static let diffusion: TimeInterval = 0.29
    static let fadeLag: TimeInterval = 0.055
    static let glyphStagger: TimeInterval = 0.052

    let stagger: TimeInterval

    var revealStart: TimeInterval { stagger + Self.gather + Self.fadeLag }
    var end: TimeInterval { stagger + Self.gather + Self.diffusion }
}

@MainActor
final class SpeechCaptionView: UITextView {
    struct Point {
        let center: CGPoint
        let isAccent: Bool
        let glyphOrder: Int
        let timing: SpeechGlyphTiming
        let characterRange: NSRange
        let glyphFrame: CGRect
    }

    private struct Appearance: Equatable {
        let transcript: String
        let place: String
        let textSize: CGFloat
        let accent: UIColor
        let usesWarmGray: Bool

        var ordinaryInk: UIColor {
            usesWarmGray ? UIColor(red: 0.80, green: 0.77, blue: 0.73, alpha: 1) : .secondaryLabel
        }

        var placeRange: NSRange? {
            guard !place.isEmpty, let range = transcript.range(of: place, options: [.backwards, .literal]) else {
                return nil
            }
            return NSRange(range, in: transcript)
        }
    }

    private struct Reveal {
        var range: NSRange
        let start: TimeInterval
        let timing: SpeechGlyphTiming
        var opacityStep = -1
    }

    private struct Revision {
        let replaced: NSRange
        let inserted: Range<String.Index>

        init(from previous: String, to current: String) {
            // Retained ranges are UTF-16 offsets, so canonically equivalent spellings can still be edits.
            let sameHead = zip(previous, current).prefix { $0.0.utf16.elementsEqual($0.1.utf16) }.count
            let previousTail = previous.dropFirst(sameHead)
            let currentTail = current.dropFirst(sameHead)
            let sameTail = zip(previousTail.reversed(), currentTail.reversed())
                .prefix { $0.0.utf16.elementsEqual($0.1.utf16) }.count

            let oldChange = previousTail.dropLast(sameTail)
            replaced = NSRange(oldChange.startIndex..<oldChange.endIndex, in: previous)
            let newChange = currentTail.dropLast(sameTail)
            inserted = newChange.startIndex..<newChange.endIndex
        }

        func keeping(_ reveal: Reveal, insertedLength: Int) -> Reveal? {
            if NSMaxRange(reveal.range) <= replaced.location { return reveal }
            guard reveal.range.location >= NSMaxRange(replaced) else { return nil }
            var shifted = reveal
            shifted.range.location += insertedLength - replaced.length
            return shifted
        }
    }

    private var appearance: Appearance?
    private var accentRange: NSRange?
    private var reveals: [Reveal] = []

    var hasPendingReveal: Bool { !reveals.isEmpty }

    init() {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        super.init(frame: .zero, textContainer: container)

        textContainerInset = UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        backgroundColor = .clear
        isOpaque = false
        isEditable = false
        isSelectable = true
        isScrollEnabled = true
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        accessibilityIdentifier = "pickup-transcript"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(
        transcript: String, highlightedPlace: String, textSize: CGFloat, accent: UIColor,
        dark: Bool, isListening: Bool, animated: Bool, at time: TimeInterval
    ) -> [Point] {
        let next = Appearance(transcript: transcript, place: highlightedPlace, textSize: textSize, accent: accent,
                              usesWarmGray: dark)
        let shouldReveal = isListening && animated
        let previous = appearance?.transcript ?? ""
        let textChanged = !previous.utf16.elementsEqual(transcript.utf16)
        guard appearance != next || textChanged else {
            if !shouldReveal { clearReveals() }
            return []
        }

        let revision = textChanged ? Revision(from: previous, to: transcript) : nil
        let place = next.placeRange
        let offset = contentOffset
        let followsEnd = offset.y >= maximumOffsetY - 12
        let ready = reveals.filter { time - $0.start < $0.timing.end }
            .map { Reveal(range: $0.range, start: $0.start, timing: $0.timing) }
        reveals.removeAll()

        appearance = next
        accentRange = place
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 8
        let caption = NSMutableAttributedString(string: transcript, attributes: [
            .font: UIFont.systemFont(ofSize: textSize),
            .foregroundColor: next.ordinaryInk,
            .paragraphStyle: paragraph,
        ])
        if let place {
            caption.addAttributes([
                .font: UIFont.systemFont(ofSize: textSize * 1.16, weight: .semibold),
                .foregroundColor: accent,
            ], range: place)
        }
        textStorage.setAttributedString(caption)
        accessibilityLabel = transcript
        isAccessibilityElement = !transcript.isEmpty
        layoutManager.ensureLayout(for: textContainer)
        layoutIfNeeded()

        if !isTracking, !isDecelerating {
            let limit = maximumOffsetY
            let y = isListening && textChanged && followsEnd ? limit : min(limit, max(0, offset.y))
            if abs(contentOffset.y - y) > 0.5 {
                setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }

        guard shouldReveal else { return [] }
        guard let revision else {
            reveals = ready
            advanceReveal(at: time)
            return []
        }

        let changed = NSRange(revision.inserted, in: transcript)
        reveals = ready.compactMap { revision.keeping($0, insertedLength: changed.length) }
        let lastScheduledGlyph = reveals.map { $0.start + $0.timing.stagger }.max() ?? -.infinity
        let firstStagger = max(0, lastScheduledGlyph + SpeechGlyphTiming.glyphStagger - time)
        let indices = transcript[revision.inserted].indices.filter { !transcript[$0].isWhitespace }.suffix(12)
        var sampled: Set<NSRange> = []
        var outline: [Point] = []
        var glyphOrder = 0
        let viewport = CGRect(origin: .zero, size: bounds.size)
        for index in indices {
            let characters = NSRange(index..<transcript.index(after: index), in: transcript)
            var covered = NSRange()
            let glyphs = layoutManager.glyphRange(forCharacterRange: characters, actualCharacterRange: &covered)
            guard glyphs.length > 0, covered.length > 0,
                  NSIntersectionRange(changed, covered) == covered,
                  sampled.insert(glyphs).inserted else { continue }

            let glyphBounds = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            let frame = CGRect(origin: viewportPoint(for: glyphBounds.origin), size: glyphBounds.size)
            guard viewport.intersects(frame) else { continue }
            let isAccent = place.map { NSIntersectionRange(covered, $0).length > 0 } ?? false

            let alpha = captionColor(at: covered.location).resolvedColor(with: traitCollection).cgColor.alpha
            let threshold = UInt8(max(1, (96 * alpha).rounded()))
            // Sample the visible ink before changing its opacity, then reveal it in place.
            let points = contour(for: glyphs, in: glyphBounds, threshold: threshold)
                .filter { viewport.contains(viewportPoint(for: $0)) }
            guard !points.isEmpty else { continue }
            let timing = SpeechGlyphTiming(stagger: firstStagger + Double(glyphOrder) * SpeechGlyphTiming.glyphStagger)
            outline.append(contentsOf: points.map {
                Point(center: $0, isAccent: isAccent, glyphOrder: glyphOrder, timing: timing,
                      characterRange: covered, glyphFrame: glyphBounds)
            })
            reveals.append(Reveal(range: covered, start: time, timing: timing))
            glyphOrder += 1
        }

        advanceReveal(at: time)
        return outline
    }

    @discardableResult
    func advanceReveal(at time: TimeInterval) -> Bool {
        guard hasPendingReveal else { return false }
        var colors: [(range: NSRange, value: UIColor)] = []
        reveals = reveals.compactMap { pending in
            var reveal = pending
            let fadeDuration = reveal.timing.end - reveal.timing.revealStart
            let progress = min(1, max(0, (time - reveal.start - reveal.timing.revealStart) / fadeDuration))
            if progress == 1 {
                colors.append((reveal.range, captionColor(at: reveal.range.location)))
                return nil
            }
            let ease = progress * progress * (3 - 2 * progress)
            let step = Int((ease * 32).rounded())
            if step != reveal.opacityStep {
                let color = captionColor(at: reveal.range.location)
                let resolved = color.resolvedColor(with: traitCollection)
                let faded = resolved.withAlphaComponent(resolved.cgColor.alpha * CGFloat(step) / 32)
                colors.append((reveal.range, faded))
                reveal.opacityStep = step
            }
            return reveal
        }
        if !colors.isEmpty {
            textStorage.beginEditing()
            for color in colors {
                textStorage.addAttribute(.foregroundColor, value: color.value, range: color.range)
            }
            textStorage.endEditing()
        }
        return hasPendingReveal
    }

    func viewportPoint(for center: CGPoint) -> CGPoint {
        CGPoint(x: center.x + textContainerInset.left - contentOffset.x,
                y: center.y + textContainerInset.top - contentOffset.y)
    }

    private var maximumOffsetY: CGFloat {
        let usedHeight = layoutManager.usedRect(for: textContainer).maxY
        return max(0, usedHeight + textContainerInset.top + textContainerInset.bottom - bounds.height)
    }

    private func captionColor(at index: Int) -> UIColor {
        guard let appearance else { return .secondaryLabel }
        if let accentRange, NSLocationInRange(index, accentRange) { return appearance.accent }
        return appearance.ordinaryInk
    }

    func clearReveals() {
        guard hasPendingReveal else { return }
        textStorage.beginEditing()
        for reveal in reveals {
            textStorage.addAttribute(.foregroundColor, value: captionColor(at: reveal.range.location), range: reveal.range)
        }
        textStorage.endEditing()
        reveals.removeAll()
    }

    private func contour(for glyphs: NSRange, in glyphBounds: CGRect, threshold: UInt8) -> [CGPoint] {
        let bounds = glyphBounds.insetBy(dx: -2, dy: -2).integral
        let scale = 2
        guard !bounds.isEmpty, !bounds.isInfinite, bounds.width < 300, bounds.height < 300 else { return [] }
        let width = Int(bounds.width) * scale
        let height = Int(bounds.height) * scale
        guard width > 2, height > 2, width * height < 160_000 else { return [] }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes in
            let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap
            ) else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            UIGraphicsPushContext(context)
            layoutManager.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: -bounds.minX, y: -bounds.minY))
            UIGraphicsPopContext()
            return true
        }
        guard rendered else { return [] }

        let pitch = 3 * scale
        let columns = (width + pitch - 1) / pitch
        let rows = (height + pitch - 1) / pitch
        var sampled = [Int](repeating: -1, count: columns * rows)
        func alpha(_ pixel: Int) -> UInt8 { pixels[pixel * 4 + 3] }
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let pixel = y * width + x
                let cell = (y / pitch) * columns + x / pitch
                if sampled[cell] < 0, alpha(pixel) >= threshold,
                   alpha(pixel - 1) < threshold || alpha(pixel + 1) < threshold
                       || alpha(pixel - width) < threshold || alpha(pixel + width) < threshold {
                    sampled[cell] = pixel
                }
            }
        }
        return sampled.compactMap { pixel in
            guard pixel >= 0 else { return nil }
            return CGPoint(x: bounds.minX + (CGFloat(pixel % width) + 0.5) / CGFloat(scale),
                           y: bounds.minY + (CGFloat(pixel / width) + 0.5) / CGFloat(scale))
        }
    }
}
