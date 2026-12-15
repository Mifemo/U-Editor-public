import Foundation
import ComposableArchitecture
import os.log

// MARK: - Logger

private let logger = Logger(subsystem: "com.u-editor.ai.chat", category: "ChatReducer")

// MARK: - ChatError

/// Comprehensive error types for AI chat operations.
///
/// `ChatError` represents all possible error states that can occur during chat interactions,
/// including provider configuration issues, network errors, and streaming failures.
public enum ChatError: LocalizedError, Equatable, Sendable {
    /// Provider is not configured with credentials
    case noCredentialConfigured(AIProvider)
    /// The provider rejected the stored API key
    case invalidAPIKey(AIProvider)
    /// Generic API error from provider
    case apiError(String)
    /// Network connectivity issue
    case networkError(String)
    /// Failed to parse provider response
    case parsingError(String)
    /// Selected context is invalid
    case invalidContext
    /// Rate limit exceeded (may include retry-after seconds)
    case rateLimited(retryAfter: Int?)
    /// Catch-all for unknown errors
    case unknown(String)

    public var errorDescription: String? {
        switch self {
        case .noCredentialConfigured(let provider):
            return "No API key for \(provider.displayName) yet. Add one with the key button above or in Settings › AI."
        case .invalidAPIKey(let provider):
            return "\(provider.displayName) rejected the API key. Check it with the key button above or in Settings › AI."
        case .apiError(let msg):
            return msg
        case .networkError(let msg):
            return msg
        case .parsingError(let msg):
            return "Failed to parse response: \(msg)"
        case .invalidContext:
            return "Selected context is invalid or unavailable"
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Rate limited. Please retry in \(retryAfter) seconds."
            }
            return "Rate limited. Please try again later."
        case .unknown(let msg):
            return msg
        }
    }

    public var failureReason: String? {
        errorDescription
    }
}

// MARK: - ChatState

/// Comprehensive state management for AI chat operations.
///
/// `ChatState` tracks:
/// - Full message history with metadata
/// - Streaming state and partial messages
/// - Provider and model selection
/// - Context injection
/// - Error states and recovery
/// - User input and UI state
///
/// All properties are `Sendable` for thread-safe concurrent access.
@ObservableState
public struct ChatState: Equatable, Sendable {
    /// Full chat message history
    public var messages: [ChatMessage] = []

    /// Whether a message is being sent/awaiting response
    public var isLoading: Bool = false

    /// Whether currently receiving a streaming response
    public var isStreaming: Bool = false

    /// Currently selected AI provider
    public var currentProvider: AIProvider = .claude

    /// Currently injected context (file, selection, project, etc.)
    public var selectedContext: ChatContext? = nil

    /// Current error state (if any)
    public var error: ChatError? = nil

    /// Partial message being constructed from streaming chunks
    public var streamingMessage: ChatMessage? = nil

    /// User's input text in the message field
    public var messageInput: String = ""

    /// Track selected model for each provider to preserve user choice
    public var selectedModelForProvider: [AIProvider: String] = [:]

    /// Timestamp of last sync with persistence store
    public var lastPersistenceSync: Date = Date()

    /// Initialize with default values
    public init(
        messages: [ChatMessage] = [],
        isLoading: Bool = false,
        isStreaming: Bool = false,
        currentProvider: AIProvider = .claude,
        selectedContext: ChatContext? = nil,
        error: ChatError? = nil,
        streamingMessage: ChatMessage? = nil,
        messageInput: String = "",
        selectedModelForProvider: [AIProvider: String] = [:]
    ) {
        self.messages = messages
        self.isLoading = isLoading
        self.isStreaming = isStreaming
        self.currentProvider = currentProvider
        self.selectedContext = selectedContext
        self.error = error
        self.streamingMessage = streamingMessage
        self.messageInput = messageInput
        self.selectedModelForProvider = selectedModelForProvider
    }

    // MARK: - Computed Properties

    /// Whether a message can currently be sent
    /// - Requires: non-empty input and not already loading
    public var canSendMessage: Bool {
        !messageInput.trimmingCharacters(in: .whitespaces).isEmpty && !isLoading && !isStreaming
    }

    /// Whether the chat is ready for user interaction
    /// - Requires: provider configured and not streaming
    public var isReady: Bool {
        !isLoading && !isStreaming
    }

