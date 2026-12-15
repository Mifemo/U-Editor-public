import Foundation

/// A LaTeX command shown in the symbol palette.
public struct LaTeXSymbol: Sendable, Equatable, Identifiable {
    /// What is inserted, e.g. `\alpha`.
    public var command: String
    /// How it looks, e.g. `α`.
    public var glyph: String
    /// Spoken name, e.g. `alpha`.
    public var name: String
    public var id: String { command }

    public init(command: String, glyph: String, name: String) {
        self.command = command
        self.glyph = glyph
        self.name = name
    }
}

/// One group of the symbol palette.
public struct LaTeXSymbolGroup: Sendable, Equatable, Identifiable {
    public var title: String
    public var symbols: [LaTeXSymbol]
    public var id: String { title }

    public init(title: String, symbols: [LaTeXSymbol]) {
        self.title = title
        self.symbols = symbols
    }
}

/// Symbol palette contents, and the helpers behind word count and comment markup.
public enum LaTeXTools {
    private static func make(_ items: [(String, String)]) -> [LaTeXSymbol] {
        items.map { LaTeXSymbol(command: "\\" + $0.0, glyph: $0.1, name: $0.0) }
    }

    /// Greek letters, operators, relations and arrows.
    public static let symbolGroups: [LaTeXSymbolGroup] = [
        LaTeXSymbolGroup(title: "Greek", symbols: make([
            ("alpha", "α"), ("beta", "β"), ("gamma", "γ"), ("delta", "δ"), ("epsilon", "ε"), ("theta", "θ"),
            ("lambda", "λ"), ("mu", "μ"), ("pi", "π"), ("rho", "ρ"), ("sigma", "σ"), ("phi", "φ"), ("omega", "ω"),
            ("Gamma", "Γ"), ("Delta", "Δ"), ("Theta", "Θ"), ("Lambda", "Λ"), ("Sigma", "Σ"), ("Phi", "Φ"), ("Omega", "Ω")
        ])),
        LaTeXSymbolGroup(title: "Operators", symbols: make([
            ("times", "×"), ("div", "÷"), ("pm", "±"), ("cdot", "·"), ("sum", "∑"), ("prod", "∏"), ("int", "∫"),
            ("partial", "∂"), ("nabla", "∇"), ("infty", "∞"), ("sqrt{}", "√"), ("cup", "∪"), ("cap", "∩"), ("in", "∈")
        ])),
        LaTeXSymbolGroup(title: "Relations", symbols: make([
            ("leq", "≤"), ("geq", "≥"), ("neq", "≠"), ("approx", "≈"), ("equiv", "≡"), ("sim", "∼"),
            ("subset", "⊂"), ("subseteq", "⊆"), ("forall", "∀"), ("exists", "∃")
        ])),
        LaTeXSymbolGroup(title: "Arrows", symbols: make([
            ("to", "→"), ("leftarrow", "←"), ("leftrightarrow", "↔"), ("Rightarrow", "⇒"), ("Leftarrow", "⇐"),
            ("Leftrightarrow", "⇔"), ("mapsto", "↦"), ("uparrow", "↑"), ("downarrow", "↓")
        ]))
    ]

    // MARK: Word count

