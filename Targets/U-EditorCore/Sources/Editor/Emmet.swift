import Foundation

/// Emmet abbreviations for HTML: Tab after `ul>li.item$*3>a[href=#]{Item $}` expands to the markup. Supports child
/// `>`, sibling `+`, climb-up `^`, groups `( )`, multiplication `*N` with `$` numbering (`$$` pads to two digits),
/// `#id`, `.class`, `[attr=value]`, `{text}` and implicit tags (`.box` is a div, a `li` inside `ul`). The result is a
/// snippet body: empty attribute values and empty elements become fields, so Tab moves through them.
enum Emmet {
    struct Node {
        var name = ""
        var id: String?
        var classes: [String] = []
        var attributes: [(String, String?)] = []
        var text: String?
        var multiplier = 1
        var children: [Node] = []
        /// A `( … )` group: only its children are rendered.
        var isGroup = false
    }

    enum ParseError: Error { case invalid }

    static let knownTags: Set<String> = [
        "a", "abbr", "address", "area", "article", "aside", "audio", "b", "base", "bdi", "bdo", "blockquote", "body",
        "br", "button", "canvas", "caption", "cite", "code", "col", "colgroup", "data", "datalist", "dd", "del",
        "details", "dfn", "dialog", "div", "dl", "dt", "em", "embed", "fieldset", "figcaption", "figure", "footer",
        "form", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hgroup", "hr", "html", "i", "iframe", "img",
        "input", "ins", "kbd", "label", "legend", "li", "link", "main", "map", "mark", "menu", "meta", "meter", "nav",
        "noscript", "object", "ol", "optgroup", "option", "output", "p", "param", "picture", "pre", "progress", "q",
        "rp", "rt", "ruby", "s", "samp", "script", "section", "select", "slot", "small", "source", "span", "strong",
        "style", "sub", "summary", "sup", "svg", "table", "tbody", "td", "template", "textarea", "tfoot", "th",
        "thead", "time", "title", "tr", "track", "u", "ul", "var", "video", "wbr",
    ]
    static let voidTags: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta",
                                        "param", "source", "track", "wbr"]
    static let inlineTags: Set<String> = ["a", "abbr", "b", "bdi", "bdo", "br", "button", "cite", "code", "data",
                                         "dfn", "em", "i", "img", "input", "kbd", "label", "mark", "q", "s", "samp",
                                         "select", "small", "span", "strong", "sub", "sup", "textarea", "time", "u",
                                         "var", "wbr"]
    static let defaultAttributes: [String: [String]] = [
        "a": ["href"], "img": ["src", "alt"], "link": ["rel=stylesheet", "href"], "script": ["src"],
        "form": ["action"], "label": ["for"], "input": ["type=text"], "iframe": ["src"], "source": ["src"],
        "video": ["src"], "audio": ["src"], "area": ["shape", "coords", "href", "alt"], "meta": ["name", "content"],
    ]

    // MARK: Abbreviation at the caret

    /// The abbreviation that ends at `caret` (UTF-16), or nil.
    static func abbreviationRange(in text: String, caret: Int) -> NSRange? {
        let ns = text as NSString
        guard caret > 0, caret <= ns.length else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.#>+*^$@-_:()!")
        var index = caret
        while index > 0 {
            let unit = ns.character(at: index - 1)
            if unit == 125 || unit == 93 { // } ]
                let opener: unichar = unit == 125 ? 123 : 91
                var probe = index - 2
                while probe >= 0, ns.character(at: probe) != opener, ns.character(at: probe) != 10 { probe -= 1 }
                guard probe >= 0, ns.character(at: probe) == opener else { return nil }
                index = probe
                continue
            }
            guard let scalar = UnicodeScalar(unit), allowed.contains(scalar) else { break }
            index -= 1
        }
        // Right after "<tag>" the scan also took the tag's name: start after its ">" (none: typing a tag).
        if index > 0, ns.character(at: index - 1) == 60 {
            let tagEnd = ns.range(of: ">", options: .literal, range: NSRange(location: index, length: caret - index))
            guard tagEnd.location != NSNotFound else { return nil }
            index = NSMaxRange(tagEnd)
        }
        while index < caret, ns.character(at: index) == 62 { index += 1 } // leading ">" of a preceding tag
        guard index < caret else { return nil }
        return NSRange(location: index, length: caret - index)
    }

    /// The snippet body for `abbreviation`, or nil when it isn't one (unknown tag names, syntax errors).
    static func expand(_ abbreviation: String, indent: String = "  ") -> String? {
        var parser = Parser(abbreviation)
        guard !abbreviation.isEmpty, let roots = try? parser.parse(), !roots.isEmpty,
              roots.allSatisfy(isKnown) else { return nil }
        var renderer = Renderer(indent: indent)
        let body = roots.flatMap { renderer.render($0, parent: nil, index: 1) }.joined(separator: "\n")
        return body + "$0"
    }

    private static func isKnown(_ node: Node) -> Bool {
        (node.isGroup || node.name.isEmpty || knownTags.contains(node.name.lowercased()))
            && node.children.allSatisfy(isKnown)
    }

    // MARK: Parser

    private struct Parser {
        let chars: [Character]
        var position = 0

        init(_ text: String) { chars = Array(text) }

        var current: Character? { position < chars.count ? chars[position] : nil }

        mutating func parse() throws -> [Node] {
            let nodes = try parseSequence()
            guard position == chars.count else { throw ParseError.invalid }
            return nodes
        }

        /// Elements joined by > + ^ until the end or a closing parenthesis.
        mutating func parseSequence() throws -> [Node] {
            // A stack of child lists: the last entry is where new elements go.
            var stack: [[Node]] = [[]]
            // For each nested level, the path to the parent element in the level below.
            while current != nil, current != ")" {
                let node = try parseItem()
                stack[stack.count - 1].append(node)
                switch current {
                case ">":
                    position += 1
                    guard current != nil, current != ")" else { throw ParseError.invalid }
                    stack.append([])
                case "+":
                    position += 1
                    guard current != nil, current != ")" else { throw ParseError.invalid }
                case "^":
                    while current == "^" {
                        position += 1
                        if stack.count > 1 { fold(&stack) }
                    }
                default:
                    break
                }
                if current == nil || current == ")" { break }
            }
            while stack.count > 1 { fold(&stack) }
            return stack[0]
        }

        /// Makes the innermost level the children of the last element one level up.
        private func fold(_ stack: inout [[Node]]) {
            let children = stack.removeLast()
            let lastIndex = stack[stack.count - 1].count - 1
            guard lastIndex >= 0 else { return }
            stack[stack.count - 1][lastIndex].children += children
        }

        mutating func parseItem() throws -> Node {
            var node: Node
            if current == "(" {
                position += 1
                node = Node(isGroup: true)
                node.children = try parseSequence()
                guard current == ")" else { throw ParseError.invalid }
                position += 1
            } else {
                node = try parseElement()
            }
            if current == "*" {
                position += 1
                let digits = readWhile { $0.isNumber }
                guard let count = Int(digits), count > 0, count <= 100 else { throw ParseError.invalid }
                node.multiplier = count
            }
            return node
        }

        mutating func parseElement() throws -> Node {
            var node = Node()
            node.name = readWhile { $0.isLetter || $0.isNumber || $0 == "-" || $0 == ":" || $0 == "!" || $0 == "@" }
            var progressed = !node.name.isEmpty
            while let char = current {
                switch char {
                case "#":
                    position += 1
                    node.id = readWhile(isNameCharacter)
                case ".":
                    position += 1
                    let name = readWhile(isNameCharacter)
                    guard !name.isEmpty else { throw ParseError.invalid }
                    node.classes.append(name)
                case "[":
                    position += 1
                    let content = readUntil("]")
                    guard current == "]" else { throw ParseError.invalid }
                    position += 1
                    node.attributes += Self.attributes(content)
                case "{":
                    position += 1
                    let content = readUntil("}")
                    guard current == "}" else { throw ParseError.invalid }
                    position += 1
                    node.text = content
                default:
                    guard progressed else { throw ParseError.invalid }
                    return node
                }
                progressed = true
            }
            guard progressed else { throw ParseError.invalid }
            return node
        }

        private func isNameCharacter(_ char: Character) -> Bool {
            char.isLetter || char.isNumber || char == "-" || char == "_" || char == "$" || char == ":"
        }

        private mutating func readWhile(_ predicate: (Character) -> Bool) -> String {
            var result = ""
            while let char = current, predicate(char) {
                result.append(char)
                position += 1
            }
            return result
        }

        private mutating func readUntil(_ end: Character) -> String {
            var result = ""
            while let char = current, char != end {
                result.append(char)
                position += 1
            }
            return result
        }

        /// `href=# title="a b" disabled` → pairs (value nil: an empty attribute to fill in).
        static func attributes(_ text: String) -> [(String, String?)] {
            var result: [(String, String?)] = []
            var index = text.startIndex
            func skipSpaces() { while index < text.endIndex, text[index] == " " { index = text.index(after: index) } }
            while true {
                skipSpaces()
                guard index < text.endIndex else { break }
                var name = ""
                while index < text.endIndex, text[index] != "=", text[index] != " " {
                    name.append(text[index])
                    index = text.index(after: index)
                }
                var value: String?
                if index < text.endIndex, text[index] == "=" {
                    index = text.index(after: index)
                    if index < text.endIndex, text[index] == "\"" || text[index] == "'" {
                        let quote = text[index]
                        index = text.index(after: index)
                        var quoted = ""
                        while index < text.endIndex, text[index] != quote {
                            quoted.append(text[index])
                            index = text.index(after: index)
                        }
                        if index < text.endIndex { index = text.index(after: index) }
                        value = quoted
                    } else {
                        var plain = ""
                        while index < text.endIndex, text[index] != " " {
                            plain.append(text[index])
                            index = text.index(after: index)
                        }
                        value = plain
                    }
                }
                if !name.isEmpty { result.append((name, value)) }
            }
            return result
        }
    }

    // MARK: Renderer

    private struct Renderer {
        let indent: String
        var fields = 0

        mutating func field() -> String {
            fields += 1
            return "${\(fields)}"
        }

        /// The lines for `node` (repeated `multiplier` times).
        mutating func render(_ node: Node, parent: String?, index: Int) -> [String] {
            var lines: [String] = []
            for number in 1...node.multiplier {
                let current = node.multiplier > 1 ? number : index
                if node.isGroup {
                    for child in node.children { lines += render(child, parent: parent, index: current) }
                } else {
                    lines += renderElement(node, parent: parent, number: current)
                }
            }
            return lines
        }

        private mutating func renderElement(_ node: Node, parent: String?, number: Int) -> [String] {
            let tag = node.name.isEmpty ? implicitTag(parent: parent) : node.name
            var open = "<" + tag
            if let id = node.id { open += " id=\"\(numbered(id, number))\"" }
            if !node.classes.isEmpty {
                open += " class=\"\(node.classes.map { numbered($0, number) }.joined(separator: " "))\""
            }
            var attributes = node.attributes
            let given = Set(attributes.map { $0.0 })
            for spec in Emmet.defaultAttributes[tag] ?? [] {
                let parts = spec.split(separator: "=", maxSplits: 1).map(String.init)
                if !given.contains(parts[0]) { attributes.append((parts[0], parts.count > 1 ? parts[1] : nil)) }
            }
            for (name, value) in attributes {
                if let value, !value.isEmpty {
                    open += " \(name)=\"\(numbered(value, number))\""
                } else {
                    open += " \(name)=\"\(field())\""
                }
            }
            open += ">"
            if Emmet.voidTags.contains(tag) { return [open] }
            let close = "</\(tag)>"
            let text = node.text.map { numbered($0, number) }
            if node.children.isEmpty {
                return [open + (text ?? field()) + close]
            }
            var childLines: [String] = []
            for child in node.children { childLines += render(child, parent: tag, index: number) }
            let allInline = node.children.allSatisfy { child in
                !child.isGroup && Emmet.inlineTags.contains(child.name) && child.children.isEmpty
            }
            if allInline {
                return [open + (text ?? "") + childLines.joined() + close]
            }
            var lines = [open]
            if let text { lines.append(indent + text) }
            lines += childLines.map { indent + $0 }
            lines.append(close)
            return lines
        }

        private func implicitTag(parent: String?) -> String {
            switch parent {
            case "ul", "ol", "menu": return "li"
            case "table", "tbody", "thead", "tfoot": return "tr"
            case "tr": return "td"
            case "select", "optgroup": return "option"
            case "em", "strong", "span", "a", "b", "i", "label", "p", "small", "code": return "span"
            default: return "div"
            }
        }

        /// Replaces `$`, `$$`, … with the number (zero-padded to the run's length).
        private func numbered(_ text: String, _ number: Int) -> String {
            guard text.contains("$") else { return text }
            var result = ""
            var dollars = 0
            func flush() {
                if dollars > 0 {
                    let digits = String(number)
                    result += String(repeating: "0", count: max(0, dollars - digits.count)) + digits
                    dollars = 0
                }
            }
            for char in text {
                if char == "$" { dollars += 1 } else { flush(); result.append(char) }
            }
            flush()
            return result
        }
    }
}