    /// The most recent user message, if any
    public var lastUserMessage: ChatMessage? {
        messages.last(where: { $0.role == .user })
    }

    /// The most recent assistant message, if any
    public var lastAssistantMessage: ChatMessage? {
        messages.last(where: { $0.role == .assistant })
    }

    /// Rough token estimate for current messages
    /// - Uses simple heuristic: ~4 characters per token
    public var tokenEstimate: Int {
        let messageContent = messages.map { $0.content }.joined().count
        let contextContent: Int
        if let context = selectedContext {
            switch context {
            case .currentFile(_, _, let preview):
                contextContent = preview.count
            case .currentSelection(let text, _, _, _):
                contextContent = text.count
            case .projectTree(_, _, let fileListing):
                contextContent = fileListing.count
            case .multipleFiles(_, let summaries):
                contextContent = summaries.map { $0.count }.reduce(0, +)
            case .customContext(let text):
                contextContent = text.count
            case .none:
                contextContent = 0
            }
        } else {
            contextContent = 0
        }
        return (messageContent + contextContent) / 4
    }

    /// Combined chat history for display
    public var allMessages: [ChatMessage] {
        var all = messages
        if let streaming = streamingMessage {
            all.append(streaming)
        }
        return all
    }
}

// MARK: - ChatAction

/// Actions for AI chat state machine
///
/// Covers all user interactions and system events:
/// - Message sending and receiving
/// - Provider/model selection
/// - Context injection
/// - Error handling and recovery
/// - History management
public enum ChatAction: Equatable, Sendable {
    /// User sends a message with optional context
    case sendMessage(content: String, context: ChatContext?)

    /// Streaming chunk received from provider
    case receiveChunk(text: String)

    /// Streaming response completed successfully
    case receiveComplete

    /// Streaming error occurred
    case receiveError(ChatError)

    /// Switch to different AI provider
    case setProvider(AIProvider)

    /// Select/remember a model for specific provider
    case selectModel(String, provider: AIProvider)

    /// Stop the running request; the part of the answer received so far is kept
    case cancelStreaming

    /// Clear all chat history
    case clearHistory

    /// Inject or clear context
    case selectContext(ChatContext?)

    /// Update user's input text
    case setMessageInput(String)

    /// Clear current error
    case resetError

    /// Delete a specific message by ID
    case deleteMessage(id: UUID)

    /// Regenerate response for a user message
    case regenerateMessage(id: UUID)

    /// Flag message as helpful/unhelpful for feedback
    case updateMessageFlag(id: UUID, helpful: Bool?)

    /// Re-send the last question (after an error or to get a new answer)
    case retryLast

    // Internal actions for effects
    /// Restore chat history from persistence
    case _restorePersistence([ChatMessage])
    /// Persist chat to storage
    case _persistChat
}

// MARK: - ChatReducer

/// Main TCA reducer for AI chat operations
///
/// Orchestrates:
/// - Message history management
/// - Streaming responses from AI providers
/// - Provider switching and credential validation
/// - Context injection into prompts
/// - Error recovery and retry logic
/// - Persistence to UserDefaults
///
/// # Example Usage
///
/// ```swift
/// let store = Store(
///     initialState: ChatState(),
///     reducer: { ChatReducer() }
/// )
///
/// // Send a message
/// store.send(.sendMessage(content: "Hello!", context: .none))
///
/// // Switch provider
/// store.send(.setProvider(.openai))
/// ```
@Reducer
public struct ChatReducer {
    // MARK: - Associated Types for TCA
    
    public typealias State = ChatState
    public typealias Action = ChatAction
    
    // MARK: - Dependencies

    @Dependency(\.continuousClock) var clock
    @Dependency(\.uuid) var uuid

    /// Reference to credential manager for provider validation
    private var credentialManager: CredentialManager { .shared }

    /// Reference to provider factory for creating API clients
    private var providerFactory: AIProviderFactory {
        AIProviderFactory(credentialManager: credentialManager)
    }

    // MARK: - Persistence Keys

    /// `UserDefaults` keys for chat history and selections.
    private enum PersistenceKey {
        static let chatHistory = "ai.chat.history"
        static let selectedProvider = "ai.chat.selectedProvider"
        static let selectedContext = "ai.chat.selectedContext"
        static let selectedModels = "ai.chat.selectedModels"
    }

