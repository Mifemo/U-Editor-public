import Foundation

// MARK: - Subtitles

/// One subtitle cue; times in seconds.
public struct SubtitleCue: Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var text: String
    public init(start: Double, end: Double, text: String) {
        self.start = start
        self.end = end
        self.text = text
    }
}

/// SRT and WebVTT parsing, shifting and writing.
public struct SubtitleFormat: DocumentFormat {
    public enum Kind: Sendable { case srt, vtt }
    public let kind: Kind
    public init(kind: Kind) { self.kind = kind }

    public var id: String { kind == .srt ? "srt" : "vtt" }
    public var name: String { kind == .srt ? "SubRip Subtitles" : "WebVTT" }
    public var extensions: [String] { kind == .srt ? ["srt"] : ["vtt"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown, .export] }

    public func sniff(_ data: Data) -> Bool { kind == .vtt && decodeText(data.prefix(10)).hasPrefix("WEBVTT") }

    /// "00:01:02,500", "01:02.500" or "1:02:03.5" to seconds.
    public static func parseTime(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for p in parts {
            guard let v = Double(p) else { return nil }
            total = total * 60 + v
        }
        return total
    }

    public static func formatTime(_ seconds: Double, comma: Bool) -> String {
        let ms = Int((max(0, seconds) * 1000).rounded())
        let h = ms / 3_600_000, m = ms / 60_000 % 60, s = ms / 1000 % 60, f = ms % 1000
        func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
        let frac = f < 10 ? "00\(f)" : (f < 100 ? "0\(f)" : "\(f)")
        return two(h) + ":" + two(m) + ":" + two(s) + (comma ? "," : ".") + frac
    }

    /// Parses SRT or VTT text (the kind is detected from the content).
    public static func parseCues(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var block: [String] = []
        func flush() {
            defer { block = [] }
            guard let timing = block.firstIndex(where: { $0.contains("-->") }) else { return }
            let sides = block[timing].components(separatedBy: "-->")
            guard sides.count == 2, let start = parseTime(sides[0]),
                  let end = parseTime(String(sides[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "")) else { return }
            cues.append(SubtitleCue(start: start, end: end, text: block[(timing + 1)...].joined(separator: "\n")))
        }
        for line in splitLines(text) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flush() } else { block.append(line) }
        }
        flush()
        return cues
    }

    public static func serialize(_ cues: [SubtitleCue], kind: Kind) -> String {
        var out = kind == .vtt ? "WEBVTT\n\n" : ""
        for (n, cue) in cues.enumerated() {
            if kind == .srt { out += "\(n + 1)\n" }
            let comma = kind == .srt
            out += "\(formatTime(cue.start, comma: comma)) --> \(formatTime(cue.end, comma: comma))\n\(cue.text)\n\n"
        }
        return out
    }

    /// Moves every cue by `seconds` (negative = earlier; cues are clamped at 0).
    public static func shift(_ text: String, by seconds: Double, kind: Kind) -> String {
        serialize(parseCues(text).map { SubtitleCue(start: max(0, $0.start + seconds), end: max(0, $0.end + seconds), text: $0.text) }, kind: kind)
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let text = decodeText(data)
        let cues = SubtitleFormat.parseCues(text)
        if cues.isEmpty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.hasPrefix("WEBVTT") == false {
            throw FormatError.parse("No subtitle cues found")
        }
        let lines = cues.map { cue -> String in
            "**\(SubtitleFormat.formatTime(cue.start, comma: false)) → \(SubtitleFormat.formatTime(cue.end, comma: false))**  \n" +
                cue.text.replacingOccurrences(of: "\n", with: "  \n")
        }
        return .markdown(lines.joined(separator: "\n\n") + "\n")
    }

    public func write(_ document: FormatDocument) throws -> Data {
        guard case .text(let text) = document else { throw FormatError.unsupported("writing subtitles from a tree") }
        return Data(SubtitleFormat.serialize(SubtitleFormat.parseCues(text), kind: kind).utf8)
    }
}

// MARK: - iCalendar / vCard

/// ICS and VCF: unfolds lines and groups BEGIN/END blocks.
public struct ICalendarFormat: DocumentFormat {
    public enum Kind: Sendable { case ics, vcf }
    public let kind: Kind
    public init(kind: Kind) { self.kind = kind }

    public var id: String { kind == .ics ? "ics" : "vcf" }
    public var name: String { kind == .ics ? "iCalendar" : "vCard" }
    public var extensions: [String] { kind == .ics ? ["ics", "ical", "ifb"] : ["vcf", "vcard"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func sniff(_ data: Data) -> Bool {
        let head = decodeText(data.prefix(20)).uppercased()
        return kind == .ics ? head.hasPrefix("BEGIN:VCALENDAR") : head.hasPrefix("BEGIN:VCARD")
    }

    /// RFC 5545 line unfolding (a line starting with space or tab continues the previous one).
    public static func unfold(_ text: String) -> [String] {
        var lines: [String] = []
        for line in splitLines(text) {
            if let first = line.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += String(line.dropFirst())
            } else if !line.isEmpty {
                lines.append(line)
            }
        }
        return lines
    }

    static func unescape(_ value: String) -> String {
        var out = ""
        var escaped = false
        for ch in value {
            if escaped {
                out.append(ch == "n" || ch == "N" ? "\n" : ch)
                escaped = false
            } else if ch == "\\" { escaped = true } else { out.append(ch) }
        }
        return out
    }

    public func read(_ data: Data) throws -> FormatDocument {
        var stack = [FormatNode(name: "root")]
        for line in ICalendarFormat.unfold(decodeText(data)) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let head = String(line[..<colon])
            let value = ICalendarFormat.unescape(String(line[line.index(after: colon)...]))
            let name = head.split(separator: ";").first.map(String.init)?.uppercased() ?? head
            if name == "BEGIN" {
                stack.append(FormatNode(name: value))
            } else if name == "END" {
                guard stack.count > 1 else { continue }
                let done = stack.removeLast()
                stack[stack.count - 1].children.append(done)
            } else {
                stack[stack.count - 1].children.append(FormatNode(name: name, value: value))
            }
        }
        while stack.count > 1 {
            let done = stack.removeLast()
            stack[stack.count - 1].children.append(done)
        }
        guard !stack[0].children.isEmpty else { throw FormatError.parse("No \(name) data found") }
        let top = stack[0].children
        if top.count == 1 { return .tree(top[0]) }
        return .tree(FormatNode(name: kind == .ics ? "VCALENDAR" : "VCARDS", children: top))
    }
}

