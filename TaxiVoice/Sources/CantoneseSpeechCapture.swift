import AVFAudio
import Foundation
import Observation
import os
@preconcurrency import Speech

@MainActor
@Observable
final class CantoneseSpeechCapture {
    struct AudioSession {
        let activate: () throws -> Void
        let deactivate: () -> Void

        static let standalone = Self(activate: {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: .mixWithOthers)
            try session.setActive(true)
        }, deactivate: {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        })
    }

    enum Phase {
        case idle
        case requesting
        case listening
        case finishing
    }

    private(set) var phase = Phase.idle
    private(set) var transcript = ""
    private(set) var errorMessage: String?
    private(set) var readyToStopAfterSilence = false
    private(set) var inputWaveform: [Float] = []
    private(set) var inputSpectrum: [Float] = []

    @ObservationIgnored private var captureID: UUID?
    @ObservationIgnored private var recognitionID: UUID?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var tappedInput: AVAudioInputNode?
    @ObservationIgnored private var audioSessionActive = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var completedTranscript = ""
    @ObservationIgnored private var automaticallyStops = false
    @ObservationIgnored private var silence = AcousticPause()
    @ObservationIgnored private var finishContinuation: CheckedContinuation<String, Never>?
    @ObservationIgnored private var finishTimeout: Task<Void, Never>?
    private let audioSession: AudioSession

    init(audioSession: AudioSession = .standalone) {
        self.audioSession = audioSession
    }

    func start(automaticallyStops: Bool = false) async {
        guard phase == .idle, !Task.isCancelled else { return }
        let id = UUID()
        captureID = id
        phase = .requesting
        transcript = ""
        completedTranscript = ""
        errorMessage = nil
        self.automaticallyStops = automaticallyStops
        silence = AcousticPause()
        readyToStopAfterSilence = false

        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        guard isCurrentRequest(id) else { return }
        guard microphoneAllowed else {
            complete(error: "請喺設定容許使用咪高峰，然後再試。")
            return
        }

        let authorization = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status)
            }
        }
        guard isCurrentRequest(id) else { return }
        guard authorization == .authorized else {
            complete(error: "請喺設定容許語音辨識，然後再試。")
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-HK")),
              recognizer.locale.region == Locale.Region("HK"),
              let language = recognizer.locale.language.languageCode,
              language == Locale.LanguageCode("zh") || language == Locale.LanguageCode("yue"),
              recognizer.supportsOnDeviceRecognition else {
            complete(error: "呢部裝置未能喺本機辨識香港廣東話。")
            return
        }
        guard recognizer.isAvailable else {
            complete(error: "廣東話語音辨識暫時未能使用，請再試。")
            return
        }

        do {
            try audioSession.activate()
            audioSessionActive = true

            let engine = AVAudioEngine()
            self.engine = engine
            self.recognizer = recognizer
            recognizer.queue = .main
            guard AVAudioSession.sharedInstance().isInputAvailable, beginRecognition() else {
                complete(error: "未能使用咪高峰，請檢查音訊裝置後再試。")
                return
            }
            engine.prepare()
            try engine.start()
            observeAudioChanges(engine: engine, captureID: id)
            phase = .listening
        } catch {
            complete(error: "未能開啟咪高峰，請再試。")
        }
    }

    func finish() async -> String {
        guard phase == .listening, let id = captureID else { return transcript }
        phase = .finishing
        readyToStopAfterSilence = false
        inputWaveform = []
        inputSpectrum = []
        return await withCheckedContinuation { continuation in
            finishContinuation = continuation
            finishTimeout = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(1200))
                } catch {
                    return
                }
                guard let self, self.captureID == id else { return }
                self.complete()
            }
            removeTap()
            engine?.stop()
            request?.endAudio()
        }
    }

    func cancel() {
        transcript = ""
        completedTranscript = ""
        complete()
    }

    private func isCurrentRequest(_ id: UUID) -> Bool {
        guard captureID == id else { return false }
        if Task.isCancelled {
            cancel()
            return false
        }
        return true
    }

    private func beginRecognition() -> Bool {
        guard let engine, let recognizer else { return false }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let hardwareFormat = input.inputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate.isFinite, format.sampleRate > 0,
              hardwareFormat.channelCount > 0, hardwareFormat.sampleRate > 0 else { return false }

        let id = UUID()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        self.request = request
        recognitionID = id

        recognitionTask = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal == true
            let hasError = error != nil
            // The recognizer delivers task callbacks on its configured main queue.
            MainActor.assumeIsolated {
                self?.receive(text: text, isFinal: isFinal, hasError: hasError, recognitionID: id)
            }
        }

        let soundWindow = OSAllocatedUnfairLock(initialState: SoundMeter(sampleRate: format.sampleRate))
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable [weak self] buffer, _ in
            request.append(buffer)
            // The locked closure reads the PCM synchronously while the tap owns it.
            guard let window = soundWindow.withLockUnchecked({ $0.append(buffer) }) else { return }

            // The tap keeps PCM on the audio thread and sends only aggregate measurements.
            DispatchQueue.main.async { [weak self] in
                self?.receiveSound(window, recognitionID: id)
            }
        }
        tappedInput = input
        return true
    }

    private func receive(text: String?, isFinal: Bool, hasError: Bool, recognitionID: UUID) {
        guard self.recognitionID == recognitionID else { return }
        let snippet = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !snippet.isEmpty {
            let latestTranscript = completedTranscript.isEmpty ? snippet : completedTranscript + " " + snippet
            if latestTranscript != transcript {
                if silence.transcriptChanged(from: transcript, to: latestTranscript) {
                    readyToStopAfterSilence = false
                }
                transcript = latestTranscript
            }
        }

        if phase == .finishing, isFinal || hasError {
            complete()
        } else if hasError {
            let message = transcript.isEmpty ? "未能辨識到語音，請再試。" : "收音已停止，可以用已辨認嘅文字。"
            complete(error: message)
        } else if isFinal, phase == .listening {
            // Speech can finalize an utterance during a pause. Keep it before listening for the next one.
            guard !snippet.isEmpty else {
                complete(error: "收音已停止，請再試。")
                return
            }
            completedTranscript = transcript
            removeTap()
            if !beginRecognition() {
                complete(error: "未能繼續收音，可以用已辨認嘅文字。")
            }
        }
    }

    private func receiveSound(_ window: SoundWindow, recognitionID: UUID) {
        guard phase == .listening, self.recognitionID == recognitionID else { return }

        inputWaveform = window.normalizedWaveform
        inputSpectrum = window.normalizedSpectrum
        guard automaticallyStops else { return }
        let reachedSilence = silence.observe(
            power: window.peakPower, duration: window.duration, hasTranscript: !transcript.isEmpty
        )
        if readyToStopAfterSilence != reachedSilence {
            readyToStopAfterSilence = reachedSilence
        }
    }

    private func observeAudioChanges(engine: AVAudioEngine, captureID: UUID) {
        let center = NotificationCenter.default
        let handleInterruption: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in
                guard let self, self.captureID == captureID, self.phase == .listening else { return }
                self.complete(error: "收音中斷咗，請再試。")
            }
        }
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.captureID == captureID, self.phase == .listening,
                      self.engine?.isRunning == false else { return }
                self.complete(error: "音訊裝置已變更，請再試。")
            }
        })
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            observers.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: nil, queue: nil) { notification in
                let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                guard context?.source == .system else { return }
                handleInterruption()
            })
            return
        }
        #endif
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            handleInterruption()
        })
    }

    private func complete(error: String? = nil) {
        captureID = nil
        recognitionID = nil
        readyToStopAfterSilence = false
        inputWaveform = []
        inputSpectrum = []
        silence = AcousticPause()
        finishTimeout?.cancel()
        finishTimeout = nil
        stopAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        recognizer = nil
        phase = .idle
        errorMessage = error
        let continuation = finishContinuation
        finishContinuation = nil
        continuation?.resume(returning: transcript)
    }

    private func stopAudio() {
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        removeTap()
        engine?.stop()
        engine = nil
        if audioSessionActive {
            audioSessionActive = false
            audioSession.deactivate()
        }
    }

    private func removeTap() {
        tappedInput?.removeTap(onBus: 0)
        tappedInput = nil
    }
}