    // MARK: - Reducer Body

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            // MARK: Send Message
            case .sendMessage(let content, let context):
                // Validate input
                let trimmed = content.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else {
                    state.error = .apiError("Message cannot be empty")
                    return .none
                }

                // Create and add user message
                let userMessage = ChatMessage.user(trimmed)
                state.messages.append(userMessage)
                state.messageInput = ""
                state.isLoading = true
                state.isStreaming = true
                state.error = nil
                // A new request cancels the one in flight; drop its partial answer so the new chunks do not
                // get appended to it.
                state.streamingMessage = nil

                // Update selected context
                if let context {
                    state.selectedContext = context
                }

                // Store references for effect
                // Only real conversation turns are sent (system notes in the transcript are UI-only).
                let messages = state.messages.filter { $0.role != .system }
                let provider = state.currentProvider
                let selectedContext = state.selectedContext
                let model = EditorSettings.effectiveModel(for: provider)
                let temperature = EditorSettings.aiTemperature
                let maxTokens = EditorSettings.aiMaxTokens
                let customInstructions = EditorSettings.aiCustomInstructions.trimmingCharacters(in: .whitespacesAndNewlines)

                logger.debug("Sending message with provider: \(provider.displayName)")

                // Return streaming effect
                return .run { send in
                    do {
                        // Validate provider is configured
                        if provider.requiresAPIKey {
                            let configured = await credentialManager.isConfigured(provider)
                            guard configured else {
                                await send(.receiveError(.noCredentialConfigured(provider)))
                                return
                            }
                        }

// Get provider instance
                        let providerInstance = try await providerFactory.provider(for: provider)

                        // Build the system prompt: the provider specific base prompt plus the editor context the
                        // user attached (file, selection, project tree, ...). Previously the context text was
                        // never sent, only a sentence claiming that it existed.
                        var systemPrompt = ContextFormatter.buildSystemPrompt(
                            for: provider,
                            language: ContextFormatter.language(of: selectedContext)
                        )
                        let contextText = ContextFormatter.buildUserContext(context: selectedContext, currentFile: nil)
                        if !customInstructions.isEmpty {
                            systemPrompt += "\n\nAdditional instructions from the user:\n" + customInstructions
                        }
                        if !contextText.isEmpty {
                            systemPrompt += "\n\nThe user attached this context from their editor:\n\n" + contextText
                        }

                        // Create request
                        let request = ChatRequest(
                            messages: messages,
                            model: model,
                            systemPrompt: systemPrompt,
                            temperature: temperature,
                            maxTokens: maxTokens
                        )

                        // Stream response
                        var fullContent = ""
                        for try await chunk in providerInstance.streamChat(request: request) {
                            fullContent += chunk.text
                            await send(.receiveChunk(text: chunk.text))
                        }

                        logger.debug("Stream completed. Total tokens: \(fullContent.count / 4)")
                        await send(.receiveComplete)

                    } catch is CancellationError {
                        // Stopped by the user; `cancelStreaming` already cleaned up.
                    } catch let error as AIProviderError {
                        let chatError = mapProviderError(error, provider: provider)
                        logger.error("Provider error: \(error)")
                        await send(.receiveError(chatError))
                    } catch let error as URLError where error.code == .cancelled {
                        // Request cancelled together with the effect.
                    } catch let error as URLError {
                        await send(.receiveError(.networkError(Self.describe(error, provider: provider))))
                    } catch {
                        let chatError = ChatError.unknown(error.localizedDescription)
                        logger.error("Unknown error during streaming: \(error)")
                        await send(.receiveError(chatError))
                    }
                }
                .cancellable(id: "streaming", cancelInFlight: true)

            // MARK: Receive Chunk
            case .receiveChunk(let text):
                // End-of-stream markers carry no text; they must not create an empty answer bubble.
                guard !text.isEmpty else { return .none }
                if state.streamingMessage == nil {
                    // First chunk - create streaming message
                    state.streamingMessage = ChatMessage.assistant(
                        text,
                        provider: state.currentProvider,
                        isStreaming: true
                    )
                } else {
                    // Append to existing message
                    state.streamingMessage?.content += text
                }
                return .none

