import Foundation

/// Client for a local Ollama server (`/api/chat`, newline-delimited JSON streaming); no API key needed.
final class OllamaAIProvider: AIProviderProtocol, Sendable {
    private let baseURL: URL
    private let model: String

    init(baseURL: String = "http://localhost:11434", model: String = "llama3.2") {
        // A malformed URL in the settings falls back to the default instead of crashing.
        self.baseURL = URL(string: baseURL.trimmingCharacters(in: .whitespaces)) ?? URL(string: "http://localhost:11434")!
        self.model = model
    }

    /// The model to use: the requested one, else the first installed model (the default may not be installed).
    private func resolvedModel(_ request: ChatRequest) async -> String {
        let requested = request.model?.trimmingCharacters(in: .whitespaces) ?? ""
        if !requested.isEmpty { return requested }
        if let installed = try? await OllamaClient(baseURL: baseURL.absoluteString).models(), !installed.isEmpty {
            return installed.first { $0.name.hasPrefix(model) }?.name ?? installed[0].name
        }
        return model
    }

    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse {
        let payload = buildRequestPayload(request, model: await resolvedModel(request), streaming: false)
        let data = try JSONEncoder().encode(payload)

        var urlRequest = URLRequest(url: baseURL.appendingPathComponent("/api/chat"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 120 // local models can take a while to load on the first request
        urlRequest.httpBody = data

        let (responseData, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIProviderError.networkError("Invalid response from Ollama")
        }

        switch httpResponse.statusCode {
        case 200:
            let decoder = JSONDecoder()
            let result = try decoder.decode(OllamaResponse.self, from: responseData)
            return ChatResponse(
                content: result.message.content,
                model: result.model,
                tokensUsed: nil,
                finishReason: "stop"
            )
        default:
            throw ProviderHTTPError.from(status: httpResponse.statusCode,
                                         body: String(data: responseData, encoding: .utf8) ?? "",
                                         retryAfter: nil)
        }
    }

    /// Streams the answer as it is generated. The stream ends with an `isDone` chunk, or throws on network/API errors; cancelling the consumer cancels the request.
    func streamChat(request: ChatRequest) -> AsyncThrowingStream<StreamChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let payload = buildRequestPayload(request, model: await resolvedModel(request), streaming: true)
                    let data = try JSONEncoder().encode(payload)

                    var urlRequest = URLRequest(url: baseURL.appendingPathComponent("/api/chat"))
                    urlRequest.httpMethod = "POST"
                    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    urlRequest.timeoutInterval = 120
                    urlRequest.httpBody = data

                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw AIProviderError.networkError("Invalid response from Ollama")
                    }
                    guard (200...299).contains(httpResponse.statusCode) else {
                        let error = await ProviderHTTPError.from(status: httpResponse.statusCode, bytes: bytes, response: httpResponse)
                        throw error
                    }

                    for try await line in bytes.lines {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty { continue }

                        if let data = trimmed.data(using: .utf8) {
                            let decoder = JSONDecoder()
                            if let message = ProviderHTTPError.extractMessage(from: trimmed), !trimmed.contains("\"message\":{") {
                                throw AIProviderError.streamingError(message)
                            }
                            if let response = try? decoder.decode(OllamaResponse.self, from: data) {
                                // The final line (`done: true`) has empty content; it must still be forwarded so
                                // consumers see the end-of-message marker.
                                let isDone = response.done ?? false
                                if !response.message.content.isEmpty || isDone {
                                    continuation.yield(StreamChunk(
                                        text: response.message.content,
                                        isDone: isDone,
                                        finishReason: isDone ? "stop" : nil
                                    ))
                                }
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

    private func buildRequestPayload(_ request: ChatRequest, model resolved: String, streaming: Bool) -> OllamaRequestPayload {
        var messages: [OllamaMessage] = []

        if let systemPrompt = request.systemPrompt {
            messages.append(OllamaMessage(role: "system", content: systemPrompt))
        }

        for msg in request.messages {
            messages.append(OllamaMessage(role: msg.role.rawValue, content: msg.content))
        }

        return OllamaRequestPayload(
            model: resolved,
            messages: messages,
            stream: streaming,
            options: OllamaOptions(temperature: request.temperature)
        )
    }
}

// MARK: - Codable Models

/// Request body: model, messages, stream flag and options.
private struct OllamaRequestPayload: Encodable {
    let model: String
    let messages: [OllamaMessage]
    let stream: Bool
    let options: OllamaOptions?
}

/// A chat message (role + content).
private struct OllamaMessage: Encodable {
    let role: String
    let content: String
}

/// Sampling options (temperature).
private struct OllamaOptions: Encodable {
    let temperature: Double?
}

/// One response/stream line.
private struct OllamaResponse: Decodable {
    let model: String
    let message: OllamaResponseMessage
    let done: Bool?

    /// The message inside a response line.
    struct OllamaResponseMessage: Decodable {
        let role: String
        let content: String
    }
}
