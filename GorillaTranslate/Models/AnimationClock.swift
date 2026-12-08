import Foundation
import Combine
import QuartzCore
import SwiftUI

enum AnimationDiagnostics {
    // Both producers run on the main display-link run loop.
    nonisolated(unsafe) static var callback: ((String, Double, Double) -> Void)?
}

/// 驅動 orb 背景動畫嘅時鐘。用 CADisplayLink 同螢幕刷新同步，
/// 支援 60fps / 120fps（ProMotion）刷新率。
class AnimationClock: ObservableObject {
    @Published var elapsed: TimeInterval = 0
    var speedMultiplier: Double = 1.0
    private var lastDate: Date = .now
    private var displayLink: CADisplayLink?
    private var frameRate: Double = 60
    private var consumers: Set<UUID> = []

    func acquire(_ id: UUID) {
        consumers.insert(id)
        if displayLink == nil { start() }
    }

    func release(_ id: UUID) {
        consumers.remove(id)
        if consumers.isEmpty { stop() }
    }

    func start() {
        guard displayLink == nil else { return }
        restartDisplayLink()
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    /// 切換幀率（60／120），運行中即刻生效。
    /// 注意：iPhone 上要 Info.plist 設 CADisableMinimumFrameDurationOnPhone
    /// 先可以超過 60Hz。
    func setFrameRate(_ fps: Double) {
        guard fps != frameRate else { return }
        frameRate = fps
        if displayLink != nil {
            restartDisplayLink()
        }
    }

    private func restartDisplayLink() {
        displayLink?.invalidate()
        lastDate = .now
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: frameRate >= 120 ? 80 : min(30, Float(frameRate)),
            maximum: Float(frameRate),
            preferred: Float(frameRate)
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        AnimationDiagnostics.callback?("orbs", link.timestamp, max(link.duration, link.targetTimestamp - link.timestamp))
        let now = Date.now
        let delta = now.timeIntervalSince(lastDate) * speedMultiplier
        lastDate = now
        elapsed += delta
    }
}

/// The parking orbs keep their traveled phase when recognition changes their speed.
struct ParkingOrbMotion {
    enum Mode {
        case idle, recognizing, success
    }

    struct Sample {
        let phase: Double
        let speed: Double
        let colorMix: Double
    }

    private var mode = Mode.idle
    private var startedAt: TimeInterval = 0
    private var start = Sample(phase: 0, speed: 1, colorMix: 0)

    mutating func transition(to mode: Mode, at time: TimeInterval) {
        start = sample(at: time)
        startedAt = time
        self.mode = mode
    }

    func sample(at time: TimeInterval) -> Sample {
        let elapsed = max(0, time - startedAt)
        let speed: Ramp
        switch mode {
        case .idle: speed = Ramp(from: start.speed, to: 1, duration: 3)
        case .recognizing: speed = Ramp(from: start.speed, to: 5, duration: 3)
        case .success: speed = Ramp(from: start.speed, to: 2.6, duration: 1.8)
        }
        let success = mode == .success
        let color = Ramp(from: start.colorMix, to: success ? 1 : 0, duration: success ? 1.25 : 0.9)

        let fadeStart: TimeInterval = 3.8
        if success, elapsed > fadeStart {
            let fadeElapsed = elapsed - fadeStart
            let slowing = Ramp(from: speed.value(at: fadeStart), to: 1, duration: 3)
            let fading = Ramp(from: color.value(at: fadeStart), to: 0, duration: 3)
            return Sample(phase: start.phase + speed.integral(at: fadeStart) + slowing.integral(at: fadeElapsed),
                          speed: slowing.value(at: fadeElapsed), colorMix: fading.value(at: fadeElapsed))
        }
        return Sample(phase: start.phase + speed.integral(at: elapsed),
                      speed: speed.value(at: elapsed), colorMix: color.value(at: elapsed))
    }

    private struct Ramp {
        let from: Double
        let to: Double
        let duration: TimeInterval

        func value(at elapsed: TimeInterval) -> Double {
            let fraction = min(elapsed / duration, 1)
            return from + (to - from) * fraction * fraction * (3 - 2 * fraction)
        }

        func integral(at elapsed: TimeInterval) -> Double {
            // Integrate smoothstep so a rate change only affects future travel.
            let fraction = min(elapsed / duration, 1)
            let rampTime = fraction * duration
            let easedArea = fraction * fraction * fraction * (1 - 0.5 * fraction)
            return from * rampTime + (to - from) * duration * easedArea + to * (elapsed - rampTime)
        }
    }
}

// Ownership stays in the parent; only this small rendering surface observes ticks.
struct ClockDrivenContent<Content: View>: View {
    let clock: AnimationClock
    var running = true
    @ViewBuilder var content: (TimeInterval) -> Content
    @Environment(\.scenePhase) private var scenePhase
    @State private var consumerID = UUID()
    @State private var elapsed: TimeInterval?

    private var isRunning: Bool { running && scenePhase == .active }

    var body: some View {
        let ticks = isRunning ? clock.$elapsed.eraseToAnyPublisher()
            : Empty<TimeInterval, Never>().eraseToAnyPublisher()
        content(elapsed ?? clock.elapsed)
            .onReceive(ticks) { elapsed = $0 }
            .onAppear { sync() }
            .onChange(of: isRunning) { _, _ in sync() }
            .onDisappear { clock.release(consumerID) }
    }

    private func sync() {
        if isRunning {
            elapsed = clock.elapsed
            clock.acquire(consumerID)
        } else {
            if elapsed == nil { elapsed = clock.elapsed }
            clock.release(consumerID)
        }
    }
}

// Sweep at the original cadence; while the band is invisible, wake only for
// the next sweep instead of redrawing the same transparent layer every frame.
struct SheenTimelineSchedule: TimelineSchedule {
    var frameRate: Double = 120
    private let sweepDuration = 5.0
    private let pauses = [2.2, 4.6, 1.4, 3.4, 2.8, 5.2, 1.8]

    func state(at date: Date) -> (phase: Double, sweeping: Bool, remaining: TimeInterval) {
        let cycle = sweepDuration * Double(pauses.count) + pauses.reduce(0, +)
        var elapsed = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        if elapsed < 0 { elapsed += cycle }
        for pause in pauses {
            if elapsed < sweepDuration {
                return (elapsed / sweepDuration, true, sweepDuration - elapsed)
            }
            elapsed -= sweepDuration
            if elapsed < pause { return (1, false, pause - elapsed) }
            elapsed -= pause
        }
        return (0, true, sweepDuration)
    }

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        let interval = 1 / (mode == .lowFrequency ? min(30, frameRate) : frameRate)
        return AnySequence {
            var next = startDate
            return AnyIterator {
                let date = next
                let state = state(at: date)
                let step = state.sweeping ? min(interval, state.remaining) : state.remaining
                next = date.addingTimeInterval(max(step, 0.000_001))
                return date
            }
        }
    }
}
