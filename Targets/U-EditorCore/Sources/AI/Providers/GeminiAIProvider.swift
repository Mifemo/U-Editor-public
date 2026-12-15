import Foundation

/// Google Gemini API client (`generateContent` / `streamGenerateContent?alt=sse`). The key is sent in the `x-goog-api-key` header.
final class GeminiAIProvider: AIProviderProtocol, Sendable {
    private let apiKey: String
    private let model: String
    private static let baseURL = "https://generativelanguage.googleapis.com/v1beta/models"

    /// Builds the endpoint URL for `method` (`generateContent` / `streamGenerateContent`). The API key is
    /// deliberately NOT part of the URL (it is sent in the `x-goog-api-key` header, see `makeRequest`), so it
    /// cannot leak through logs or proxies. Throws instead of force-unwrapping on an invalid model name.
    private func endpoint(_ method: String, model requestedModel: String? = nil, query: String? = nil) throws -> URL {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/:"))
        let trimmed = requestedModel?.trimmingCharacters(in: .whitespaces) ?? ""
        let model = trimmed.isEmpty ? self.model : trimmed
        guard let encodedModel = model.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: "\(Self.baseURL)/\(encodedModel):\(method)" + (query.map { "?\($0)" } ?? "")) else {
            throw AIProviderError.modelNotAvailable(model)
        }
        return url
    }

    private func makeRequest(url: URL, body: Data) -> URLRequest {
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.httpBody = body
        return urlRequest
    }

    init(apiKey: String, model: String = "gemini-2.0-flash") {
        self.apiKey = apiKey
        self.model = model
    }

    /// Sends the conversation and returns the complete answer (no streaming).
    func chat(request: ChatRequest) async throws -> ChatResponse {
        let payload = try buildRequestPayload(request, streaming: false)
        let data = try JSONEncoder().encode(payload)

        let urlRequest = makeRequest(url: try endpoint("generateContent", model: request.model), body: data)

        let (responseData, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIProviderError.networkError("Invalid response")
        }

        switch httpResponse.statusCode {
        case 200:
            let decoder = JSONDecoder()
            let result = try decoder.decode(GeminiResponse.self, from: responseData)
            let content = result.candidates.first?.content.parts.compactMap(\.text).joined() ?? ""
            return ChatResponse(
                content: content,
                model: model,
                tokensUsed: result.usageMetadata?.outputTokenCount,
                finishReason: result.candidates.first?.finishReason
            )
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
                    let payload = try buildRequestPayload(request, streaming: true)
                    let data = try JSONEncoder().encode(payload)

                    // `alt=sse` makes the API stream `data: {json}` lines; without it the response is one
                    // pretty-printed JSON array that cannot be decoded line by line.
                    let urlRequest = makeRequest(url: try endpoint("streamGenerateContent", model: request.model, query: "alt=sse"), body: data)

                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw AIProviderError.networkError("Invalid response")
                    }
                    guard (200...299).contains(httpResponse.statusCode) else {
                        let error = await ProviderHTTPError.from(status: httpResponse.statusCode, bytes: bytes, response: httpResponse)
                        throw error
                    }

                    for try await line in bytes.lines {
                        var trimmed = line.trimmingCharacters(in: .whitespaces)
                        if trimmed.hasPrefix("data:") {
                            trimmed = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        }
                        if trimmed.isEmpty { continue }

                        if let data = trimmed.data(using: .utf8) {
                            let decoder = JSONDecoder()
                            if let response = try? decoder.decode(GeminiResponse.self, from: data) {
                                if let parts = response.candidates.first?.content.parts {
                                    let text = parts.compactMap(\.text).joined()
                                    let isDone = response.candidates.first?.finishReason == "STOP"
                                    continuation.yield(StreamChunk(text: text, isDone: isDone, finishReason: response.candidates.first?.finishReason))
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

    private func buildRequestPayload(_ request: ChatRequest, streaming: Bool) throws -> GeminiRequestPayload {
        var contents: [GeminiContent] = []

        for msg in request.messages {
            if msg.role == .system {
                // System prompt handled via system_instruction
                continue
            }
            contents.append(GeminiContent(
                role: msg.role == .assistant ? "model" : "user",
                parts: [GeminiPart(text: msg.content)]
            ))
        }

        var systemInstruction: GeminiContent?
        if let systemPrompt = request.systemPrompt {
            systemInstruction = GeminiContent(
                role: "user",
                parts: [GeminiPart(text: systemPrompt)]
            )
        }

        return GeminiRequestPayload(
            system_instruction: systemInstruction,
            contents: contents,
            generationConfig: GeminiGenerationConfig(
                temperature: request.temperature,
                // Gemini 2.0 models answer with at most 8,192 tokens (more is rejected); 2.5 models allow 65,536.
                maxOutputTokens: min(request.maxTokens ?? 8192, request.model?.contains("2.5") == true ? 65_536 : 8_192)
            )
        )
    }
}

// MARK: - Codable Models

/// Request body: contents, optional system instruction and generation config.
private struct GeminiRequestPayload: Encodable {
    let system_instruction: GeminiContent?
    let contents: [GeminiContent]
    let generationConfig: GeminiGenerationConfig
}

/// A message in the request (role + parts).
private struct GeminiContent: Encodable {
    let role: String
    let parts: [GeminiPart]
}

/// A text part of a request message.
private struct GeminiPart: Encodable {
    let text: String
}

/// Sampling options (temperature, max output tokens).
private struct GeminiGenerationConfig: Encodable {
    let temperature: Double
    let maxOutputTokens: Int
}

/// Response body with candidates and usage.
private struct GeminiResponse: Decodable {
    let candidates: [GeminiCandidate]
    let usageMetadata: GeminiUsageMetadata?

    /// One generated candidate.
    struct GeminiCandidate: Decodable {
        let content: GeminiContent
        let finishReason: String?
    }

    /// Content of a response candidate.
    struct GeminiContent: Decodable {
        let parts: [GeminiPart]
    }

    /// A text part of a response candidate.
    struct GeminiPart: Decodable {
        let text: String?
    }
}

/// Token usage counters.
private struct GeminiUsageMetadata: Decodable {
    let promptTokenCount: Int?
    let outputTokenCount: Int?
}
