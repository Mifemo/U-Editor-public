import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// In-memory archive: tests and already unpacked packages.
public struct MemoryZipArchive: ZipArchive {
    private let items: [String: Data]
    private let order: [String]

    public init(entries: [(name: String, data: Data)]) {
        var map: [String: Data] = [:]
        var names: [String] = []
        for entry in entries {
            if map[entry.name] == nil { names.append(entry.name) }
            map[entry.name] = entry.data
        }
        items = map
        order = names
    }

    public func entryNames() throws -> [String] { order }

    public func read(_ entry: String) throws -> Data {
        guard let data = items[entry] else { throw FormatError.parse("Missing entry \(entry)") }
        return data
    }
}

/// Opens zip containers that arrive as `Data` (written to a temporary file for `unzip`).
enum OfficeArchive {
    static func withData<T>(_ data: Data, _ body: (any ZipArchive) throws -> T) throws -> T {
        guard data.count > 4, data[data.startIndex] == 0x50, data[data.startIndex + 1] == 0x4B else {
            throw FormatError.parse("Not a zip-based document.")
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("formatkit-office-\(UUID().uuidString).zip")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try body(ShellZipArchive(url: url))
    }

    static func parseXML(_ archive: any ZipArchive, _ entry: String) -> OXNode? {
        guard let data = try? archive.read(entry) else { return nil }
        return try? OXNode.parse(data)
    }
}

/// Package-relative paths ("../media/a.png" relative to "ppt/slides/slide1.xml").
enum OfficePath {
    static func resolve(_ target: String, relativeTo base: String) -> String {
        let decoded = target.removingPercentEncoding ?? target
        var parts: [String]
        if decoded.hasPrefix("/") {
            parts = []
        } else {
            parts = base.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            if !parts.isEmpty { parts.removeLast() }
        }
        for piece in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            if piece == "." { continue }
            if piece == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(String(piece))
        }
        return parts.joined(separator: "/")
    }

    /// "xl/workbook.xml" → "xl/_rels/workbook.xml.rels".
    static func relsPath(for part: String) -> String {
        let pieces = part.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let last = pieces.last else { return part }
        return (pieces.dropLast() + ["_rels", last + ".rels"]).joined(separator: "/")
    }

    /// Relationship id → (target, type, external) from an OPC `.rels` part.
    static func relationships(_ archive: any ZipArchive, part: String) -> [String: (target: String, type: String, external: Bool)] {
        guard let root = OfficeArchive.parseXML(archive, relsPath(for: part)) else { return [:] }
        var out: [String: (target: String, type: String, external: Bool)] = [:]
        for rel in root.kids("Relationship") {
            guard let id = rel.attrs["Id"], let target = rel.attrs["Target"] else { continue }
            out[id] = (target, rel.attrs["Type"] ?? "", rel.attrs["TargetMode"] == "External")
        }
        return out
    }
}

/// XML node that keeps text and elements in document order (mixed content).
enum OXContent {
    case text(String)
    case element(OXNode)
}

struct OXNode {
    var name: String
    var attrs: [String: String]
    var content: [OXContent]

    /// Name without namespace prefix.
    var local: String {
        if let index = name.lastIndex(of: ":") { return String(name[name.index(after: index)...]) }
        return name
    }

    var elements: [OXNode] {
        content.compactMap { item -> OXNode? in
            if case .element(let node) = item { return node }
            return nil
        }
    }

    /// Attribute by local name ("val" finds "w:val").
    func attr(_ key: String) -> String? {
        if let exact = attrs[key] { return exact }
        let suffix = ":" + key
        return attrs.first { $0.key.hasSuffix(suffix) }?.value
    }

    func child(_ localName: String) -> OXNode? { elements.first { $0.local == localName } }
    func kids(_ localName: String) -> [OXNode] { elements.filter { $0.local == localName } }

    /// All descendants with this local name in document order.
    func descendants(_ localName: String) -> [OXNode] {
        var out: [OXNode] = []
        for element in elements {
            if element.local == localName { out.append(element) }
            out.append(contentsOf: element.descendants(localName))
        }
        return out
    }

    var plainText: String {
        var out = ""
        for item in content {
            switch item {
            case .text(let text): out += text
            case .element(let node): out += node.plainText
            }
        }
        return out
    }

    static func parse(_ data: Data) throws -> OXNode {
        let builder = OXBuilder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        guard parser.parse(), let root = builder.root else {
            let reason = parser.parserError?.localizedDescription ?? "invalid XML"
            throw FormatError.parse("XML error at line \(parser.lineNumber): \(reason)")
        }
        return root
    }
}