            // MARK: Receive Complete
            case .receiveComplete:
                // Move streaming message to history
                if let streaming = state.streamingMessage {
                    var completed = streaming
                    completed = ChatMessage(
                        id: completed.id,
                        role: completed.role,
                        content: completed.content,
                        timestamp: completed.timestamp,
                        provider: completed.provider,
                        tokens: completed.content.count / 4,
                        isStreaming: false
                    )
                    state.messages.append(completed)
                }

                state.streamingMessage = nil
                state.isLoading = false
                state.isStreaming = false

                let messageCount = state.messages.count
                logger.debug("Chat message complete. Total messages: \(messageCount)")

                // Persist chat history
                return .send(._persistChat)

            // MARK: Cancel Streaming
            case .cancelStreaming:
                if let partial = state.streamingMessage, !partial.content.isEmpty {
                    state.messages.append(ChatMessage(
                        id: partial.id,
                        role: partial.role,
                        content: partial.content,
                        timestamp: partial.timestamp,
                        provider: partial.provider,
                        tokens: partial.content.count / 4,
                        isStreaming: false
                    ))
                }
                state.streamingMessage = nil
                state.isLoading = false
                state.isStreaming = false
                return .merge(.cancel(id: "streaming"), .send(._persistChat))

            // MARK: Receive Error
            case .receiveError(let error):
                // Keep what was already received; the error is shown below it.
                if let partial = state.streamingMessage, !partial.content.isEmpty {
                    state.messages.append(ChatMessage(
                        id: partial.id,
                        role: partial.role,
                        content: partial.content,
                        timestamp: partial.timestamp,
                        provider: partial.provider,
                        tokens: partial.content.count / 4,
                        isStreaming: false
                    ))
                }
                state.error = error
                state.isLoading = false
                state.isStreaming = false
                state.streamingMessage = nil

                logger.error("Chat error: \(error.localizedDescription)")
                return .send(._persistChat)

            // MARK: Set Provider
            case .setProvider(let provider):
                // Provider validation happens during message send
                // For now, just switch and let the error handling occur when sending
                state.currentProvider = provider
                state.error = nil

                logger.debug("Provider switched to: \(provider.displayName)")

                // Persist preference
                UserDefaults.standard.set(provider.rawValue, forKey: PersistenceKey.selectedProvider)

                return .none

            // MARK: Select Model
            case .selectModel(let model, let provider):
                state.selectedModelForProvider[provider] = model
                logger.debug("Model selected for \(provider.displayName): \(model)")

                // The model setting is shared with Settings › AI.
                UserDefaults.standard.set(model, forKey: SettingsKey.aiModel(provider))
                return .none

            // MARK: Clear History
            case .clearHistory:
                state.messages.removeAll()
                state.streamingMessage = nil
                state.error = nil
                state.messageInput = ""
                state.isLoading = false
                state.isStreaming = false

                logger.debug("Chat history cleared")

                // Clear persistent storage
                UserDefaults.standard.removeObject(forKey: PersistenceKey.chatHistory)

                // A running answer would otherwise keep streaming into the empty chat.
                return .cancel(id: "streaming")

            // MARK: Select Context
            case .selectContext(let context):
                state.selectedContext = context

                if context == nil {
                    logger.debug("Context cleared")
                } else if let _ = context {
                    logger.debug("Context selected")
                }

                // Persist context
                do {
                    let data = try JSONEncoder().encode(context)
                    UserDefaults.standard.set(data, forKey: PersistenceKey.selectedContext)
                } catch {
                    logger.error("Failed to persist context: \(error)")
                }

                return .none

            // MARK: Set Message Input
            case .setMessageInput(let input):
                state.messageInput = input
                return .none

            // MARK: Reset Error
            case .resetError:
                state.error = nil
                return .none

            // MARK: Delete Message
            case .deleteMessage(let id):
                state.messages.removeAll { $0.id == id }
                logger.debug("Message deleted: \(id)")
                return .send(._persistChat)

            // MARK: Regenerate Message
            case .regenerateMessage(let id):
                // `id` is the question or one of its answers; find the question.
                guard let index = state.messages.firstIndex(where: { $0.id == id }),
                      let userIndex = state.messages[...index].lastIndex(where: { $0.role == .user }) else {
                    state.error = .apiError("Message not found")
                    return .none
                }
                let userMessage = state.messages[userIndex]

                // `sendMessage` appends the question again, so it is removed together with everything after it
                // (keeping it duplicated the question).
                state.messages.removeSubrange(userIndex...)

