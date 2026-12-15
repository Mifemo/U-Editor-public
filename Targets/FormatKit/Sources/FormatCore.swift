import Foundation

/// What a format can do.
public struct FormatCapabilities: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// Can be shown read-only (tree, table or rendered text).
    public static let view = FormatCapabilities(rawValue: 1 << 0)
    /// The file itself is plain text and can be edited as text.
    public static let editText = FormatCapabilities(rawValue: 1 << 1)
    /// Can be edited as rich text.
    public static let richEdit = FormatCapabilities(rawValue: 1 << 2)
    /// Can be converted to Markdown.
    public static let toMarkdown = FormatCapabilities(rawValue: 1 << 3)
    /// Can be created from Markdown.
    public static let fromMarkdown = FormatCapabilities(rawValue: 1 << 4)
    /// Can be written back or exported.
    public static let export = FormatCapabilities(rawValue: 1 << 5)
}

/// A node of a read-only tree view (JSON, XML, plist, calendar entries…).
public struct FormatNode: Sendable, Equatable {
    public var name: String
    /// Scalar value shown next to the name, nil for containers.
    public var value: String?
    public var children: [FormatNode]

    public init(name: String, value: String? = nil, children: [FormatNode] = []) {
        self.name = name
        self.value = value
        self.children = children
    }
}

/// A simple table: optional header row plus rows of cells.
public struct TableModel: Sendable, Equatable {
    public var header: [String]
    public var rows: [[String]]

    public init(header: [String] = [], rows: [[String]] = []) {
        self.header = header
        self.rows = rows
    }
}

/// The result of reading a file.
public enum FormatDocument: Sendable, Equatable {
    case text(String)
    case table(TableModel)
    case markdown(String)
    case tree(FormatNode)
    case binary(Data)
}

/// Errors of the format readers.
public enum FormatError: Error, Equatable, CustomStringConvertible, Sendable {
    case unsupported(String)
    case parse(String)
    case toolMissing(tool: String, hint: String)
    case toolFailed(tool: String, status: Int32)

    public var description: String {
        switch self {
        case .unsupported(let what): return "Not supported: \(what)"
        case .parse(let message): return message
        case .toolMissing(let tool, let hint): return "\(tool) is not installed. \(hint)"
        case .toolFailed(let tool, let status): return "\(tool) failed (exit status \(status))."
        }
    }
}

extension FormatError: LocalizedError {
    public var errorDescription: String? { description }
}

/// A file format that can be read (and maybe written).
public protocol DocumentFormat: Sendable {
    var id: String { get }
    var name: String { get }
    /// Lowercase file extensions without the dot.
    var extensions: [String] { get }
    var capabilities: FormatCapabilities { get }
    /// True when `data` looks like this format (used when the extension is unknown or ambiguous).
    func sniff(_ data: Data) -> Bool
    func read(_ data: Data) throws -> FormatDocument
    /// Serializes `document` back; formats without `.export` throw `FormatError.unsupported`.
    func write(_ document: FormatDocument) throws -> Data
}

public extension DocumentFormat {
    func sniff(_ data: Data) -> Bool { false }
    func write(_ document: FormatDocument) throws -> Data {
        throw FormatError.unsupported("writing \(name)")
    }
}

/// Looks formats up by extension or content.
public struct FormatRegistry: Sendable {
    public let formats: [any DocumentFormat]

    public init(formats: [any DocumentFormat]) {
        self.formats = formats
    }

    /// All built-in text formats.
    public static let standard = FormatRegistry(formats: [
        JSONFormat(kind: .json), JSONFormat(kind: .jsonc), JSONFormat(kind: .json5), NDJSONFormat(),
        PlistFormat(), XMLFormat(), OPMLFormat(),
        SubtitleFormat(kind: .srt), SubtitleFormat(kind: .vtt),
        ICalendarFormat(kind: .ics), ICalendarFormat(kind: .vcf),
        JupyterFormat(), HTMLFormat(), MHTMLFormat(), WebArchiveFormat(),
        BibTeXFormat(), RISFormat(), CSLJSONFormat(),
        EMLFormat(), MBOXFormat(),
        CSVFormat(), FountainFormat(),
    ] as [any DocumentFormat] + OfficeFormats.all)

    /// The format for a file extension (case-insensitive, with or without dot).
    public func format(forExtension ext: String) -> (any DocumentFormat)? {
        let key = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !key.isEmpty else { return nil }
        return formats.first { $0.extensions.contains(key) }
    }

    /// The format for a file name and content: by extension first, then by sniffing.
    public func detect(fileName: String, data: Data) -> (any DocumentFormat)? {
        if let byExtension = format(forExtension: URL(fileURLWithPath: fileName).pathExtension) { return byExtension }
        return formats.first { $0.sniff(data) }
    }

    /// Reads `data`; nil when no format is known.
    public func read(fileName: String, data: Data) throws -> FormatDocument? {
        try detect(fileName: fileName, data: data)?.read(data)
    }

    /// Markdown for `data` when a registered format can convert it, nil otherwise.
    public func markdown(fileName: String, data: Data) throws -> String? {
        guard let format = detect(fileName: fileName, data: data), format.capabilities.contains(.toMarkdown) else {
            return nil
        }
        return FormatMarkdown.render(try format.read(data))
    }

    /// Extensions of all formats that convert to Markdown.
    public var importableExtensions: Set<String> {
        Set(formats.filter { $0.capabilities.contains(.toMarkdown) }.flatMap { $0.extensions })
    }
}

/// Renders documents as Markdown.
public enum FormatMarkdown {
    public static func render(_ document: FormatDocument) -> String {
        switch document {
        case .text(let text), .markdown(let text): return text
        case .table(let table): return renderTable(table)
        case .tree(let node): return renderTree(node)
        case .binary: return ""
        }
    }

    /// Nested bullet list; the root is shown as a heading-less first item.
    public static func renderTree(_ root: FormatNode) -> String {
        var lines: [String] = []
        func walk(_ node: FormatNode, _ depth: Int) {
            let indent = String(repeating: "  ", count: depth)
            if let value = node.value {
                lines.append("\(indent)- \(node.name): \(value.replacingOccurrences(of: "\n", with: " "))")
            } else {
                lines.append("\(indent)- \(node.name)")
            }
            for child in node.children { walk(child, depth + 1) }
        }
        walk(root, 0)
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderTable(_ table: TableModel) -> String {
        let width = max(table.header.count, table.rows.map { $0.count }.max() ?? 0)
        guard width > 0 else { return "" }
        func row(_ cells: [String]) -> String {
            let padded = cells + Array(repeating: "", count: max(0, width - cells.count))
            return "| " + padded.map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
                .joined(separator: " | ") + " |"
        }
        var lines = [row(table.header.isEmpty ? Array(repeating: "", count: width) : table.header)]
        lines.append("|" + Array(repeating: " --- ", count: width).joined(separator: "|") + "|")
        lines.append(contentsOf: table.rows.map(row))
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Decodes bytes as UTF-8 (BOM allowed), falling back to Latin-1.
func decodeText(_ data: Data) -> String {
    var bytes = data
    if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
    return String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .isoLatin1) ?? ""
}

/// Splits into lines on \n, \r\n and \r.
func splitLines(_ text: String) -> [String] {
    text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        .components(separatedBy: "\n")
}
