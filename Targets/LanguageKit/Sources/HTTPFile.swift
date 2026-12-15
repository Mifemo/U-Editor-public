import Foundation

/// One header line of a request.
public struct HTTPHeader: Sendable, Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// One request of a `.http` / `.rest` file.
public struct HTTPRequestSpec: Sendable, Equatable, Identifiable {
    public var name: String
    public var method: String
    public var url: String
    public var headers: [HTTPHeader]
    public var body: String
    /// 0-based line of the request line in the file.
    public var line: Int
    /// 0-based last line of the request block.
    public var lastLine: Int

    public var id: Int { line }

    public init(name: String, method: String, url: String, headers: [HTTPHeader] = [], body: String = "",
                line: Int = 0, lastLine: Int = 0) {
        self.name = name
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.line = line
        self.lastLine = lastLine
    }

    /// "GET /users" style label for lists.
    public var title: String { name.isEmpty ? method + " " + url : name }
}

/// A parsed `.http` file: its `@name = value` variables and its requests, in file order.
public struct HTTPDocument: Sendable, Equatable {
    public var variables: [String: String]
    public var requests: [HTTPRequestSpec]

    public init(variables: [String: String] = [:], requests: [HTTPRequestSpec] = []) {
        self.variables = variables
        self.requests = requests
    }

    /// The request whose block covers 0-based `line`, else the nearest one above.
    public func request(atLine line: Int) -> HTTPRequestSpec? {
        if let hit = requests.first(where: { $0.line <= line && line <= $0.lastLine }) { return hit }
        return requests.last { $0.lastLine < line }
    }
}

/// The result of filling `{{variables}}` into a request.
public struct HTTPResolved: Sendable, Equatable {
    public var request: HTTPRequestSpec
    /// Variables that had no value; left as `{{name}}` in the request.
    public var missing: [String]
}

/// Parser and helpers for `.http` files (the format of the JetBrains and VS Code REST clients). Pure.
public enum HTTPFile {
    public static let methods: Set<String> = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS", "TRACE", "CONNECT"]

    /// True for the file names the client handles.
    public static func isHTTPFile(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return ext == "http" || ext == "rest"
    }

