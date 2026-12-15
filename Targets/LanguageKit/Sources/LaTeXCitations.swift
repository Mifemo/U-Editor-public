import Foundation

/// BibTeX/BibLaTeX entries, `\label`s and the `\cite{…}` / `\ref{…}` argument at the caret: the built-in
/// completion source for LaTeX (used next to texlab, which wins on duplicates).
public enum LaTeXCitations {
    /// One `.bib` entry.
    public struct Entry: Sendable, Equatable {
        public let key: String
        public let type: String
        public let author: String
        public let title: String
        public let year: String

        public init(key: String, type: String, author: String = "", title: String = "", year: String = "") {
            self.key = key
            self.type = type
            self.author = author
            self.title = title
            self.year = year
        }

        /// One line for a completion list: "Author (Year) Title".
        public var summary: String {
            var parts: [String] = []
            if !author.isEmpty { parts.append(author) }
            if !year.isEmpty { parts.append("(\(year))") }
            if !title.isEmpty { parts.append(title) }
            return parts.joined(separator: " ")
        }
    }

    /// What the caret sits in: a citation key or a label reference.
    public enum Kind: Sendable, Equatable { case cite, ref }

    /// The argument being typed: `prefix` is the part of the current key before the caret.
    public struct Context: Sendable, Equatable {
        public let kind: Kind
        public let prefix: String

        public init(kind: Kind, prefix: String) {
            self.kind = kind
            self.prefix = prefix
        }
    }

    private static let skippedTypes: Set<String> = ["comment", "string", "preamble"]

