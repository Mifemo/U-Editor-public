import Foundation

/// An order-preserving JSON value. Numbers keep their source text.
public indirect enum JSONItem: Sendable, Equatable {
    public struct Member: Sendable, Equatable {
        public var key: String
        public var value: JSONItem
        public init(key: String, value: JSONItem) {
            self.key = key
            self.value = value
        }
    }

    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONItem])
    case object([Member])
}

/// Which JSON dialect to accept.
public enum JSONDialect: Sendable {
    /// Strict RFC 8259.
    case json
    /// Comments and trailing commas.
    case jsonc
    /// Comments, trailing commas, unquoted keys, single quotes, hex, leading plus, Infinity and NaN.
    case json5
}

/// A small tolerant JSON parser.
public struct JSONParser {
    private let s: [Unicode.Scalar]
    private var i = 0
    private let dialect: JSONDialect

    public init(text: String, dialect: JSONDialect) {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        self.s = scalars
        self.dialect = dialect
    }

    /// Parses one complete value.
    public static func parse(_ text: String, dialect: JSONDialect = .json) throws -> JSONItem {
        var parser = JSONParser(text: text, dialect: dialect)
        try parser.skip()
        let value = try parser.value()
        try parser.skip()
        if parser.i < parser.s.count { throw parser.error("Unexpected character") }
        return value
    }

    private func error(_ message: String) -> FormatError {
        var line = 1, column = 1
        for k in 0..<min(i, s.count) {
            if s[k] == "\n" { line += 1; column = 1 } else { column += 1 }
        }
        return .parse("\(message) at line \(line), column \(column)")
    }

    private var lenient: Bool { dialect != .json }

    private mutating func skip() throws {
        while i < s.count {
            let c = s[i]
            if c == " " || c == "\t" || c == "\n" || c == "\r" || (dialect == .json5 && (c == "\u{A0}" || c == "\u{FEFF}")) {
                i += 1
            } else if lenient, c == "/", i + 1 < s.count, s[i + 1] == "/" {
                while i < s.count, s[i] != "\n" { i += 1 }
            } else if lenient, c == "/", i + 1 < s.count, s[i + 1] == "*" {
                i += 2
                while i + 1 < s.count, !(s[i] == "*" && s[i + 1] == "/") { i += 1 }
                if i + 1 >= s.count { throw error("Unterminated comment") }
                i += 2
            } else {
                break
            }
        }
    }

    private mutating func value() throws -> JSONItem {
        guard i < s.count else { throw error("Unexpected end of input") }
        let c = s[i]
        switch c {
        case "{": return try object()
        case "[": return try array()
        case "\"": return .string(try string(quote: "\""))
        case "'" where dialect == .json5: return .string(try string(quote: "'"))
        default: return try literal()
        }
    }

    private mutating func object() throws -> JSONItem {
        i += 1
        var members: [JSONItem.Member] = []
        try skip()
        if i < s.count, s[i] == "}" { i += 1; return .object(members) }
        while true {
            try skip()
            guard i < s.count else { throw error("Unterminated object") }
            let key: String
            if s[i] == "\"" { key = try string(quote: "\"") }
            else if s[i] == "'", dialect == .json5 { key = try string(quote: "'") }
            else if dialect == .json5, let id = identifier() { key = id }
            else { throw error("Expected a string key") }
            try skip()
            guard i < s.count, s[i] == ":" else { throw error("Expected ':'") }
            i += 1
            try skip()
            members.append(.init(key: key, value: try value()))
            try skip()
            guard i < s.count else { throw error("Unterminated object") }
            if s[i] == "," {
                i += 1
                try skip()
                if lenient, i < s.count, s[i] == "}" { i += 1; return .object(members) }
            } else if s[i] == "}" {
                i += 1
                return .object(members)
            } else {
                throw error("Expected ',' or '}'")
            }
        }
    }

    private mutating func array() throws -> JSONItem {
        i += 1
        var items: [JSONItem] = []
        try skip()
        if i < s.count, s[i] == "]" { i += 1; return .array(items) }
        while true {
            try skip()
            items.append(try value())
            try skip()
            guard i < s.count else { throw error("Unterminated array") }
            if s[i] == "," {
                i += 1
                try skip()
                if lenient, i < s.count, s[i] == "]" { i += 1; return .array(items) }
            } else if s[i] == "]" {
                i += 1
                return .array(items)
            } else {
                throw error("Expected ',' or ']'")
            }
        }
    }

