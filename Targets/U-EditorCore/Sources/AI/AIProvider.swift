import Foundation

// MARK: - AI Provider Protocol & Common Types

/// The AI back ends U-Editor can talk to. Raw values double as stable identifiers for settings and Keychain lookups.
public enum AIProvider: String, Sendable, CaseIterable {
    case claude
    case gemini
    case openai
    case copilot
    case ollama
    /// Apple Intelligence: the on-device Foundation Models language model (free, private, offline).
    case apple

    public var displayName: String {
        switch self {
        case .claude: return "Claude (Anthropic)"
        case .gemini: return "Gemini (Google)"
        case .openai: return "GPT (OpenAI)"
        case .copilot: return "GitHub Copilot"
        case .ollama: return "Ollama (Local)"
        case .apple: return "Apple Intelligence (On-Device)"
        }
    }

    /// Short name for compact UI (chat header).
    public var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .openai: return "OpenAI"
        case .copilot: return "Copilot"
        case .ollama: return "Ollama"
        case .apple: return "Apple Intelligence"
        }
    }

    /// Providers that can be used in the chat. Copilot only offers inline completions (its chat is not implemented).
    /// Apple Intelligence is listed only on Macs where the on-device model is ready.
    public static var chatProviders: [AIProvider] {
        (AppleIntelligence.isAvailable ? [.apple] : []) + [.claude, .openai, .gemini, .ollama]
    }

    /// Whether the provider needs an API key in the Keychain (Ollama runs locally without one).
    public var requiresAPIKey: Bool {
        switch self {
        case .claude, .gemini, .openai: return true
        case .copilot, .ollama, .apple: return false
        }
    }
}

/// Provider-independent error taxonomy; each provider maps its HTTP/transport failures onto these cases.
public enum AIProviderError: LocalizedError, Sendable {
    case invalidAPIKey
    case networkError(String)
    case rateLimited(retryAfter: Int?)
    case invalidResponse(String)
    case modelNotAvailable(String)
    case providerNotConfigured
    case contextTooLarge(Int)
    case streamingError(String)
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAPIKey:
            return "Invalid or missing API key"
        case .networkError(let msg):
            return "Network error: \(msg)"
        case .rateLimited(let retryAfter):
            if let retry = retryAfter {
                return "Rate limited (retry in \(retry)s)"
            }
            return "Rate limited"
        case .invalidResponse(let msg):
            return "Invalid response from provider: \(msg)"
        case .modelNotAvailable(let model):
            return "Model not available: \(model)"
        case .providerNotConfigured:
            return "Provider not configured (missing API key)"
        case .contextTooLarge(let chars):
            return "Context too large (\(chars) chars exceeds limit)"
        case .streamingError(let msg):
            return "Streaming error: \(msg)"
        case .unsupported(let msg):
            return "Unsupported: \(msg)"
        }
    }
}

/// A provider-neutral chat completion request (messages plus sampling options).
public struct ChatRequest: Sendable {
    public let messages: [ChatMessage]
    public let model: String?
    public let systemPrompt: String?
    public let temperature: Double
    public let maxTokens: Int?
    public let stopSequences: [String]?

    public init(
        messages: [ChatMessage],
        model: String? = nil,
        systemPrompt: String? = nil,
        temperature: Double = 0.7,
        maxTokens: Int? = nil,
        stopSequences: [String]? = nil
    ) {
        self.messages = messages
        self.model = model
        self.systemPrompt = systemPrompt
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.stopSequences = stopSequences
    }
}

/// A complete (non-streamed) answer from a provider: text, model, optional token count and finish reason.
public struct ChatResponse: Sendable {
    public let content: String
    public let model: String?
    public let tokensUsed: Int?
    public let finishReason: String?

    public init(
        content: String,
        model: String? = nil,
        tokensUsed: Int? = nil,
        finishReason: String? = nil
    ) {
        self.content = content
        self.model = model
        self.tokensUsed = tokensUsed
        self.finishReason = finishReason
    }
}

/// One piece of a streamed answer; `isDone` marks the last chunk and `finishReason` explains why it stopped.
public struct StreamChunk: Sendable {
    public let text: String
    public let isDone: Bool
    public let finishReason: String?

    public init(text: String, isDone: Bool = false, finishReason: String? = nil) {
        self.text = text
        self.isDone = isDone
        self.finishReason = finishReason
    }
}

// MARK: - AI Provider Protocol

/// What every AI back end implements: `chat` for a full answer and `streamChat` for incremental output.
public protocol AIProviderProtocol: Sendable {
    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse
    /// Streams the answer as it is generated. The stream ends with an `isDone` chunk, or throws on network/API errors; cancelling the consumer cancels the request.
    func streamChat(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error>
}

// MARK: - Inline Completion (subset of AI functionality)

/// Context for ghost-text completion: text before/after the cursor, language and limits.
public struct InlineCompletionRequest: Sendable {
    public let file: String
    public let line: Int
    public let column: Int
    public let prefix: String
    public let suffix: String
    public let language: String?

    public init(
        file: String,
        line: Int,
        column: Int,
        prefix: String,
        suffix: String,
        language: String? = nil
    ) {
        self.file = file
        self.line = line
        self.column = column
        self.prefix = prefix
        self.suffix = suffix
        self.language = language
    }
}

/// Providers that can suggest code at the cursor.
public protocol InlineCompletionProviderProtocol: Sendable {
    /// Returns an inline completion for the cursor position, or nil if there is none.
    func getCompletion(request: InlineCompletionRequest) async throws -> String?
}