                logger.debug("Regenerating response for message: \(id)")
                return .send(.sendMessage(content: userMessage.content, context: state.selectedContext))

            case .retryLast:
                guard let last = state.messages.last(where: { $0.role == .user }) else { return .none }
                state.error = nil
                return .send(.regenerateMessage(id: last.id))

            // MARK: Update Message Flag
            case .updateMessageFlag(let id, let helpful):
                // Note: Flag persistence would be added here
                // For now, just log the feedback
                let feedback = helpful.map { $0 ? "helpful" : "unhelpful" } ?? "cleared"
                logger.debug("Message \(id) flagged as \(feedback)")
                return .none

            // MARK: Internal - Restore Persistence
            case ._restorePersistence(let messages):
                state.messages = messages
                logger.debug("Chat history restored: \(messages.count) messages")
                return .none

            // MARK: Internal - Persist Chat
            case ._persistChat:
                do {
                    let data = try JSONEncoder().encode(state.messages)
                    UserDefaults.standard.set(data, forKey: PersistenceKey.chatHistory)
                    state.lastPersistenceSync = Date()
                    let messageCount = state.messages.count
                    logger.debug("Chat history persisted: \(messageCount) messages")
                } catch {
                    logger.error("Failed to persist chat: \(error)")
                }
                return .none
            }
        }
    }

    // MARK: - Helper Methods

    /// Maps AIProviderError to ChatError
    private func mapProviderError(_ error: AIProviderError, provider: AIProvider) -> ChatError {
        switch error {
        case .invalidAPIKey:
            return .invalidAPIKey(provider)
        case .networkError(let msg):
            return .networkError(msg)
        case .rateLimited(let retryAfter):
            return .rateLimited(retryAfter: retryAfter)
        case .invalidResponse(let msg):
            return .parsingError(msg)
        case .modelNotAvailable(let message):
            return .apiError("Model not available: \(message). Pick another model in the chat header or Settings › AI.")
        case .providerNotConfigured:
            return .noCredentialConfigured(provider)
        case .contextTooLarge:
            return .invalidContext
        case .streamingError(let msg):
            return .networkError(msg)
        case .unsupported(let msg):
            return .apiError(msg)
        }
    }

    /// A readable message for transport errors (offline, server not running, timeout).
    static func describe(_ error: URLError, provider: AIProvider) -> String {
        switch error.code {
        case .cannotConnectToHost, .cannotFindHost:
            if provider == .ollama {
                return "Could not reach Ollama at \(EditorSettings.ollamaURL). Start it with `ollama serve` or change the address in Settings › AI."
            }
            return "Could not connect to \(provider.displayName). Check your internet connection."
        case .notConnectedToInternet, .networkConnectionLost:
            return "You appear to be offline."
        case .timedOut:
            return "\(provider.displayName) did not answer in time. Try again."
        default:
            return error.localizedDescription
        }
    }
}

// MARK: - Persistence Extensions

/// Persistence helpers (load/save of history, provider and context).
extension ChatReducer {
    /// Restore chat history from UserDefaults on app launch
    public static func loadPersistedHistory() -> [ChatMessage] {
        guard let data = UserDefaults.standard.data(forKey: "ai.chat.history") else {
            return []
        }

        do {
            return try JSONDecoder().decode([ChatMessage].self, from: data)
        } catch {
            logger.error("Failed to load chat history: \(error)")
            return []
        }
    }

    /// Load persisted provider preference
    /// The provider a new chat starts with: Settings › AI › Default provider, else the one used last.
    public static func loadPersistedProvider() -> AIProvider {
        for key in [SettingsKey.aiDefaultProvider, "ai.chat.selectedProvider"] {
            if let rawValue = UserDefaults.standard.string(forKey: key), let provider = AIProvider(rawValue: rawValue),
               AIProvider.chatProviders.contains(provider) {
                return provider
            }
        }
        return .claude
    }

    /// Load persisted context
    public static func loadPersistedContext() -> ChatContext? {
        guard let data = UserDefaults.standard.data(forKey: "ai.chat.selectedContext") else {
            return nil
        }

        do {
            return try JSONDecoder().decode(ChatContext.self, from: data)
        } catch {
            logger.error("Failed to load context: \(error)")
            return nil
        }
    }
}
