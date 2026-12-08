import Observation
import SwiftUI

@MainActor
@Observable
final class DestinationVoiceSearch {
    let capture = CantoneseSpeechCapture(audioSession: .init(
        activate: {
            try GorillaAudioSession.beginVoiceSearch()
            TrafficCameraStore.shared.stopNavigationSpeech()
        },
        deactivate: GorillaAudioSession.endVoiceSearch
    ))
    private(set) var isResolving = false
    private var emptyTranscript = false
    @ObservationIgnored private var task: Task<Void, Never>?

    var isActive: Bool { capture.phase != .idle || isResolving }
    var isListening: Bool { capture.phase == .listening }
    var errorMessage: String? {
        capture.errorMessage ?? (emptyTranscript ? "聽唔到目的地，請再講一次。" : nil)
    }

    func start() {
        guard task == nil, capture.phase == .idle else { return }
        emptyTranscript = false
        task = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.capture.start(automaticallyStops: true)
            if !Task.isCancelled { self.task = nil }
        }
    }

    func finish(onSearch: @escaping (String) -> Void) {
        guard !isResolving, isListening || !capture.transcript.isEmpty else { return }
        isResolving = true
        task = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let transcript = await self.capture.finish()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Task.isCancelled else { return }
            guard !transcript.isEmpty, !DestinationExtraction.isGreetingOnly(transcript) else {
                self.emptyTranscript = true
                self.isResolving = false
                self.task = nil
                return
            }
            let query = await Self.searchQuery(from: transcript)
            guard !Task.isCancelled else { return }
            self.isResolving = false
            self.task = nil
            self.capture.cancel()
            onSearch(query)
        }
    }

    static func searchQuery(from transcript: String) async -> String {
        if let place = DestinationExtraction.fromPhrasing(transcript) { return place }
        let query = transcript.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        // A short bare place name can go to MapKit immediately.
        if query.count <= 24, !query.contains(where: { "，,。.!！?？；;\n".contains($0) }) {
            return query
        }
        return await DestinationExtraction.usingAppleModel(transcript) ?? query
    }

    func cancel() {
        task?.cancel()
        task = nil
        capture.cancel()
        isResolving = false
        emptyTranscript = false
    }
}

struct DestinationVoiceSearchPanel: View {
    let search: DestinationVoiceSearch
    let onStop: () -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var highlightedPlace = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if search.isResolving || search.capture.phase == .requesting {
                    ProgressView().controlSize(.small)
                }
                Text(status).font(.subheadline.weight(.semibold))
                Spacer()
                Button("取消", action: search.cancel)
                    .font(.subheadline)
            }
            .padding(.horizontal, 14)
            if search.isListening || search.isResolving {
                SpeechParticleField(
                    waveform: search.capture.inputWaveform,
                    spectrum: search.capture.inputSpectrum,
                    transcript: search.capture.transcript,
                    highlightedPlace: highlightedPlace,
                    textSize: verticalSizeClass == .compact ? 18 : 21,
                    accent: .teal,
                    isListening: search.isListening
                )
                .frame(height: verticalSizeClass == .compact ? 84 : 108)
            }
            if search.isListening, !search.isResolving {
                Button(action: onStop) {
                    Label("停止聆聽", systemImage: "stop.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.horizontal, 14)
                .accessibilityIdentifier("stopDestinationVoiceSearch")
            }
        }
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .transition(reduceMotion ? .identity : .opacity)
        .onChange(of: search.capture.transcript, initial: true) { _, transcript in
            highlightedPlace = DestinationExtraction.fromPhrasing(transcript) ?? ""
        }
    }

    private var status: LocalizedStringKey {
        if let message = search.errorMessage, !search.isActive { return LocalizedStringKey(message) }
        if search.isListening, !search.isResolving { return "請講目的地" }
        return search.isResolving ? "正在辨認目的地" : "準備聆聽"
    }
}
