import Foundation
import LanguageKit

/// The answer to one request of a `.http` file.
struct HTTPResponseInfo: Equatable, Sendable {
    var request: String
    var status: Int
    var statusText: String
    var headers: [HTTPHeader]
    var body: String
    var bytes: Int
    var duration: TimeInterval
    var contentType: String

    /// 2xx.
    var isSuccess: Bool { (200..<300).contains(status) }

    /// The body as indented JSON when it is JSON, else as received.
    var prettyBody: String {
        let json = contentType.lowercased().contains("json") || body.hasPrefix("{") || body.hasPrefix("[")
        return (json ? HTTPFile.prettyJSON(body) : nil) ?? body
    }
}

/// Where the environments of a `.http` file live: `http-client.env.json` next to it, plus the private file.
enum HTTPEnvironmentFiles {
    static let names = ["http-client.env.json", "http-client.private.env.json"]

    /// Environment name → variables for the `.http` file at `path`; the private file wins.
    static func load(besides path: String) -> [String: [String: String]] {
        let folder = (path as NSString).deletingLastPathComponent
        var result: [String: [String: String]] = [:]
        for name in names {
            let file = (folder as NSString).appendingPathComponent(name)
            guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            for (environment, variables) in HTTPFile.parseEnvironments(json: text) {
                result[environment, default: [:]].merge(variables) { _, new in new }
            }
        }
        return result
    }
}

#if os(macOS)
import Combine

/// The HTTP client: sends the requests of `.http` files with URLSession and keeps the last response.
@MainActor
final class HTTPModel: ObservableObject {
    @Published private(set) var response: HTTPResponseInfo?
    @Published var message: String?
    @Published private(set) var isSending = false
    @Published private(set) var environments: [String: [String: String]] = [:]
    @Published var environment: String = ""

    private var task: Task<Void, Never>?

    /// Reads the environment files beside `path` and keeps the chosen environment when it still exists.
    func loadEnvironments(besides path: String) {
        environments = HTTPEnvironmentFiles.load(besides: path)
        if !environments.keys.contains(environment) { environment = environments.keys.sorted().first ?? "" }
    }

    var environmentNames: [String] { environments.keys.sorted() }

    /// Sends `request` after filling in the variables of the file and the chosen environment.
    func send(_ request: HTTPRequestSpec, fileVariables: [String: String]) {
        task?.cancel()
        let variables = fileVariables.merging(environments[environment] ?? [:]) { _, new in new }
        let resolved = HTTPFile.resolve(request, variables: variables)
        if !resolved.missing.isEmpty {
            message = "No value for " + resolved.missing.map { "{{\($0)}}" }.joined(separator: ", ")
                + (environments.isEmpty ? ". Define it with @name = value, or add http-client.env.json." : ".")
            return
        }
        guard let url = URL(string: resolved.request.url), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            message = "“\(resolved.request.url)” is not an http or https address."
            return
        }
        var urlRequest = URLRequest(url: url, timeoutInterval: 60)
        urlRequest.httpMethod = resolved.request.method
        for header in resolved.request.headers { urlRequest.setValue(header.value, forHTTPHeaderField: header.name) }
        if !resolved.request.body.isEmpty { urlRequest.httpBody = Data(resolved.request.body.utf8) }
        let label = resolved.request.method + " " + resolved.request.url
        message = nil
        isSending = true
        task = Task { [weak self] in
            let started = Date()
            do {
                let (data, reply) = try await URLSession.shared.data(for: urlRequest)
                guard !Task.isCancelled else { return }
                let http = reply as? HTTPURLResponse
                let headers = (http?.allHeaderFields ?? [:]).compactMap { key, value -> HTTPHeader? in
                    guard let name = key as? String else { return nil }
                    return HTTPHeader(name: name, value: String(describing: value))
                }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                let status = http?.statusCode ?? 0
                self?.response = HTTPResponseInfo(
                    request: label, status: status,
                    statusText: HTTPURLResponse.localizedString(forStatusCode: status).capitalized,
                    headers: headers,
                    body: String(data: data, encoding: .utf8) ?? "(\(data.count) bytes of binary data)",
                    bytes: data.count, duration: Date().timeIntervalSince(started),
                    contentType: http?.value(forHTTPHeaderField: "Content-Type") ?? "")
                self?.isSending = false
            } catch {
                guard !Task.isCancelled else { return }
                self?.message = error.localizedDescription
                self?.isSending = false
            }
        }
    }

    func cancel() {
        task?.cancel()
        isSending = false
    }
}
#endif