    private mutating func identifier() -> String? {
        var out = String.UnicodeScalarView()
        while i < s.count {
            let c = s[i]
            let ok = c == "_" || c == "$" || (c.properties.isAlphabetic) || (!out.isEmpty && c.properties.numericType != nil)
            if !ok { break }
            out.append(c)
            i += 1
        }
        return out.isEmpty ? nil : String(out)
    }

    private mutating func string(quote: Unicode.Scalar) throws -> String {
        i += 1
        var out = String.UnicodeScalarView()
        while i < s.count {
            let c = s[i]
            i += 1
            if c == quote { return String(out) }
            if c == "\\" {
                guard i < s.count else { break }
                let e = s[i]
                i += 1
                switch e {
                case "n": out.append("\n")
                case "t": out.append("\t")
                case "r": out.append("\r")
                case "b": out.append("\u{8}")
                case "f": out.append("\u{C}")
                case "/", "\\", "\"", "'": out.append(e)
                case "u":
                    var code = try hex4()
                    if (0xD800..<0xDC00).contains(code), i + 1 < s.count, s[i] == "\\", s[i + 1] == "u" {
                        let save = i
                        i += 2
                        let low = try hex4()
                        if (0xDC00..<0xE000).contains(low) {
                            code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                        } else {
                            i = save // lone high surrogate; the next escape is read on its own
                        }
                    }
                    out.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                case "\n" where dialect == .json5: break
                default: throw error("Invalid escape")
                }
            } else if c.value < 0x20, dialect == .json {
                throw error("Control character in string")
            } else {
                out.append(c)
            }
        }
        throw error("Unterminated string")
    }

    private mutating func hex4() throws -> UInt32 {
        guard i + 4 <= s.count else { throw error("Invalid \\u escape") }
        var code: UInt32 = 0
        for _ in 0..<4 {
            guard let d = Character(s[i]).hexDigitValue else { throw error("Invalid \\u escape") }
            code = code * 16 + UInt32(d)
            i += 1
        }
        return code
    }

    private mutating func literal() throws -> JSONItem {
        let start = i
        while i < s.count {
            let c = s[i]
            if c == "," || c == "]" || c == "}" || c == " " || c == "\n" || c == "\t" || c == "\r" || c == ":" { break }
            if lenient, c == "/", i + 1 < s.count, s[i + 1] == "/" || s[i + 1] == "*" { break }
            i += 1
        }
        let word = String(String.UnicodeScalarView(s[start..<i]))
        switch word {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "null": return .null
        default: break
        }
        if dialect == .json5 {
            var body = word
            var sign = ""
            if body.hasPrefix("+") { body.removeFirst() } else if body.hasPrefix("-") { sign = "-"; body.removeFirst() }
            if body == "Infinity" || body == "NaN" { return .number(sign + body) }
            if body.lowercased().hasPrefix("0x"), let n = UInt64(body.dropFirst(2), radix: 16) { return .number(sign + String(n)) }
            if body.hasPrefix(".") { body = "0" + body }
            if body.hasSuffix(".") { body += "0" }
            if Double(body) != nil { return .number(sign + body) }
        } else if JSONParser.isStrictNumber(word) {
            return .number(word)
        }
        i = start
        throw error("Unexpected token '\(word)'")
    }

    private static func isStrictNumber(_ w: String) -> Bool {
        let u = Array(w.unicodeScalars)
        var k = 0
        if k < u.count, u[k] == "-" { k += 1 }
        guard k < u.count else { return false }
        if u[k] == "0" { k += 1 }
        else if u[k].properties.numericType != nil, u[k] != "0" {
            while k < u.count, u[k].value >= 48, u[k].value <= 57 { k += 1 }
        } else { return false }
        if k < u.count, u[k] == "." {
            k += 1
            let from = k
            while k < u.count, u[k].value >= 48, u[k].value <= 57 { k += 1 }
            if k == from { return false }
        }
        if k < u.count, u[k] == "e" || u[k] == "E" {
            k += 1
            if k < u.count, u[k] == "+" || u[k] == "-" { k += 1 }
            let from = k
            while k < u.count, u[k].value >= 48, u[k].value <= 57 { k += 1 }
            if k == from { return false }
        }
        return k == u.count
    }
}