private final class OXBuilder: NSObject, XMLParserDelegate {
    var root: OXNode?
    private var stack: [OXNode] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        stack.append(OXNode(name: elementName, attrs: attributeDict, content: []))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { appendText(string) }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        appendText(String(data: CDATABlock, encoding: .utf8) ?? "")
    }

    private func appendText(_ string: String) {
        guard !stack.isEmpty, !string.isEmpty else { return }
        let top = stack.count - 1
        if case .text(let previous)? = stack[top].content.last {
            stack[top].content[stack[top].content.count - 1] = .text(previous + string)
        } else {
            stack[top].content.append(.text(string))
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        guard let node = stack.popLast() else { return }
        if stack.isEmpty { root = node } else { stack[stack.count - 1].content.append(.element(node)) }
    }
}

/// One inline run of Markdown text.
struct MDRun {
    var text: String
    var bold = false
    var italic = false
    var strike = false
}

/// Collects Markdown blocks; consecutive list lines stay together.
struct MDBlocks {
    private var parts: [(text: String, list: Bool)] = []

    init() {}

    var isEmpty: Bool { parts.isEmpty }

    mutating func add(_ text: String, list: Bool = false) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        parts.append((text, list))
    }

    func joined() -> String {
        var out = ""
        for (index, part) in parts.enumerated() {
            if index > 0 { out += (part.list && parts[index - 1].list) ? "\n" : "\n\n" }
            out += part.text
        }
        return out
    }
}

enum OfficeMarkdown {
    /// Escapes characters that would start Markdown emphasis or code.
    static func escape(_ text: String) -> String {
        var out = ""
        for ch in text {
            if ch == "\\" || ch == "*" || ch == "_" || ch == "`" { out.append("\\") }
            out.append(ch)
        }
        return out
    }

    /// Joins runs, merging neighbours with the same formatting. `plain` drops bold/italic (headings, table cells).
    static func render(_ runs: [MDRun], plain: Bool = false) -> String {
        var merged: [MDRun] = []
        for var run in runs where !run.text.isEmpty {
            if plain { run.bold = false; run.italic = false; run.strike = false }
            if var last = merged.last, last.bold == run.bold, last.italic == run.italic, last.strike == run.strike {
                last.text += run.text
                merged[merged.count - 1] = last
            } else {
                merged.append(run)
            }
        }
        var out = ""
        for run in merged {
            guard run.bold || run.italic || run.strike else { out += run.text; continue }
            let chars = Array(run.text)
            var start = 0
            var end = chars.count
            while start < end, chars[start] == " " || chars[start] == "\t" || chars[start] == "\n" { start += 1 }
            while end > start, chars[end - 1] == " " || chars[end - 1] == "\t" || chars[end - 1] == "\n" { end -= 1 }
            let core = String(chars[start..<end])
            if core.isEmpty { out += run.text; continue }
            var mark = ""
            if run.bold && run.italic { mark = "***" } else if run.bold { mark = "**" } else if run.italic { mark = "*" }
            let strike = run.strike ? "~~" : ""
            out += String(chars[0..<start]) + strike + mark + core + mark + strike + String(chars[end...])
        }
        return out
    }

    /// Collapses runs of whitespace (ODF/XHTML semantics).
    static func collapseWhitespace(_ text: String) -> String {
        var out = ""
        var lastSpace = false
        for ch in text {
            if ch == " " || ch == "\n" || ch == "\t" || ch == "\r" {
                if !lastSpace { out.append(" ") }
                lastSpace = true
            } else {
                out.append(ch)
                lastSpace = false
            }
        }
        return out
    }

    /// Slide outline shared by PPTX and ODP.
    static func renderOutline(_ slides: [(title: String, body: MDBlocks, notes: String)]) -> String {
        var blocks = MDBlocks()
        for (index, slide) in slides.enumerated() {
            let title = slide.title.trimmingCharacters(in: .whitespacesAndNewlines)
            blocks.add(title.isEmpty ? "## Slide \(index + 1)" : "## Slide \(index + 1): \(title)")
            blocks.add(slide.body.joined())
            let notes = slide.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !notes.isEmpty {
                let quoted = splitLines(notes).map { "> " + $0 }.joined(separator: "\n")
                blocks.add("> **Notes**\n" + quoted)
            }
        }
        let text = blocks.joined()
        return text.isEmpty ? "" : text + "\n"
    }
}