    /// Words of the running text: no comments, preamble, commands, math or environment names.
    public static func wordCount(_ source: String) -> Int {
        var text = source
        if let begin = text.range(of: "\\begin{document}") { text = String(text[begin.upperBound...]) }
        if let end = text.range(of: "\\end{document}") { text = String(text[..<end.lowerBound]) }
        // Comments (an escaped \% stays).
        text = text.components(separatedBy: "\n").map { line -> String in
            var previous: Character = " "
            for index in line.indices {
                if line[index] == "%" && previous != "\\" { return String(line[..<index]) }
                previous = line[index]
            }
            return line
        }.joined(separator: "\n")
        for name in ["equation", "align", "eqnarray", "verbatim", "lstlisting", "tikzpicture", "math", "displaymath"] {
            for star in ["", "*"] { text = removeBlocks(text, open: "\\begin{\(name)\(star)}", close: "\\end{\(name)\(star)}") }
        }
        text = removeBlocks(text, open: "$$", close: "$$")
        text = removeBlocks(text, open: "$", close: "$")
        text = removeBlocks(text, open: "\\[", close: "\\]")
        text = removeBlocks(text, open: "\\(", close: "\\)")
        // Commands whose braces are not text.
        for command in ["\\begin", "\\end", "\\ref", "\\eqref", "\\label", "\\cite", "\\usepackage", "\\input", "\\include", "\\includegraphics"] {
            text = removeArguments(text, command: command)
        }
        var count = 0
        var inWord = false
        var skipping = false
        for ch in text {
            if skipping {
                if !ch.isLetter { skipping = false }
                continue
            }
            if ch == "\\" { skipping = true; inWord = false; continue }
            if ch.isLetter || ch.isNumber || (inWord && (ch == "'" || ch == "-")) {
                if !inWord { count += 1 }
                inWord = true
            } else {
                inWord = false
            }
        }
        return count
    }

    /// Words from `texcount -brief -sum` output (`12+3+0 (1/0/0/0) File: x.tex`); nil if unreadable.
    public static func parseTexcount(_ output: String) -> Int? {
        for line in output.components(separatedBy: "\n") {
            let head = line.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
            let parts = head.split(separator: "+").map { Int($0) }
            if !parts.isEmpty, !parts.contains(where: { $0 == nil }) { return parts.compactMap { $0 }.reduce(0, +) }
        }
        return nil
    }

    private static func removeBlocks(_ text: String, open: String, close: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let start = rest.range(of: open) {
            result += rest[..<start.lowerBound]
            let after = rest[start.upperBound...]
            if let end = after.range(of: close) {
                rest = after[end.upperBound...]
            } else {
                rest = ""
            }
        }
        return result + rest
    }

    private static func removeArguments(_ text: String, command: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let start = rest.range(of: command) {
            result += rest[..<start.lowerBound]
            var after = rest[start.upperBound...]
            if after.first == "[", let close = after.firstIndex(of: "]") { after = after[after.index(after: close)...] }
            if after.first == "{", let close = after.firstIndex(of: "}") { after = after[after.index(after: close)...] }
            rest = after
        }
        return result + rest
    }

    // MARK: Comment and change markup

    /// Kinds of markup the editor inserts around a selection.
    public enum Markup: String, Sendable, CaseIterable {
        case todo, comment, added, deleted, highlight
        /// Menu title (Title Case).
        public var title: String {
            switch self {
            case .todo: return "To Do Note"
            case .comment: return "Comment"
            case .added: return "Mark as Added"
            case .deleted: return "Mark as Deleted"
            case .highlight: return "Highlight"
            }
        }
        /// The LaTeX command (todonotes, changes, soul).
        public var command: String {
            switch self {
            case .todo: return "todo"
            case .comment: return "comment"
            case .added: return "added"
            case .deleted: return "deleted"
            case .highlight: return "hl"
            }
        }
        /// The package the command needs.
        public var package: String {
            switch self {
            case .todo: return "todonotes"
            case .comment, .added, .deleted: return "changes"
            case .highlight: return "soul"
            }
        }
    }

    /// `selection` wrapped for `markup`, e.g. `\added{text}`. An empty selection leaves empty braces.
    public static func wrap(_ selection: String, as markup: Markup) -> String {
        "\\\(markup.command){\(selection)}"
    }

    /// True when the preamble of `source` already loads `\usepackage{…package…}`.
    public static func loadsPackage(_ package: String, in source: String) -> Bool {
        for line in source.components(separatedBy: "\n") where line.contains("\\usepackage") {
            guard let open = line.firstIndex(of: "{"), let close = line.lastIndex(of: "}"), open < close else { continue }
            let names = line[line.index(after: open)..<close].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if names.contains(package) { return true }
        }
        return false
    }
}