/// Serializing, tree conversion and path queries for `JSONItem`.
public enum JSONTools {
    public static func serialize(_ value: JSONItem, pretty: Bool, indent: Int = 2) -> String {
        var out = ""
        write(value, pretty: pretty, indent: indent, level: 0, into: &out)
        return out
    }

    private static func write(_ v: JSONItem, pretty: Bool, indent: Int, level: Int, into out: inout String) {
        let pad = pretty ? "\n" + String(repeating: " ", count: indent * (level + 1)) : ""
        let closePad = pretty ? "\n" + String(repeating: " ", count: indent * level) : ""
        switch v {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n
        case .string(let s): out += quote(s)
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            out += "["
            for (k, item) in items.enumerated() {
                if k > 0 { out += "," }
                out += pad
                write(item, pretty: pretty, indent: indent, level: level + 1, into: &out)
            }
            out += closePad + "]"
        case .object(let members):
            if members.isEmpty { out += "{}"; return }
            out += "{"
            for (k, m) in members.enumerated() {
                if k > 0 { out += "," }
                out += pad + quote(m.key) + (pretty ? ": " : ":")
                write(m.value, pretty: pretty, indent: indent, level: level + 1, into: &out)
            }
            out += closePad + "}"
        }
    }

    public static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }

    /// Reformats JSON text.
    public static func format(_ text: String, dialect: JSONDialect = .json, pretty: Bool, indent: Int = 2) throws -> String {
        serialize(try JSONParser.parse(text, dialect: dialect), pretty: pretty, indent: indent)
    }

    public static func tree(_ v: JSONItem, name: String = "$") -> FormatNode {
        switch v {
        case .null: return FormatNode(name: name, value: "null")
        case .bool(let b): return FormatNode(name: name, value: b ? "true" : "false")
        case .number(let n): return FormatNode(name: name, value: n)
        case .string(let s): return FormatNode(name: name, value: s)
        case .array(let items):
            return FormatNode(name: name, children: items.enumerated().map { tree($1, name: "[\($0)]") })
        case .object(let members):
            return FormatNode(name: name, children: members.map { tree($0.value, name: $0.key) })
        }
    }

    /// Evaluates a simple path: `$.a.b[0]`, `a.b`, `["key"]`, `.*`/`[*]` wildcards. Returns every match.
    public static func query(_ root: JSONItem, path: String) -> [JSONItem] {
        var tokens: [String] = []
        let chars = Array(path)
        var k = 0
        if chars.first == "$" { k = 1 }
        var current = ""
        func flush() { if !current.isEmpty { tokens.append(current); current = "" } }
        while k < chars.count {
            let c = chars[k]
            if c == "." { flush(); k += 1 }
            else if c == "[" {
                flush()
                guard let end = chars[k...].firstIndex(of: "]") else { return [] }
                var inner = String(chars[(k + 1)..<end])
                if inner.count >= 2, let f = inner.first, f == "\"" || f == "'", inner.last == f {
                    inner = String(inner.dropFirst().dropLast())
                    tokens.append("k:" + inner)
                } else {
                    tokens.append(inner == "*" ? "*" : "i:" + inner)
                }
                k = end + 1
            } else { current.append(c); k += 1 }
        }
        flush()
        var matches = [root]
        for token in tokens {
            var next: [JSONItem] = []
            for m in matches {
                switch m {
                case .object(let members):
                    if token == "*" { next += members.map { $0.value } }
                    else {
                        let key = token.hasPrefix("k:") ? String(token.dropFirst(2)) : token
                        next += members.filter { $0.key == key }.map { $0.value }
                    }
                case .array(let items):
                    if token == "*" { next += items }
                    else if token.hasPrefix("i:") || Int(token) != nil,
                            let idx = Int(token.hasPrefix("i:") ? String(token.dropFirst(2)) : token) {
                        let real = idx < 0 ? items.count + idx : idx
                        if items.indices.contains(real) { next.append(items[real]) }
                    }
                default: break
                }
            }
            matches = next
        }
        return matches
    }
}

