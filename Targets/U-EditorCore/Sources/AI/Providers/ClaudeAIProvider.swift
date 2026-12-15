import Foundation

/// Anthropic Messages API client (`/v1/messages`) with SSE streaming. The key is sent in the `x-api-key` header.
final class ClaudeAIProvider: AIProviderProtocol, Sendable {
    private let apiKey: String
    private let model: String
    private static let baseURL = "https://api.anthropic.com/v1"
    private static let apiVersion = "2023-06-01"

    init(apiKey: String, model: String = "claude-opus-5-5") {
        self.apiKey = apiKey
        self.model = model
    }

    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse {
        let payload = buildRequestPayload(request)
        let data = try JSONSerialization.data(withJSONObject: payload)

        var urlRequest = URLRequest(url: URL(string: "\(Self.baseURL)/messages")!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if Self.supportsServerSideFallback(resolvedModel(request)) {
            urlRequest.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        urlRequest.httpBody = data

        let (responseData, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIProviderError.networkError("Invalid response")
        }

        switch httpResponse.statusCode {
        case 200:
            let decoder = JSONDecoder()
            let result = try decoder.decode(ClaudeResponse.self, from: responseData)
            let content = result.content.compactMap(\.text).joined()
            return ChatResponse(
                content: content,
                model: result.model,
                tokensUsed: result.usage.output_tokens,
                finishReason: result.stop_reason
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
                    var payload = buildRequestPayload(request)
                    payload["stream"] = true
                    let data = try JSONSerialization.data(withJSONObject: payload)

                    var urlRequest = URLRequest(url: URL(string: "\(Self.baseURL)/messages")!)
                    urlRequest.httpMethod = "POST"
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    urlRequest.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                    urlRequest.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
                    if Self.supportsServerSideFallback(resolvedModel(request)) {
                        urlRequest.setValue(Self.fallbackBeta, forHTTPHeaderField: "anthropic-beta")
                    }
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
                            if let chunk = try parseClaudeStreamChunk(jsonStr) {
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

    private func buildRequestPayload(_ request: ChatRequest) -> [String: Any] {
        var payload: [String: Any] = [:]

        var messages: [[String: Any]] = []
        // The Messages API has no "system" role: system messages are folded into the top-level `system` field.
        let systemFromMessages = request.messages.filter { $0.role == .system }.map(\.content)
        for msg in request.messages where msg.role != .system {
            messages.append([
                "role": msg.role.rawValue,
                "content": msg.content
            ])
        }

        let model = resolvedModel(request)
        payload["model"] = model
        payload["messages"] = messages
        payload["max_tokens"] = request.maxTokens ?? 16000
        if Self.supportsServerSideFallback(model) {
            // If a safety classifier declines the request, the API retries it on a suitable fallback model.
            payload["fallbacks"] = "default"
        }

        let systemParts = ([request.systemPrompt].compactMap { $0 }) + systemFromMessages
        if !systemParts.isEmpty {
            payload["system"] = systemParts.joined(separator: "\n\n")
        }
        if let stops = request.stopSequences, !stops.isEmpty {
            payload["stop_sequences"] = stops
        }

        // Current Claude models choose their own sampling and reject a non-default temperature (HTTP 400), so it is
        // only sent to the older models that still accept it.
        if Self.acceptsTemperature(model) {
            payload["temperature"] = request.temperature
        }

        return payload
    }

    private static let fallbackBeta = "server-side-fallback-2026-07-01"

    private func resolvedModel(_ request: ChatRequest) -> String {
        let requested = request.model?.trimmingCharacters(in: .whitespaces) ?? ""
        return requested.isEmpty ? model : requested
    }

    /// Models that accept `fallbacks: "default"` on the Claude API.
    private static func supportsServerSideFallback(_ model: String) -> Bool {
        ["claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-fable-5-1"].contains(model)
    }

    /// Older models (Claude 3.x, 4.0-4.6 Sonnet/Opus, Haiku 4.5) still take a sampling temperature.
    private static func acceptsTemperature(_ model: String) -> Bool {
        let legacy = ["claude-3", "claude-sonnet-4-0", "claude-opus-4-0", "claude-sonnet-4-5", "claude-opus-4-5",
                      "claude-opus-4-1", "claude-sonnet-4-6", "claude-opus-4-6", "claude-haiku-4-5",
                      "claude-sonnet-4-2", "claude-opus-4-2"]
        return legacy.contains { model.hasPrefix($0) }
    }

    private func parseClaudeStreamChunk(_ jsonStr: String) throws -> StreamChunk? {
        guard let data = jsonStr.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        // Unknown or unusual events (ping, message_start, ...) must not abort the stream.
        guard let event = try? decoder.decode(ClaudeStreamEvent.self, from: data) else { return nil }

        switch event.type {
        case "error":
            throw AIProviderError.streamingError(ProviderHTTPError.extractMessage(from: jsonStr) ?? jsonStr)
        case "content_block_delta":
            if let delta = event.delta, delta.type == "text_delta", let text = delta.text {
                return StreamChunk(text: text, isDone: false)
            }
        case "message_delta":
            // Tell the user why an answer ended early instead of silently stopping.
            switch event.delta?.stop_reason {
            case "refusal":
                return StreamChunk(text: "\n\n_The model declined to answer this request._", isDone: false, finishReason: "refusal")
            case "max_tokens":
                return StreamChunk(text: "\n\n_The answer was cut off at the maximum length (Settings › AI)._", isDone: false, finishReason: "max_tokens")
            default:
                break
            }
        case "message_stop":
            return StreamChunk(text: "", isDone: true, finishReason: "stop")
        default:
            break
        }

        return nil
    }
}

// MARK: - Codable Models

/// Messages API response body.
private struct ClaudeResponse: Decodable {
    let model: String
    let content: [ClaudeContent]
    let usage: ClaudeUsage
    let stop_reason: String? // null while a turn is paused
}

/// One content block of a response (text).
private struct ClaudeContent: Decodable {
    let type: String
    let text: String?
}

/// Token usage counters.
private struct ClaudeUsage: Decodable {
    let input_tokens: Int
    let output_tokens: Int
}

/// One SSE event; only `type` and `delta` are used.
private struct ClaudeStreamEvent: Decodable {
    let type: String
    let delta: ClaudeDelta?

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case type
        case delta
    }
}

/// The incremental payload of a `content_block_delta` event.
private struct ClaudeDelta: Decodable {
    let type: String? // absent on `message_delta` events
    let text: String?
    let stop_reason: String? // only on `message_delta` events
}