    /// Entries of a `.bib` file's text (comments, `@string` and `@preamble` are skipped).
    public static func parseBib(_ text: String) -> [Entry] {
        let chars = Array(text)
        var entries: [Entry] = []
        var i = 0
        while i < chars.count {
            guard chars[i] == "@" else { i += 1; continue }
            i += 1
            var type = ""
            while i < chars.count, chars[i].isLetter { type.append(chars[i]); i += 1 }
            while i < chars.count, chars[i].isWhitespace { i += 1 }
            guard !type.isEmpty, i < chars.count, chars[i] == "{" || chars[i] == "(" else { continue }
            let open = chars[i]
            let close: Character = open == "{" ? "}" : ")"
            var depth = 1
            var j = i + 1
            while j < chars.count, depth > 0 {
                if chars[j] == open { depth += 1 } else if chars[j] == close { depth -= 1 }
                j += 1
            }
            let body = Array(chars[(i + 1)..<(depth == 0 ? j - 1 : j)])
            i = j
            if skippedTypes.contains(type.lowercased()) { continue }
            guard let comma = body.firstIndex(of: ",") else { continue }
            let key = String(body[..<comma]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            let fields = parseFields(Array(body[(comma + 1)...]))
            entries.append(Entry(key: key, type: type.lowercased(), author: fields["author"] ?? fields["editor"] ?? "",
                                 title: fields["title"] ?? "", year: fields["year"] ?? String((fields["date"] ?? "").prefix(4))))
        }
        return entries
    }

    /// `name = {value}` / `"value"` / bare value pairs, names lowercased, braces stripped, whitespace folded.
    private static func parseFields(_ body: [Character]) -> [String: String] {
        var result: [String: String] = [:]
        var i = 0
        while i < body.count {
            while i < body.count, body[i].isWhitespace || body[i] == "," { i += 1 }
            var name = ""
            while i < body.count, body[i] != "=", body[i] != "," { name.append(body[i]); i += 1 }
            guard i < body.count, body[i] == "=" else { break }
            i += 1
            while i < body.count, body[i].isWhitespace { i += 1 }
            var value = ""
            if i < body.count, body[i] == "{" {
                var depth = 0
                while i < body.count {
                    let c = body[i]
                    if c == "{" { depth += 1; if depth == 1 { i += 1; continue } }
                    if c == "}" { depth -= 1; if depth == 0 { i += 1; break } }
                    value.append(c)
                    i += 1
                }
            } else if i < body.count, body[i] == "\"" {
                i += 1
                while i < body.count, body[i] != "\"" || body[i - 1] == "\\" { value.append(body[i]); i += 1 }
                i += 1
            } else {
                while i < body.count, body[i] != "," { value.append(body[i]); i += 1 }
            }
            let cleaned = value.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
                .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            result[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = cleaned
        }
        return result
    }

    /// Names in `\label{…}` (uncommented lines only), in order, without duplicates.
    public static func labels(in text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for argument in commandArguments(named: "label", in: text) where seen.insert(argument).inserted {
            result.append(argument)
        }
        return result
    }

    /// Bibliography files named by `\bibliography{a,b}` and `\addbibresource{x.bib}` (`.bib` added when missing).
    public static func bibResources(in text: String) -> [String] {
        var result: [String] = []
        for argument in commandArguments(named: "bibliography", in: text) + commandArguments(named: "addbibresource", in: text) {
            for part in argument.split(separator: ",") {
                let name = part.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { continue }
                let file = name.lowercased().hasSuffix(".bib") ? name : name + ".bib"
                if !result.contains(file) { result.append(file) }
            }
        }
        return result
    }

    /// Brace arguments of `\name{…}` / `\name[…]{…}` on lines that are not commented out.
    private static func commandArguments(named name: String, in text: String) -> [String] {
        var result: [String] = []
        let marker = "\\" + name
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) where line.contains(marker) {
            let code = uncommented(String(line))
            var searchStart = code.startIndex
            while let found = code.range(of: marker, range: searchStart..<code.endIndex) {
                searchStart = found.upperBound
                var rest = code[found.upperBound...]
                if let next = rest.first, next.isLetter { continue }
                if rest.first == "[", let end = rest.firstIndex(of: "]") { rest = rest[rest.index(after: end)...] }
                guard rest.first == "{", let end = rest.firstIndex(of: "}") else { continue }
                let argument = rest[rest.index(after: rest.startIndex)..<end].trimmingCharacters(in: .whitespaces)
                if !argument.isEmpty { result.append(argument) }
            }
        }
        return result
    }

    /// `line` up to the first unescaped `%`.
    private static func uncommented(_ line: String) -> String {
        var previous: Character = " "
        var out = ""
        for c in line {
            if c == "%", previous != "\\" { break }
            out.append(c)
            previous = c
        }
        return out
    }

    private static let refCommands: Set<String> = ["ref", "eqref", "autoref", "cref", "vref", "pageref", "nameref", "labelcref", "subref"]

    /// The `\cite…{a,b|` or `\ref{|` argument at UTF-16 offset `caret`, or nil outside one.
    public static func context(in text: String, caret: Int) -> Context? {
        let ns = text as NSString
        guard caret >= 0, caret <= ns.length else { return nil }
        let lineStart = ns.lineRange(for: NSRange(location: caret, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: caret - lineStart))
        guard let open = before.lastIndex(of: "{") else { return nil }
        let typed = before[before.index(after: open)...]
        guard !typed.contains("}") else { return nil }
        var head = before[..<open]
        // Skip optional [arguments] between the command and its brace (\\cite[p.~3]{…}).
        while head.last == "]", let start = head.lastIndex(of: "[") { head = head[..<start] }
        var name = ""
        var rest = head
        if rest.last == "*" { rest = rest.dropLast() }
        while let last = rest.last, last.isLetter { name.insert(last, at: name.startIndex); rest = rest.dropLast() }
        guard rest.last == "\\", !name.isEmpty else { return nil }
        let prefix = typed.split(separator: ",", omittingEmptySubsequences: false).last
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if name.lowercased().contains("cite") { return Context(kind: .cite, prefix: prefix) }
        if refCommands.contains(name) { return Context(kind: .ref, prefix: prefix) }
        return nil
    }

    /// `latexmk` arguments: it reruns the engine and runs biber/bibtex until references settle.
    public static func latexmkArguments(program: String?, outputDirectory: String, jobName: String, source: String) -> [String] {
        let engine: String
        switch program {
        case "lualatex": engine = "-lualatex"
        case "xelatex": engine = "-xelatex"
        case "latex": engine = "-dvi"
        default: engine = "-pdf"
        }
        return [engine, "-interaction=nonstopmode", "-halt-on-error", "-file-line-error", "-synctex=1",
                "-outdir=\(outputDirectory)", "-jobname=\(jobName)", source]
    }
}