    /// Splits at `###` lines, reads `@name = value` variables and the request of each block.
    public static func parse(_ text: String) -> HTTPDocument {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var variables: [String: String] = [:]
        var requests: [HTTPRequestSpec] = []

        // Block boundaries.
        var blocks: [(start: Int, end: Int, title: String)] = []
        var start = 0
        var title = ""
        for (index, line) in lines.enumerated() where line.hasPrefix("###") {
            blocks.append((start, index - 1, title))
            start = index + 1
            title = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        }
        blocks.append((start, lines.count - 1, title))

        for block in blocks where block.start <= block.end {
            var name = block.title
            var index = block.start
            var requestLine: String?
            var requestIndex = 0
            // Preamble: blank lines, comments, `@var = value`, `# @name x`.
            while index <= block.end {
                let raw = lines[index]
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.isEmpty {
                    index += 1
                } else if line.hasPrefix("#") || line.hasPrefix("//") {
                    let comment = line.drop { $0 == "#" || $0 == "/" }.trimmingCharacters(in: .whitespaces)
                    if comment.hasPrefix("@name "), name.isEmpty || block.title == name {
                        name = comment.dropFirst("@name ".count).trimmingCharacters(in: .whitespaces)
                    }
                    index += 1
                } else if line.hasPrefix("@"), let (key, value) = variableAssignment(line) {
                    variables[key] = value
                    index += 1
                } else {
                    requestLine = line
                    requestIndex = index
                    index += 1
                    break
                }
            }
            guard let requestLine, let parsed = parseRequestLine(requestLine) else { continue }
            var url = parsed.url
            // Continuation lines: `?a=1` and `&b=2`.
            while index <= block.end {
                let line = lines[index].trimmingCharacters(in: .whitespaces)
                guard line.hasPrefix("?") || line.hasPrefix("&") else { break }
                url += line
                index += 1
            }
            var headers: [HTTPHeader] = []
            while index <= block.end {
                let line = lines[index]
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { index += 1; break }
                if trimmed.hasPrefix("#") || trimmed.hasPrefix("//") { index += 1; continue }
                guard let colon = line.firstIndex(of: ":") else { break }
                headers.append(HTTPHeader(name: String(line[..<colon]).trimmingCharacters(in: .whitespaces),
                                          value: String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
                index += 1
            }
            var bodyLines = index <= block.end ? Array(lines[index...block.end]) : []
            while let last = bodyLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty { bodyLines.removeLast() }
            requests.append(HTTPRequestSpec(name: name, method: parsed.method, url: url, headers: headers,
                                            body: bodyLines.joined(separator: "\n"), line: requestIndex,
                                            lastLine: max(requestIndex, block.end)))
        }
        return HTTPDocument(variables: variables, requests: requests)
    }

    private static func variableAssignment(_ line: String) -> (String, String)? {
        guard let equals = line.firstIndex(of: "=") else { return nil }
        let key = line[line.index(after: line.startIndex)..<equals].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !key.contains(" ") else { return nil }
        return (key, String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces))
    }

    private static func parseRequestLine(_ line: String) -> (method: String, url: String)? {
        var parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else { return nil }
        var method = "GET"
        if methods.contains(parts[0].uppercased()) {
            method = parts.removeFirst().uppercased()
        }
        // A trailing HTTP version is not part of the URL.
        if parts.count > 1, parts[parts.count - 1].uppercased().hasPrefix("HTTP/") { parts.removeLast() }
        guard !parts.isEmpty else { return nil }
        let url = parts.joined(separator: " ")
        // A bare first word that is not a method and not a URL is not a request.
        guard url.contains("/") || url.contains("{{") || url.contains(":") else { return nil }
        return (method, url)
    }

    // MARK: Environments

    /// Reads `http-client.env.json`: `{"dev": {"host": "…"}, "$shared": {…}}`. The result maps an environment name to
    /// its variables with `$shared` already merged in; `$shared` itself is not listed. Values that are not strings
    /// are written as text.
    public static func parseEnvironments(json: String) -> [String: [String: String]] {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        func flatten(_ value: Any?) -> [String: String] {
            guard let dict = value as? [String: Any] else { return [:] }
            var result: [String: String] = [:]
            for (key, raw) in dict {
                if let text = raw as? String { result[key] = text }
                else if let number = raw as? NSNumber { result[key] = number.stringValue }
            }
            return result
        }
        let shared = flatten(object["$shared"])
        var result: [String: [String: String]] = [:]
        for (name, value) in object where name != "$shared" {
            result[name] = shared.merging(flatten(value)) { _, new in new }
        }
        return result
    }

    // MARK: Variables

    /// Fills `{{name}}` in the URL, headers and body from `variables` (file variables are expanded first, so they may
    /// refer to each other). `{{$uuid}}`, `{{$timestamp}}`, `{{$isoTimestamp}}` and `{{$randomInt}}` are built in.
    public static func resolve(_ request: HTTPRequestSpec, variables: [String: String], now: Date = Date()) -> HTTPResolved {
        var expanded = variables
        for _ in 0..<4 {
            for (key, value) in expanded {
                expanded[key] = substitute(value, variables: variables, now: now).text
            }
        }
        var missing: [String] = []
        func fill(_ text: String) -> String {
            let result = substitute(text, variables: expanded, now: now)
            for name in result.missing where !missing.contains(name) { missing.append(name) }
            return result.text
        }
        var copy = request
        copy.url = fill(request.url)
        copy.headers = request.headers.map { HTTPHeader(name: fill($0.name), value: fill($0.value)) }
        copy.body = fill(request.body)
        return HTTPResolved(request: copy, missing: missing)
    }

    /// Replaces `{{name}}` occurrences; unknown names stay as written and are listed in `missing`.
    public static func substitute(_ text: String, variables: [String: String], now: Date = Date()) -> (text: String, missing: [String]) {
        guard text.contains("{{") else { return (text, []) }
        var result = ""
        var missing: [String] = []
        var rest = Substring(text)
        while let open = rest.range(of: "{{") {
            result += rest[..<open.lowerBound]
            guard let close = rest.range(of: "}}", range: open.upperBound..<rest.endIndex) else {
                result += rest[open.lowerBound...]
                rest = ""
                break
            }
            let name = rest[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespaces)
            if let value = variables[name] ?? builtIn(name, now: now) {
                result += value
            } else {
                result += rest[open.lowerBound..<close.upperBound]
                if !missing.contains(name) { missing.append(name) }
            }
            rest = rest[close.upperBound...]
        }
        result += rest
        return (result, missing)
    }

    private static func builtIn(_ name: String, now: Date) -> String? {
        switch name {
        case "$uuid", "$guid": return UUID().uuidString.lowercased()
        case "$timestamp": return String(Int(now.timeIntervalSince1970))
        case "$isoTimestamp":
            let formatter = ISO8601DateFormatter()
            return formatter.string(from: now)
        case "$randomInt": return String(Int.random(in: 0..<1000))
        default: return nil
        }
    }

    // MARK: Response text

    /// `text` as indented JSON with sorted keys, or nil when it is not a JSON object or array.
    public static func prettyJSON(_ text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              object is [String: Any] || object is [Any],
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let result = String(data: pretty, encoding: .utf8) else { return nil }
        return result.replacingOccurrences(of: "\\/", with: "/")
    }
}
