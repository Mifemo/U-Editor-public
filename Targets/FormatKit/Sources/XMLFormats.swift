import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A parsed XML element (named to avoid a clash with Foundation's XMLElement).
public struct XMLNodeLite: Sendable, Equatable {
    public var name: String
    public var attributes: [(key: String, value: String)]
    public var text: String
    public var children: [XMLNodeLite]

    public init(name: String, attributes: [(key: String, value: String)] = [], text: String = "", children: [XMLNodeLite] = []) {
        self.name = name
        self.attributes = attributes
        self.text = text
        self.children = children
    }

    public static func == (a: XMLNodeLite, b: XMLNodeLite) -> Bool {
        let attrsA = a.attributes.map { $0.key + "=" + $0.value }
        let attrsB = b.attributes.map { $0.key + "=" + $0.value }
        return a.name == b.name && a.text == b.text && attrsA == attrsB && a.children == b.children
    }

    public func attribute(_ key: String) -> String? { attributes.first { $0.key == key }?.value }

    /// Parses XML with the SAX parser.
    public static func parse(_ data: Data) throws -> XMLNodeLite {
        let builder = XMLTreeBuilder()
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

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    var root: XMLNodeLite?
    private var stack: [XMLNodeLite] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        let attrs = attributeDict.keys.sorted().map { (key: $0, value: attributeDict[$0] ?? "") }
        stack.append(XMLNodeLite(name: elementName, attributes: attrs))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += String(data: CDATABlock, encoding: .utf8) ?? ""
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard var node = stack.popLast() else { return }
        if !node.children.isEmpty { node.text = node.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        if stack.isEmpty { root = node } else { stack[stack.count - 1].children.append(node) }
    }
}

/// Generic XML as a tree: attributes as `@name` leaves, text as the node value.
public struct XMLFormat: DocumentFormat {
    public init() {}
    public var id: String { "xml" }
    public var name: String { "XML" }
    public var extensions: [String] { ["xml", "xsd", "xsl", "xslt", "svg", "rss", "atom", "gpx", "kml", "xliff", "csproj"] }
    public var capabilities: FormatCapabilities { [.view, .editText] }

    public func sniff(_ data: Data) -> Bool {
        decodeText(data.prefix(64)).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<?xml")
    }

    public func read(_ data: Data) throws -> FormatDocument {
        .tree(XMLFormat.tree(try XMLNodeLite.parse(data)))
    }

    public static func tree(_ n: XMLNodeLite) -> FormatNode {
        var children = n.attributes.map { FormatNode(name: "@" + $0.key, value: $0.value) }
        children += n.children.map { tree($0) }
        let text = n.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.children.isEmpty {
            let leaf: String? = text.isEmpty ? (children.isEmpty ? "" : nil) : text
            return FormatNode(name: n.name, value: leaf, children: children)
        }
        if !text.isEmpty { children.insert(FormatNode(name: "#text", value: text), at: 0) }
        return FormatNode(name: n.name, children: children)
    }
}

/// OPML outlines as a nested Markdown list.
public struct OPMLFormat: DocumentFormat {
    public init() {}
    public var id: String { "opml" }
    public var name: String { "OPML" }
    public var extensions: [String] { ["opml"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        let root = try XMLNodeLite.parse(data)
        guard root.name == "opml" else { throw FormatError.parse("Not an OPML file") }
        var lines: [String] = []
        if let title = root.children.first(where: { $0.name == "head" })?.children.first(where: { $0.name == "title" })?.text,
           !title.isEmpty {
            lines.append("# " + title.trimmingCharacters(in: .whitespacesAndNewlines))
            lines.append("")
        }
        func walk(_ n: XMLNodeLite, _ depth: Int) {
            for o in n.children where o.name == "outline" {
                let title = o.attribute("text") ?? o.attribute("title") ?? ""
                let url = o.attribute("xmlUrl") ?? o.attribute("htmlUrl") ?? o.attribute("url")
                let label = url.map { "[\(title)](\($0))" } ?? title
                lines.append(String(repeating: "  ", count: depth) + "- " + label)
                walk(o, depth + 1)
            }
        }
        if let body = root.children.first(where: { $0.name == "body" }) { walk(body, 0) }
        return .markdown(lines.joined(separator: "\n") + "\n")
    }
}

/// Property lists (XML and binary).
public struct PlistFormat: DocumentFormat {
    public init() {}
    public var id: String { "plist" }
    public var name: String { "Property List" }
    public var extensions: [String] { ["plist", "entitlements", "mobileconfig", "strings"] }
    public var capabilities: FormatCapabilities { [.view, .export] }

    public func sniff(_ data: Data) -> Bool {
        data.starts(with: Array("bplist00".utf8)) || decodeText(data.prefix(300)).contains("<!DOCTYPE plist")
    }

    public func read(_ data: Data) throws -> FormatDocument {
        .tree(PlistFormat.tree(try PlistFormat.object(from: data), name: "plist"))
    }

    public static func object(from data: Data) throws -> Any {
        do {
            return try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw FormatError.parse("Invalid property list: \(error.localizedDescription)")
        }
    }

    /// Converts binary or XML plist data to XML text.
    public static func xmlText(from data: Data) throws -> String {
        let object = try PlistFormat.object(from: data)
        let xml = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
        return decodeText(xml)
    }

    public func write(_ document: FormatDocument) throws -> Data {
        guard case .text(let text) = document else { throw FormatError.unsupported("writing a property list from a tree") }
        let object = try PlistFormat.object(from: Data(text.utf8))
        return try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
    }

    static func tree(_ value: Any, name: String) -> FormatNode {
        if let dict = value as? [String: Any] {
            return FormatNode(name: name, children: dict.keys.sorted().map { tree(dict[$0] as Any, name: $0) })
        }
        if let array = value as? [Any] {
            return FormatNode(name: name, children: array.enumerated().map { tree($1, name: "[\($0)]") })
        }
        if let date = value as? Date {
            return FormatNode(name: name, value: ISO8601DateFormatter().string(from: date))
        }
        if let data = value as? Data {
            return FormatNode(name: name, value: "<\(data.count) bytes>")
        }
        if let number = value as? NSNumber {
            let isBool = String(cString: number.objCType) == "c"
            return FormatNode(name: name, value: isBool ? (number.boolValue ? "true" : "false") : number.stringValue)
        }
        return FormatNode(name: name, value: "\(value)")
    }
}
