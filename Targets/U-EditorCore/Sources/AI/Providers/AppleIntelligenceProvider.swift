import Foundation
import FoundationModels

/// Whether Apple's on-device language model can be used on this Mac (Apple silicon with Apple Intelligence turned on
/// and the model downloaded), and why not.
public enum AppleIntelligence {
    public static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// Why the model can't be used, in words people can act on; nil when it is available.
    public static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "This Mac doesn’t support Apple Intelligence."
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in System Settings to use the on-device model."
            case .modelNotReady:
                return "The on-device model is still being prepared. Try again later."
            @unknown default:
                return "Apple Intelligence isn’t available right now."
            }
        }
    }

    /// Roughly how many characters fit the on-device context window (about 4,096 tokens of prompt).
    static let promptCharacterBudget = 14_000
}

/// Chat with Apple's on-device model (Foundation Models framework). Each request starts a fresh session whose
/// instructions are the system prompt; earlier turns are folded into the prompt and trimmed to the small context.
final class AppleIntelligenceProvider: AIProviderProtocol, Sendable {
    static let modelName = "Apple Intelligence (on-device)"

    func chat(request: ChatRequest) async throws -> ChatResponse {
        let session = Self.session(for: request)
        do {
            let response = try await session.respond(to: Self.prompt(for: request), options: Self.options(for: request))
            return ChatResponse(content: response.content, model: Self.modelName, tokensUsed: nil, finishReason: "stop")
        } catch {
            throw Self.mapped(error)
        }
    }

    func streamChat(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = Self.session(for: request)
                    var previous = ""
                    // Snapshots carry the whole answer so far; the chat expects increments.
                    for try await snapshot in session.streamResponse(to: Self.prompt(for: request),
                                                                     options: Self.options(for: request)) {
                        let text = snapshot.content
                        let delta = text.hasPrefix(previous) ? String(text.dropFirst(previous.count)) : text
                        previous = text
                        if !delta.isEmpty { continuation.yield(StreamChunk(text: delta)) }
                    }
                    continuation.yield(StreamChunk(text: "", isDone: true, finishReason: "stop"))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.mapped(error))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Helpers

    private static func session(for request: ChatRequest) -> LanguageModelSession {
        let instructions = (request.systemPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return instructions.isEmpty ? LanguageModelSession() : LanguageModelSession(instructions: instructions)
    }

    private static func options(for request: ChatRequest) -> GenerationOptions {
        GenerationOptions(temperature: min(max(request.temperature, 0), 1),
                          maximumResponseTokens: request.maxTokens.map { min($0, 2_000) })
    }

    /// The conversation as one prompt: earlier turns as a transcript, then the last user message, trimmed from the
    /// front to the on-device budget.
    static func prompt(for request: ChatRequest) -> String {
        let turns = request.messages.filter { $0.role != .system }
        guard let last = turns.last else { return "" }
        var history = ""
        for message in turns.dropLast() {
            let speaker = message.role == .user ? "User" : "Assistant"
            history += "\(speaker): \(message.content)\n\n"
        }
        var prompt = history.isEmpty ? last.content : "Conversation so far:\n\n\(history)User: \(last.content)"
        if prompt.count > AppleIntelligence.promptCharacterBudget {
            prompt = String(prompt.suffix(AppleIntelligence.promptCharacterBudget))
        }
        return prompt
    }

    private static func mapped(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let generationError = error as? LanguageModelSession.GenerationError {
            switch generationError {
            case .exceededContextWindowSize:
                return AIProviderError.contextTooLarge(AppleIntelligence.promptCharacterBudget)
            default:
                return AIProviderError.invalidResponse(generationError.localizedDescription)
            }
        }
        return AIProviderError.invalidResponse(error.localizedDescription)
    }
}
