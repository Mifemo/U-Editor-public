import Foundation

/// The local Ollama server's model management API: list, pull (with progress) and delete models.
struct OllamaClient {
    let baseURL: URL

    init(baseURL: String = EditorSettings.ollamaURL) {
        self.baseURL = URL(string: baseURL) ?? URL(fileURLWithPath: "/")
    }

    struct Model: Identifiable, Equatable, Decodable {
        let name: String
        let size: Int64
        var id: String { name }
    }

    struct PullProgress: Equatable {
        var status: String
        var completed: Int64 = 0
        var total: Int64 = 0
        var fraction: Double? { total > 0 ? min(1, Double(completed) / Double(total)) : nil }
    }

    enum OllamaError: LocalizedError {
        case server(String)
        var errorDescription: String? {
            switch self {
            case .server(let message): return message
            }
        }
    }

    func models() async throws -> [Model] {
        struct Response: Decodable { let models: [Model] }
        let (data, response) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("api/tags"))
        try check(response, data)
        return try JSONDecoder().decode(Response.self, from: data).models.sorted { $0.name < $1.name }
    }

    /// Downloads `name` ("llama3.2", "qwen2.5-coder:7b"); `progress` is called for every status line.
    func pull(_ name: String, progress: @escaping (PullProgress) -> Void) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/pull"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": name, "stream": true])
        request.timeoutInterval = 3600
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            // The error body says why ("pull model manifest: file does not exist").
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 16_384 { break }
            }
            try check(response, body)
        }
        for try await line in bytes.lines {
            guard let update = Self.parseProgressLine(line) else { continue }
            if let error = update.error { throw OllamaError.server(error) }
            progress(update.progress)
        }
    }

    func delete(_ name: String) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/delete"))
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["model": name])
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
    }

    /// One line of the streamed pull response: {"status":"downloading …","total":123,"completed":45} or {"error":"…"}.
    static func parseProgressLine(_ line: String) -> (progress: PullProgress, error: String?)? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let progress = PullProgress(status: json["status"] as? String ?? "",
                                    completed: (json["completed"] as? NSNumber)?.int64Value ?? 0,
                                    total: (json["total"] as? NSNumber)?.int64Value ?? 0)
        return (progress, json["error"] as? String)
    }

    private func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return }
        let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
        throw OllamaError.server(message ?? "Ollama answered with status \(http.statusCode)")
    }
}
