import Foundation

/// Turns a failed HTTP response of an AI provider into an `AIProviderError` that tells the user what went wrong
/// (the providers' JSON error message, the status code, rate limits) instead of a bare "HTTP error".
enum ProviderHTTPError {
    /// Reads (part of) the body of a failed streaming response and maps it.
    static func from(status: Int, bytes: URLSession.AsyncBytes, response: HTTPURLResponse) async -> AIProviderError {
        var body = ""
        do {
            for try await line in bytes.lines {
                body += line + "\n"
                if body.count > 16_000 { break }
            }
        } catch {
            // Keep whatever was read.
        }
        return from(status: status, body: body, retryAfter: response.value(forHTTPHeaderField: "retry-after"))
    }

    /// Maps a status code and response body.
    static func from(status: Int, body: String, retryAfter: String?) -> AIProviderError {
        let message = extractMessage(from: body)
            ?? String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
        switch status {
        case 401:
            return .invalidAPIKey
        case 429:
            return .rateLimited(retryAfter: retryAfter.flatMap { Int($0) })
        case 404:
            return .modelNotAvailable(message.isEmpty ? "HTTP 404" : message)
        default:
            return .networkError(message.isEmpty ? "HTTP \(status)" : "HTTP \(status): \(message)")
        }
    }

    /// The human-readable message of the usual error shapes:
    /// `{"error": {"message": …}}` (Anthropic, OpenAI, Gemini), `[{"error": {…}}]` (Gemini streaming),
    /// `{"error": "…"}` (Ollama) and `{"message": …}`.
    static func extractMessage(from body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        // SSE bodies may prefix the JSON with "event:"/"data:" lines.
        let jsonText = trimmed
            .components(separatedBy: "\n")
            .map { $0.hasPrefix("data:") ? String($0.dropFirst(5)) : $0 }
            .filter { !$0.hasPrefix("event:") }
            .joined(separator: "\n")
        guard let data = jsonText.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
        let object: [String: Any]?
        if let dict = json as? [String: Any] {
            object = dict
        } else if let array = json as? [[String: Any]] {
            object = array.first
        } else {
            object = nil
        }
        guard let object else { return nil }
        if let error = object["error"] as? [String: Any], let message = error["message"] as? String { return message }
        if let message = object["error"] as? String { return message }
        if let message = object["message"] as? String { return message }
        return nil
    }
}