private struct SoundMeter: Sendable {
    private var window = SoundWindow()
    private var spectrum: VoiceSpectrum

    init(sampleRate: Double) {
        spectrum = VoiceSpectrum(sampleRate: sampleRate)
    }

    mutating func append(_ buffer: AVAudioPCMBuffer) -> SoundWindow? {
        window.append(buffer, spectrum: &spectrum)
    }
}

private struct SoundWindow: Sendable {
    private static let minimumDuration = 0.1
    private static let waveformBinCount = 32

    private(set) var peakPower: Float = 0
    private(set) var duration: TimeInterval = 0
    private(set) var normalizedSpectrum: [Float] = []
    private var peaks: [Float] = []

    var normalizedWaveform: [Float] {
        (0..<Self.waveformBinCount).map { index in
            let first = index * peaks.count / Self.waveformBinCount
            let end = (index + 1) * peaks.count / Self.waveformBinCount
            let peak = peaks[first..<end].max() ?? 0
            let decibels = 20 * log10(max(peak, 1e-6))
            return min(1, max(0, (decibels + 72) / 72))
        }
    }

    mutating func append(_ buffer: AVAudioPCMBuffer, spectrum: inout VoiceSpectrum) -> Self? {
        let sampleRate = buffer.format.sampleRate
        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        guard frameCount > 0, channelCount > 0, sampleRate.isFinite, sampleRate > 0,
              let channelData = buffer.floatChannelData else { return nil }

        let binsPerSecond = Double(Self.waveformBinCount) / Self.minimumDuration
        let binOffset = duration * binsPerSecond
        let binsPerFrame = binsPerSecond / sampleRate
        duration += Double(frameCount) / sampleRate
        let binCount = Int(ceil(duration * binsPerSecond))
        if peaks.isEmpty { peaks.reserveCapacity(Self.waveformBinCount) }
        peaks.append(contentsOf: repeatElement(0, count: binCount - peaks.count))

        let channelStride = buffer.stride
        let sampleStep = 8
        let sampleCount = Float((frameCount + sampleStep - 1) / sampleStep)
        var loudestChannel = 0
        var loudestPower: Float = 0
        for channelIndex in 0..<channelCount {
            let samples = channelData[channelIndex]
            var squaredSum: Float = 0
            for frame in stride(from: 0, to: frameCount, by: sampleStep) {
                let sample = samples[frame * channelStride]
                let bin = min(binCount - 1, Int(binOffset + Double(frame) * binsPerFrame))
                peaks[bin] = max(peaks[bin], abs(sample))
                squaredSum += sample * sample
            }
            let power = squaredSum / sampleCount
            if power > loudestPower {
                loudestPower = power
                loudestChannel = channelIndex
            }
        }
        peakPower = max(peakPower, loudestPower)

        if spectrum.sampleRate != sampleRate { spectrum = VoiceSpectrum(sampleRate: sampleRate) }
        spectrum.append(channelData[loudestChannel], frameCount: frameCount, channelStride: channelStride)

        guard duration >= Self.minimumDuration else { return nil }

        normalizedSpectrum = spectrum.finishWindow()
        let completed = self
        self = Self()
        return completed
    }
}

