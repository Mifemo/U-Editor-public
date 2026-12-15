import Foundation

/// Settings resolved from `.editorconfig` files for one source file (https://editorconfig.org).
public struct EditorConfigSettings: Sendable, Equatable {
    /// `indent_style`: indent with spaces or tabs.
    public enum IndentStyle: String, Sendable { case space, tab }
    /// `end_of_line`: line ending style (`\n`, `\r\n` or `\r`).
    public enum EndOfLine: String, Sendable { case lf, crlf, cr }

    public var indentStyle: IndentStyle?
    /// Number of columns per indentation level. `indent_size = tab` resolves to `tabWidth`.
    public var indentSize: Int?
    public var tabWidth: Int?
    public var endOfLine: EndOfLine?
    public var trimTrailingWhitespace: Bool?
    public var insertFinalNewline: Bool?
    public var charset: String?

    public init() {}
}

/// Minimal `.editorconfig` reader: parsing, glob matching and the directory walk that merges files.
public enum EditorConfig {
    /// One `[glob]` section with its lowercase keys.
    public struct Section: Sendable, Equatable {
        public let glob: String
        public let properties: [String: String]
    }

    /// Parses the text of an `.editorconfig` file.
    /// - Returns: whether it declares `root = true` and its sections in file order.
    public static func parse(_ text: String) -> (isRoot: Bool, sections: [Section]) {
        var isRoot = false
        var sections: [Section] = []
        var currentGlob: String?
        var current: [String: String] = [:]

        func flush() {
            if let glob = currentGlob { sections.append(Section(glob: glob, properties: current)) }
            current = [:]
        }

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }

