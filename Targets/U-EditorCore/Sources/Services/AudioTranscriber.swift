import Foundation
#if os(macOS)
import AVFoundation
import Speech
import UniformTypeIdentifiers

/// Edit ▸ Transcribe Audio File…: on-device speech-to-text of a recording with `SpeechAnalyzer` and
/// `SpeechTranscriber` (macOS 26). The language model is downloaded by the system on first use.
enum AudioTranscriber {
    enum Failure: LocalizedError {
        case unsupportedLanguage(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedLanguage(let name):
                return "Transcription isn’t available for \(name) on this Mac."
            }
        }
    }

    /// Audio files the open panel offers.
    static let contentTypes: [UTType] = [.audio, .mpeg4Audio, .mp3, .wav, .aiff]

    /// The transcript of the recording at `url` in the user's language, as plain text with one paragraph per result.
    static func transcribe(_ url: URL, locale: Locale = .current) async throws -> String {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw Failure.unsupportedLanguage(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task {
            var paragraphs: [String] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { paragraphs.append(text) }
            }
            return paragraphs.joined(separator: "\n\n")
        }
        let file = try AVAudioFile(forReading: url)
        do {
            if let lastSample = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: lastSample)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            collector.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await collector.value
    }
}
#endif