private struct VoiceSpectrum: Sendable {
    private static let centers: [Double] = [140, 260, 460, 820, 1_420, 2_310, 3_500]

    let sampleRate: Double
    private let framesPerSample: Int
    private var filters: [BandPass]
    private var partialSum: Float = 0
    private var partialCount = 0
    private var sampleCount = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        let stride = max(1, Int(sampleRate / 12_000))
        framesPerSample = stride
        let analysisRate = sampleRate / Double(stride)
        filters = Self.centers.map { BandPass(center: $0, sampleRate: analysisRate) }
    }

    mutating func append(_ samples: UnsafePointer<Float>, frameCount: Int, channelStride: Int) {
        let blockSize = framesPerSample
        let divisor = Float(blockSize)
        var sum = partialSum
        var count = partialCount
        var processed = 0
        // Box-filter before decimation. Keep only a running sum and filter state between buffers.
        filters.withUnsafeMutableBufferPointer { bands in
            for frame in 0..<frameCount {
                let raw = samples[frame * channelStride]
                sum += raw.isFinite ? raw : 0
                count += 1
                guard count == blockSize else { continue }
                let value = sum / divisor
                for band in bands.indices { bands[band].append(value) }
                sum = 0
                count = 0
                processed += 1
            }
        }
        partialSum = sum
        partialCount = count
        sampleCount += processed
    }

    mutating func finishWindow() -> [Float] {
        let count = Float(max(1, sampleCount))
        let levels = filters.indices.map { index in
            10 * log10(max(filters[index].takeEnergy() / count, 1e-12))
        }
        sampleCount = 0
        guard let strongest = levels.max() else { return [] }
        let strength = min(1, max(0, (strongest + 72) / 54))
        return levels.map { strength * max(0, 1 + ($0 - strongest) / 28) }
    }

    private struct BandPass: Sendable {
        let gain: Float
        let feedback1: Float
        let feedback2: Float
        var delay1: Float = 0
        var delay2: Float = 0
        var energy: Float = 0

        init(center: Double, sampleRate: Double) {
            guard center < sampleRate * 0.48 else {
                gain = 0
                feedback1 = 0
                feedback2 = 0
                return
            }
            // Unity-peak biquad with overlapping bands at Q = 1.5.
            let angle = 2 * Double.pi * center / sampleRate
            let alpha = sin(angle) / 3
            gain = Float(alpha / (1 + alpha))
            feedback1 = Float(2 * cos(angle) / (1 + alpha))
            feedback2 = Float((1 - alpha) / (1 + alpha))
        }

        mutating func append(_ value: Float) {
            let scaled = gain * value
            let filtered = scaled + delay1
            delay1 = feedback1 * filtered + delay2
            delay2 = -scaled - feedback2 * filtered
            energy += filtered * filtered
        }

        mutating func takeEnergy() -> Float {
            let result = energy
            energy = 0
            return result
        }
    }
}

struct AcousticPause {
    private var ambientPower: Float?
    private var quietDuration: TimeInterval = 0
    private var stableWordsDuration: TimeInterval = 0

    mutating func observe(power: Float, duration: TimeInterval, hasTranscript: Bool) -> Bool {
        let baseline = ambientPower ?? power
        if power < baseline {
            ambientPower = baseline + 0.35 * (power - baseline)
        } else if !hasTranscript || power <= baseline * 2 {
            ambientPower = baseline + 0.035 * (power - baseline)
        }
        guard hasTranscript else { return false }

        let quietThreshold = max(0.000025, (ambientPower ?? baseline) * 2.5)
        quietDuration = power <= quietThreshold ? quietDuration + duration : 0
        stableWordsDuration += duration
        // A fan or road surface can keep the mic loud after the words have ended.
        return quietDuration >= 2 || stableWordsDuration >= 3.5
    }

    @discardableResult
    mutating func transcriptChanged(from old: String, to new: String) -> Bool {
        let oldWords = old.lowercased().filter { $0.isLetter || $0.isNumber }
        let newWords = new.lowercased().filter { $0.isLetter || $0.isNumber }
        guard oldWords != newWords else { return false }
        quietDuration = 0
        stableWordsDuration = 0
        return true
    }
}
