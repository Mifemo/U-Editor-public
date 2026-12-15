import Foundation

/// Small helpers for streaming response formats.
struct StreamingResponseHandler: Sendable {
    /// Placeholder for provider-agnostic SSE handling: validates the `data:` prefix but always returns nil,
    /// because every provider parses its own payload (see `ClaudeAIProvider`, `OpenAIAIProvider`, ...).
    static func parseSSELine(_ line: String) throws -> StreamChunk? {
        guard line.hasPrefix("data:") else { return nil }

        let jsonStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        guard !jsonStr.isEmpty else { return nil }

        // This is provider-agnostic; actual parsing happens in each provider
        // This is a utility for common SSE format handling
        return nil
    }

    /// Parses one line of Ollama's newline-delimited JSON stream (`{"response": "...", "done": false}`).
    static func parseOllamaNDJSON(_ line: String) throws -> StreamChunk? {
        guard let data = line.data(using: .utf8) else { return nil }

        let decoder = JSONDecoder()
        if let response = try? decoder.decode(OllamaStreamMessage.self, from: data) {
            return StreamChunk(
                text: response.response,
                isDone: response.done ?? false
            )
        }

        return nil
    }
}

/// Minimal decode of an Ollama stream line.
private struct OllamaStreamMessage: Decodable {
    let response: String
    let done: Bool?
}

// MARK: - URLSession Streaming Adapter

/// Streams the lines of an HTTP response as they arrive. Requests with a body are sent as POST.
actor AsyncURLSessionStreamingAdapter: Sendable {
    static let shared = AsyncURLSessionStreamingAdapter()

    func streamRequest(
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var urlRequest = URLRequest(url: url)
                    headers.forEach { key, value in
                        urlRequest.setValue(value, forHTTPHeaderField: key)
                    }
                    if let body = body {
                        // A body on the default GET would be ignored by URLSession.
                        urlRequest.httpMethod = "POST"
                        urlRequest.httpBody = body
                    }

                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)

                    guard let httpResponse = response as? HTTPURLResponse,
                          (200...299).contains(httpResponse.statusCode)
                    else {
                        throw AIProviderError.networkError("HTTP error")
                    }

                    for try await line in bytes.lines {
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty {
                            continuation.yield(trimmed)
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
}