// MARK: - Bibliography

/// A bibliography entry.
public struct BibEntry: Sendable, Equatable {
    public var type: String
    public var key: String
    public var fields: [(String, String)]

    public init(type: String, key: String, fields: [(String, String)]) {
        self.type = type
        self.key = key
        self.fields = fields
    }

    public static func == (a: BibEntry, b: BibEntry) -> Bool {
        a.type == b.type && a.key == b.key && a.fields.map { $0.0 + "=" + $0.1 } == b.fields.map { $0.0 + "=" + $0.1 }
    }

    public func field(_ name: String) -> String? { fields.first { $0.0.lowercased() == name }?.1 }

    public static func tree(_ entries: [BibEntry]) -> FormatNode {
        FormatNode(name: "entries", children: entries.map { entry in
            FormatNode(name: entry.key.isEmpty ? entry.type : "\(entry.key) (\(entry.type))",
                       children: entry.fields.map { FormatNode(name: $0.0, value: $0.1) })
        })
    }
}

/// BibTeX / BibLaTeX.
public struct BibTeXFormat: DocumentFormat {
    public init() {}
    public var id: String { "bibtex" }
    public var name: String { "BibTeX" }
    public var extensions: [String] { ["bib", "bibtex"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public static func parse(_ text: String) -> [BibEntry] {
        let c = Array(text.unicodeScalars)
        var i = 0
        var entries: [BibEntry] = []
        func skipSpace() { while i < c.count, c[i] == " " || c[i] == "\n" || c[i] == "\t" || c[i] == "\r" { i += 1 } }
        func word(until stops: String) -> String {
            var out = String.UnicodeScalarView()
            while i < c.count, !stops.unicodeScalars.contains(c[i]) { out.append(c[i]); i += 1 }
            return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func braced() -> String {
            var depth = 0
            var out = String.UnicodeScalarView()
            while i < c.count {
                let ch = c[i]
                i += 1
                if ch == "{" { depth += 1; if depth == 1 { continue } }
                if ch == "}" { depth -= 1; if depth == 0 { break } }
                out.append(ch)
            }
            return String(out)
        }
        func quoted() -> String {
            i += 1
            var out = String.UnicodeScalarView()
            var depth = 0
            while i < c.count {
                let ch = c[i]
                i += 1
                if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1 }
                if ch == "\"" && depth == 0 { break }
                out.append(ch)
            }
            return String(out)
        }
        while i < c.count {
            guard c[i] == "@" else { i += 1; continue }
            i += 1
            let type = word(until: "{(").lowercased()
            guard i < c.count else { break }
            let lower = type
            if lower == "comment" || lower == "preamble" || lower == "string" {
                if c[i] == "{" { _ = braced() }
                continue
            }
            i += 1
            let key = word(until: ",}")
            var fields: [(String, String)] = []
            while i < c.count, c[i] != "}", c[i] != ")" {
                if c[i] == "," { i += 1 }
                skipSpace()
                if i >= c.count || c[i] == "}" || c[i] == ")" { break }
                let name = word(until: "=,}")
                guard i < c.count, c[i] == "=" else { continue }
                i += 1
                skipSpace()
                var parts: [String] = []
                while i < c.count {
                    skipSpace()
                    if i >= c.count { break }
                    if c[i] == "{" { parts.append(braced()) }
                    else if c[i] == "\"" { parts.append(quoted()) }
                    else { parts.append(word(until: ",}#")) }
                    skipSpace()
                    if i < c.count, c[i] == "#" { i += 1 } else { break }
                }
                fields.append((name.lowercased(), parts.joined()))
            }
            i += 1
            entries.append(BibEntry(type: type, key: key, fields: fields))
        }
        return entries
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let entries = BibTeXFormat.parse(decodeText(data))
        if entries.isEmpty { throw FormatError.parse("No BibTeX entries found") }
        return .tree(BibEntry.tree(entries))
    }
}

/// RIS reference files.
public struct RISFormat: DocumentFormat {
    public init() {}
    public var id: String { "ris" }
    public var name: String { "RIS" }
    public var extensions: [String] { ["ris"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public static func parse(_ text: String) -> [BibEntry] {
        var entries: [BibEntry] = []
        var current: BibEntry?
        for line in splitLines(text) {
            guard line.count >= 6, line.dropFirst(2).hasPrefix("  -") else { continue }
            let tag = String(line.prefix(2))
            let value = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            if tag == "TY" { current = BibEntry(type: value, key: "", fields: []) }
            else if tag == "ER" { if let c = current { entries.append(c) }; current = nil }
            else { current?.fields.append((tag, value)) }
        }
        if let c = current { entries.append(c) }
        return entries
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let entries = RISFormat.parse(decodeText(data))
        if entries.isEmpty { throw FormatError.parse("No RIS records found") }
        return .tree(BibEntry.tree(entries))
    }
}
