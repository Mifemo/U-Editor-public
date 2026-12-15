import Foundation

/// One element of a Fountain screenplay.
public struct FountainElement: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case sceneHeading, action, character, dialogue, parenthetical, transition, centered
        case section, synopsis, pageBreak
    }

    public var kind: Kind
    public var text: String
    /// Section depth (1...6) for `.section`, 0 otherwise.
    public var level: Int

    public init(kind: Kind, text: String, level: Int = 0) {
        self.kind = kind
        self.text = text
        self.level = level
    }
}

/// A parsed screenplay: title-page key/values plus the body elements.
public struct FountainScript: Sendable, Equatable {
    public var titlePage: [(key: String, value: String)]
    public var elements: [FountainElement]

    public init(titlePage: [(key: String, value: String)] = [], elements: [FountainElement] = []) {
        self.titlePage = titlePage
        self.elements = elements
    }

    public static func == (lhs: FountainScript, rhs: FountainScript) -> Bool {
        lhs.elements == rhs.elements && lhs.titlePage.count == rhs.titlePage.count
            && zip(lhs.titlePage, rhs.titlePage).allSatisfy { $0.key == $1.key && $0.value == $1.value }
    }

    /// Scene headings in order (for an outline).
    public var scenes: [String] { elements.filter { $0.kind == .sceneHeading }.map { $0.text } }
}

/// Built-in Fountain parser (https://fountain.io): title page, scene headings, action, dialogue blocks,
/// transitions, centered text, sections, synopses, page breaks. Notes and boneyard are dropped.
public enum Fountain {
    static let sceneStarts = ["INT.", "EXT.", "EST.", "INT ", "EXT ", "EST ", "INT/EXT", "I/E.", "I/E ", "INT./EXT"]

    public static func parse(_ source: String) -> FountainScript {
        let cleaned = stripNotes(source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var lines = cleaned.components(separatedBy: "\n")
        var script = FountainScript()

        // Title page: "Key: value" lines (with indented continuations) at the very top, ended by a blank line.
        if let first = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           isTitleKey(first) {
            var consumed = 0
            var pairs: [(key: String, value: String)] = []
            while consumed < lines.count {
                let line = lines[consumed]
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    if pairs.isEmpty { consumed += 1; continue }
                    break
                }
                if isTitleKey(line), let colon = line.firstIndex(of: ":") {
                    pairs.append((String(line[..<colon]).trimmingCharacters(in: .whitespaces),
                                  String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)))
                } else if !pairs.isEmpty, line.hasPrefix(" ") || line.hasPrefix("\t") {
                    let extra = line.trimmingCharacters(in: .whitespaces)
                    pairs[pairs.count - 1].value += pairs[pairs.count - 1].value.isEmpty ? extra : "\n" + extra
                } else {
                    break
                }
                consumed += 1
            }
            script.titlePage = pairs
            lines = Array(lines.dropFirst(consumed))
        }