/// JSON, JSONC and JSON5 files.
public struct JSONFormat: DocumentFormat {
    public enum Kind: Sendable { case json, jsonc, json5 }
    public let kind: Kind
    public init(kind: Kind) { self.kind = kind }

    public var id: String { kind == .json ? "json" : (kind == .jsonc ? "jsonc" : "json5") }
    public var name: String { kind == .json ? "JSON" : (kind == .jsonc ? "JSON with Comments" : "JSON5") }
    public var extensions: [String] { kind == .json ? ["json", "geojson", "webmanifest"] : (kind == .jsonc ? ["jsonc"] : ["json5"]) }
    public var capabilities: FormatCapabilities { [.view, .editText, .export] }
    public var dialect: JSONDialect { kind == .json ? .json : (kind == .jsonc ? .jsonc : .json5) }

    public func sniff(_ data: Data) -> Bool {
        let head = decodeText(data.prefix(64)).trimmingCharacters(in: .whitespacesAndNewlines)
        return kind == .json && (head.hasPrefix("{") || head.hasPrefix("[")) && (try? JSONParser.parse(decodeText(data))) != nil
    }

    public func read(_ data: Data) throws -> FormatDocument {
        .tree(JSONTools.tree(try JSONParser.parse(decodeText(data), dialect: dialect)))
    }

    public func write(_ document: FormatDocument) throws -> Data {
        guard case .text(let text) = document else { throw FormatError.unsupported("writing \(name) from a tree") }
        return Data(try JSONTools.format(text, dialect: dialect, pretty: true).utf8)
    }
}

/// Newline-delimited JSON (one value per line).
public struct NDJSONFormat: DocumentFormat {
    public init() {}
    public var id: String { "ndjson" }
    public var name: String { "NDJSON" }
    public var extensions: [String] { ["ndjson", "jsonl"] }
    public var capabilities: FormatCapabilities { [.view, .editText] }

    /// Parses every non-empty line.
    public static func parseLines(_ text: String) throws -> [JSONItem] {
        var values: [JSONItem] = []
        for (n, line) in splitLines(text).enumerated() where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            do { values.append(try JSONParser.parse(line)) } catch let FormatError.parse(message) {
                throw FormatError.parse("Line \(n + 1): \(message)")
            }
        }
        return values
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let values = try NDJSONFormat.parseLines(decodeText(data))
        return .tree(FormatNode(name: "$", children: values.enumerated().map { JSONTools.tree($1, name: "[\($0)]") }))
    }
}

/// CSL-JSON bibliography (array of items).
public struct CSLJSONFormat: DocumentFormat {
    public init() {}
    public var id: String { "csl-json" }
    public var name: String { "CSL JSON" }
    public var extensions: [String] { ["csl", "csljson"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        guard case .array(let items) = try JSONParser.parse(decodeText(data)) else {
            throw FormatError.parse("CSL JSON must be an array")
        }
        let entries = items.map { item -> BibEntry in
            var fields: [(String, String)] = []
            var kind = "document", key = ""
            if case .object(let members) = item {
                for m in members {
                    switch (m.key, m.value) {
                    case ("type", .string(let t)): kind = t
                    case ("id", .string(let id)): key = id
                    case ("author", .array(let people)):
                        let names = people.compactMap { p -> String? in
                            guard case .object(let o) = p else { return nil }
                            let family = o.first { $0.key == "family" }, given = o.first { $0.key == "given" }
                            let parts = [given?.value, family?.value].compactMap { v -> String? in
                                if case .string(let s)? = v { return s } else { return nil }
                            }
                            return parts.joined(separator: " ")
                        }
                        fields.append(("author", names.joined(separator: " and ")))
                    case (_, .string(let s)): fields.append((m.key, s))
                    case ("issued", .object(let o)):
                        if case .array(let parts)? = o.first(where: { $0.key == "date-parts" })?.value,
                           case .array(let first)? = parts.first, case .number(let y)? = first.first {
                            fields.append(("year", y))
                        }
                    default: break
                    }
                }
            }
            return BibEntry(type: kind, key: key, fields: fields)
        }
        return .tree(BibEntry.tree(entries))
    }
}