            if line.hasPrefix("["), line.hasSuffix("]"), line.count >= 2 {
                flush()
                currentGlob = String(line.dropFirst().dropLast())
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if currentGlob == nil {
                if key == "root" { isRoot = value.lowercased() == "true" }
            } else {
                current[key] = value
            }
        }
        flush()
        return (isRoot, sections)
    }

    /// Resolves the settings that apply to `filePath` by reading every `.editorconfig` from the file's
    /// directory up to the first one with `root = true` (or the filesystem root). Files closer to the source file
    /// and later sections win.
    public static func settings(forFile filePath: String) -> EditorConfigSettings {
        let fileURL = URL(fileURLWithPath: filePath).standardizedFileURL
        // Walk up with string paths: `URL.deletingLastPathComponent()` turns "/" into "/..", so the "reached the
        // root" check never matched and the loop climbed "/../../.." forever (hanging Format and `u-editor format`).
        var directoryPath = (fileURL.path as NSString).deletingLastPathComponent
        var configs: [(directory: URL, sections: [Section])] = []

        while !directoryPath.isEmpty {
            let directory = URL(fileURLWithPath: directoryPath, isDirectory: true)
            let configURL = directory.appendingPathComponent(".editorconfig")
            if let data = try? Data(contentsOf: configURL), let text = String(data: data, encoding: .utf8) {
                let parsed = parse(text)
                configs.append((directory, parsed.sections))
                if parsed.isRoot { break }
            }
            let parent = (directoryPath as NSString).deletingLastPathComponent
            if parent == directoryPath { break }
            directoryPath = parent
        }

        var merged: [String: String] = [:]
        for config in configs.reversed() { // farthest first, nearest last so it overrides
            let relative = relativePath(of: fileURL.path, to: config.directory.path)
            for section in config.sections where matches(glob: section.glob, relativePath: relative) {
                for (key, value) in section.properties { merged[key] = value }
            }
        }
        return resolve(merged)
    }

    /// Converts raw key/value pairs into typed settings (`unset` removes a value).
    public static func resolve(_ properties: [String: String]) -> EditorConfigSettings {
        var settings = EditorConfigSettings()
        func value(_ key: String) -> String? {
            guard let raw = properties[key]?.lowercased(), raw != "unset" else { return nil }
            return raw
        }
        settings.indentStyle = value("indent_style").flatMap(EditorConfigSettings.IndentStyle.init(rawValue:))
        settings.tabWidth = value("tab_width").flatMap { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
        if let size = value("indent_size") {
            settings.indentSize = size == "tab" ? settings.tabWidth : Int(size).flatMap { $0 > 0 ? $0 : nil }
        }
        settings.endOfLine = value("end_of_line").flatMap(EditorConfigSettings.EndOfLine.init(rawValue:))
        settings.trimTrailingWhitespace = value("trim_trailing_whitespace").map { $0 == "true" }
        settings.insertFinalNewline = value("insert_final_newline").map { $0 == "true" }
        settings.charset = value("charset")
        return settings
    }

    /// True if the EditorConfig `glob` matches `relativePath` (path relative to the `.editorconfig` directory,
    /// using `/`). A glob without `/` matches the file name at any depth.
    public static func matches(glob: String, relativePath: String) -> Bool {
        guard let regex = regex(for: glob) else { return false }
        let range = NSRange(location: 0, length: (relativePath as NSString).length)
        return regex.firstMatch(in: relativePath, options: [], range: range) != nil
    }

    // MARK: - Glob translation

    static func regex(for glob: String) -> NSRegularExpression? {
        var pattern = glob
        let anchored = pattern.contains("/")
        if pattern.hasPrefix("/") { pattern.removeFirst() }
        let body = translate(Array(pattern))
        return try? NSRegularExpression(pattern: (anchored ? "^" : "^(?:.*/)?") + body + "$")
    }

    /// Translates glob syntax (`*`, `**`, `?`, `[set]`, `{a,b}`, `{1..3}`) to a regular expression body.
    private static func translate(_ chars: [Character]) -> String {
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            switch c {
            case "*":
                if i + 1 < chars.count, chars[i + 1] == "*" {
                    out += ".*"
                    i += 1
                } else {
                    out += "[^/]*"
                }
            case "?":
                out += "[^/]"
            case "[":
                if let close = chars[(i + 1)...].firstIndex(of: "]"), close > i + 1 {
                    var set = String(chars[(i + 1)..<close])
                    var negate = false
                    if set.hasPrefix("!") { negate = true; set.removeFirst() }
                    let escaped = set.replacingOccurrences(of: "\\", with: "\\\\")
                    out += "[" + (negate ? "^" : "") + escaped + "]"
                    i = close
                } else {
                    out += "\\["
                }
            case "{":
                if let close = matchingBrace(chars, from: i) {
                    let inner = Array(chars[(i + 1)..<close])
                    out += translateBraces(inner)
                    i = close
                } else {
                    out += "\\{"
                }
            case "\\":
                if i + 1 < chars.count {
                    i += 1
                    out += NSRegularExpression.escapedPattern(for: String(chars[i]))
                } else {
                    out += "\\\\"
                }
            default:
                out += NSRegularExpression.escapedPattern(for: String(c))
            }
            i += 1
        }
        return out
    }

    private static func matchingBrace(_ chars: [Character], from start: Int) -> Int? {
        var depth = 0
        var i = start
        while i < chars.count {
            if chars[i] == "\\" { i += 2; continue }
            if chars[i] == "{" { depth += 1 }
            if chars[i] == "}" {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }

    private static func translateBraces(_ inner: [Character]) -> String {
        let text = String(inner)
        // Numeric range: {1..3}
        let parts = text.components(separatedBy: "..")
        if parts.count == 2, let low = Int(parts[0]), let high = Int(parts[1]), low <= high, high - low <= 1000 {
            return "(?:" + (low...high).map(String.init).joined(separator: "|") + ")"
        }
        // Alternatives split on top-level commas.
        var alternatives: [[Character]] = [[]]
        var depth = 0
        var i = 0
        while i < inner.count {
            let c = inner[i]
            if c == "\\", i + 1 < inner.count {
                alternatives[alternatives.count - 1] += [c, inner[i + 1]]
                i += 2
                continue
            }
            if c == "{" { depth += 1 }
            if c == "}" { depth -= 1 }
            if c == ",", depth == 0 {
                alternatives.append([])
            } else {
                alternatives[alternatives.count - 1].append(c)
            }
            i += 1
        }
        if alternatives.count == 1 { // no comma: braces are literal
            return "\\{" + translate(inner) + "\\}"
        }
        return "(?:" + alternatives.map(translate).joined(separator: "|") + ")"
    }

    private static func relativePath(of path: String, to directory: String) -> String {
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : (path as NSString).lastPathComponent
    }
}
