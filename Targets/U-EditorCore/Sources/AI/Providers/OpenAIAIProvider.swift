import Foundation

/// OpenAI Chat Completions client (`/v1/chat/completions`) with SSE streaming (`data: [DONE]` terminator).
final class OpenAIAIProvider: AIProviderProtocol, Sendable {
    private let apiKey: String
    private let model: String
    private static let baseURL = "https://api.openai.com/v1"

    init(apiKey: String, model: String = "gpt-4o") {
        self.apiKey = apiKey
        self.model = model
    }

    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse {
        let payload = buildRequestPayload(request, streaming: false)
        let data = try JSONSerialization.data(withJSONObject: payload)

        var urlRequest = URLRequest(url: URL(string: "\(Self.baseURL)/chat/completions")!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.httpBody = data

        let (responseData, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIProviderError.networkError("Invalid response")
        }

        switch httpResponse.statusCode {
        case 200:
            let decoder = JSONDecoder()
            let result = try decoder.decode(OpenAIResponse.self, from: responseData)
            let content = result.choices.first?.message.content ?? ""
            return ChatResponse(
                content: content,
                model: result.model,
                tokensUsed: result.usage?.completion_tokens,
                finishReason: result.choices.first?.finish_reason
            )
        case 401:
            throw AIProviderError.invalidAPIKey
        case 429:
            throw AIProviderError.rateLimited(retryAfter: httpResponse.value(forHTTPHeaderField: "retry-after").flatMap { Int($0) })
        default:
            throw ProviderHTTPError.from(status: httpResponse.statusCode,
                                         body: String(data: responseData, encoding: .utf8) ?? "",
                                         retryAfter: httpResponse.value(forHTTPHeaderField: "retry-after"))
        }
    }

    /// Streams the answer as it is generated. The stream ends with an `isDone` chunk, or throws on network/API errors; cancelling the consumer cancels the request.
    func streamChat(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let payload = buildRequestPayload(request, streaming: true)
                    let data = try JSONSerialization.data(withJSONObject: payload)

                    var urlRequest = URLRequest(url: URL(string: "\(Self.baseURL)/chat/completions")!)
                    urlRequest.httpMethod = "POST"
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                    urlRequest.httpBody = data

                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw AIProviderError.networkError("Invalid response")
                    }
                    guard (200...299).contains(httpResponse.statusCode) else {
                        let error = await ProviderHTTPError.from(status: httpResponse.statusCode, bytes: bytes, response: httpResponse)
                        throw error
                    }

                    for try await line in bytes.lines {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty { continue }
                        if trimmed.hasPrefix("data:") {
                            let jsonStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                            // The SSE terminator is the line `data: [DONE]`, not a bare `[DONE]`.
                            if jsonStr == "[DONE]" {
                                continuation.yield(StreamChunk(text: "", isDone: true, finishReason: "stop"))
                                break
                            }
                            if let chunk = try parseOpenAIStreamChunk(jsonStr) {
                                continuation.yield(chunk)
                            }
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func buildRequestPayload(_ request: ChatRequest, streaming: Bool) -> [String: Any] {
        var payload: [String: Any] = [:]

        var messages: [[String: String]] = []
        if let systemPrompt = request.systemPrompt {
            messages.append(["role": "system", "content": systemPrompt])
        }
        for msg in request.messages {
            messages.append(["role": msg.role.rawValue, "content": msg.content])
        }

        let requested = request.model?.trimmingCharacters(in: .whitespaces) ?? ""
        let modelName = requested.isEmpty ? model : requested
        payload["model"] = modelName
        payload["messages"] = messages
        payload["stream"] = streaming

        // Reasoning models (o1, o3, o4-mini, ...) reject `temperature` and `max_tokens`.
        let isReasoningModel = Self.isReasoningModel(modelName)
        if !isReasoningModel { payload["temperature"] = request.temperature }
        if let maxTokens = request.maxTokens {
            if isReasoningModel {
                payload["max_completion_tokens"] = maxTokens
            } else {
                payload["max_tokens"] = min(maxTokens, Self.outputLimit(for: modelName))
            }
        }
        if let stops = request.stopSequences, !stops.isEmpty {
            payload["stop"] = Array(stops.prefix(4)) // the API accepts at most 4 stop sequences
        }

        return payload
    }

    /// o1, o3, o4-mini … ("o" followed by a digit).
    static func isReasoningModel(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard lower.hasPrefix("o"), lower.count > 1 else { return false }
        return lower[lower.index(after: lower.startIndex)].isNumber
    }

    /// The largest answer a chat model accepts (requests above it fail with HTTP 400).
    static func outputLimit(for name: String) -> Int {
        let lower = name.lowercased()
        if lower.hasPrefix("gpt-4.1") { return 32_768 }
        if lower.hasPrefix("gpt-4o") { return 16_384 }
        if lower.hasPrefix("gpt-3.5") { return 4_096 }
        if lower.hasPrefix("gpt-4") { return 8_192 }
        return 16_384
    }

    private func parseOpenAIStreamChunk(_ jsonStr: String) throws -> StreamChunk? {
        guard let data = jsonStr.data(using: .utf8) else { return nil }
        // Chunks without choices (usage, keep-alives) or with unexpected fields must not abort the stream.
        guard let response = try? JSONDecoder().decode(OpenAIStreamResponse.self, from: data) else { return nil }

        if let delta = response.choices.first?.delta, let text = delta.content {
            let isDone = response.choices.first?.finish_reason != nil
            return StreamChunk(text: text, isDone: isDone, finishReason: response.choices.first?.finish_reason)
        }

        return nil
    }
}

// MARK: - Codable Models

/// Chat completion response.
private struct OpenAIResponse: Decodable {
    let model: String
    let choices: [OpenAIChoice]
    let usage: OpenAIUsage?

    /// One completion choice.
    struct OpenAIChoice: Decodable {
        let message: OpenAIMessage
        let finish_reason: String?
    }

    /// The assistant message of a choice.
    struct OpenAIMessage: Decodable {
        let content: String
        let role: String
    }
}

/// One streamed chunk.
private struct OpenAIStreamResponse: Decodable {
    let choices: [OpenAIStreamChoice]

    /// A choice inside a streamed chunk.
    struct OpenAIStreamChoice: Decodable {
        let delta: OpenAIDelta?
        let finish_reason: String?
    }

    /// The incremental text of a streamed choice.
    struct OpenAIDelta: Decodable {
        let content: String?
        let role: String?
    }
}

/// Token usage counters.
private struct OpenAIUsage: Decodable {
    let prompt_tokens: Int
    let completion_tokens: Int
    let total_tokens: Int
}