        var index = 0
        func blank(_ i: Int) -> Bool { i < 0 || i >= lines.count || lines[i].trimmingCharacters(in: .whitespaces).isEmpty }
        var elements: [FountainElement] = []
        var inDialogue = false

        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)
            defer { index += 1 }
            if line.isEmpty { inDialogue = false; continue }

            if inDialogue {
                if line.hasPrefix("(") && line.hasSuffix(")") {
                    elements.append(FountainElement(kind: .parenthetical, text: line))
                } else {
                    elements.append(FountainElement(kind: .dialogue, text: line))
                }
                continue
            }
            if line == "===" || (line.hasPrefix("===") && line.allSatisfy { $0 == "=" }) {
                elements.append(FountainElement(kind: .pageBreak, text: "")); continue
            }
            if line.hasPrefix("#") {
                let level = line.prefix { $0 == "#" }.count
                elements.append(FountainElement(kind: .section, text: String(line.dropFirst(level)).trimmingCharacters(in: .whitespaces),
                                                level: min(level, 6)))
                continue
            }
            if line.hasPrefix("="), !line.hasPrefix("==") {
                elements.append(FountainElement(kind: .synopsis, text: String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if line.hasPrefix("!") {
                elements.append(FountainElement(kind: .action, text: String(line.dropFirst()))); continue
            }
            if line.hasPrefix("."), !line.hasPrefix("..") {
                elements.append(FountainElement(kind: .sceneHeading, text: String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if blank(index - 1), isSceneHeading(line), blank(index + 1) {
                elements.append(FountainElement(kind: .sceneHeading, text: line)); continue
            }
            if line.hasPrefix(">") && line.hasSuffix("<") && line.count >= 2 {
                let inner = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
                elements.append(FountainElement(kind: .centered, text: inner)); continue
            }
            if line.hasPrefix(">") {
                elements.append(FountainElement(kind: .transition, text: String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if blank(index - 1), blank(index + 1), isUpper(line), line.hasSuffix("TO:") {
                elements.append(FountainElement(kind: .transition, text: line)); continue
            }
            if blank(index - 1), !blank(index + 1) {
                if line.hasPrefix("@") {
                    elements.append(FountainElement(kind: .character, text: String(line.dropFirst()).trimmingCharacters(in: .whitespaces)))
                    inDialogue = true; continue
                }
                if isCharacterCue(line) {
                    elements.append(FountainElement(kind: .character, text: line))
                    inDialogue = true; continue
                }
            }
            elements.append(FountainElement(kind: .action, text: raw.trimmingCharacters(in: CharacterSet(charactersIn: "\n"))))
        }
        script.elements = elements
        return script
    }

    /// Markdown rendering of a script (title block, headings, bold cues, italic parentheticals).
    public static func markdown(_ script: FountainScript) -> String {
        var out: [String] = []
        if !script.titlePage.isEmpty {
            let title = script.titlePage.first { $0.key.lowercased() == "title" }?.value
            if let title { out.append("# " + title.replacingOccurrences(of: "\n", with: " ")) }
            let rest = script.titlePage.filter { $0.key.lowercased() != "title" }
            if !rest.isEmpty {
                out.append(rest.map { "**\($0.key):** " + $0.value.replacingOccurrences(of: "\n", with: "  \n") }.joined(separator: "  \n"))
            }
        }
        var dialogue: [String] = []
        func flushDialogue() {
            if !dialogue.isEmpty { out.append(dialogue.joined(separator: "  \n")); dialogue = [] }
        }
        for element in script.elements {
            if element.kind != .dialogue, element.kind != .parenthetical { flushDialogue() }
            switch element.kind {
            case .sceneHeading: out.append("## " + element.text)
            case .section: out.append(String(repeating: "#", count: min(element.level + 1, 6)) + " " + element.text)
            case .synopsis: out.append("> " + element.text)
            case .action: out.append(element.text)
            case .character: dialogue = ["**" + element.text + "**"]
            case .dialogue: dialogue.append(element.text)
            case .parenthetical: dialogue.append("*" + element.text + "*")
            case .transition: out.append("**" + element.text + "**")
            case .centered: out.append("<center>" + element.text + "</center>")
            case .pageBreak: out.append("---")
            }
        }
        flushDialogue()
        return out.joined(separator: "\n\n") + (out.isEmpty ? "" : "\n")
    }

    // MARK: Helpers

    static func isTitleKey(_ line: String) -> Bool {
        guard let colon = line.firstIndex(of: ":"), colon != line.startIndex, !line.hasPrefix(" ") else { return false }
        let key = line[..<colon]
        guard key.count <= 20, key.allSatisfy({ $0.isLetter || $0 == " " }) else { return false }
        let known = ["title", "credit", "author", "authors", "source", "draft date", "date", "contact", "copyright",
                     "notes", "revision", "tl", "tc", "tr", "bl", "br", "font", "format"]
        return known.contains(key.lowercased())
    }

    static func isSceneHeading(_ line: String) -> Bool {
        let upper = line.uppercased()
        return sceneStarts.contains { upper.hasPrefix($0) }
    }

    static func isUpper(_ line: String) -> Bool {
        line.contains { $0.isLetter } && line == line.uppercased()
    }

    /// An all-caps name, optionally followed by an extension like "(V.O.)" or "^" for dual dialogue.
    static func isCharacterCue(_ line: String) -> Bool {
        var name = line
        if name.hasSuffix("^") { name.removeLast(); name = name.trimmingCharacters(in: .whitespaces) }
        if let paren = name.firstIndex(of: "(") { name = String(name[..<paren]).trimmingCharacters(in: .whitespaces) }
        return !name.isEmpty && isUpper(name) && !isSceneHeading(name)
    }

    /// Removes `[[notes]]` and `/* boneyard */`.
    static func stripNotes(_ text: String) -> String {
        var result = text
        for (open, close) in [("/*", "*/"), ("[[", "]]")] {
            while let start = result.range(of: open), let end = result.range(of: close, range: start.upperBound..<result.endIndex) {
                result.removeSubrange(start.lowerBound..<end.upperBound)
            }
        }
        return result
    }
}

/// Fountain screenplays (.fountain, .spmd), shown as Markdown.
public struct FountainFormat: DocumentFormat {
    public init() {}
    public var id: String { "fountain" }
    public var name: String { "Fountain Screenplay" }
    public var extensions: [String] { ["fountain", "spmd"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        .markdown(Fountain.markdown(Fountain.parse(decodeText(data))))
    }
}
