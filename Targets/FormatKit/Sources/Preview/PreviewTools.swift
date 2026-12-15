import Foundation

public extension ExternalTool {
    /// Like `run`, but feeds `input` to the tool's standard input.
    static func run(_ name: String, arguments: [String], input: Data) throws -> Data {
        guard let path = find(name) else {
            throw FormatError.toolMissing(tool: name, hint: installHint(name))
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            throw FormatError.toolFailed(tool: name, status: -1)
        }
        let writer = stdin.fileHandleForWriting
        DispatchQueue.global().async {
            try? writer.write(contentsOf: input)
            try? writer.close()
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw FormatError.toolFailed(tool: name, status: process.terminationStatus)
        }
        return output
    }
}

/// What a previewer produced.
public enum PreviewOutput: Sendable, Equatable {
    case html(String)
    case svg(String)
    case pdf(Data)
}

/// A diagram or markup language previewed by an external converter (or built in).
public struct PreviewTool: Sendable, Equatable {
    public enum Output: String, Sendable { case html, svg, pdf }

    public var id: String
    public var name: String
    public var extensions: [String]
    /// Executable name; empty for built-in renderers.
    public var tool: String
    /// Arguments for a run that reads the source from stdin and writes the result to stdout.
    public var arguments: [String]
    public var output: Output

    public init(id: String, name: String, extensions: [String], tool: String, arguments: [String], output: Output) {
        self.id = id
        self.name = name
        self.extensions = extensions
        self.tool = tool
        self.arguments = arguments
        self.output = output
    }

    public var isBuiltIn: Bool { tool.isEmpty }

    public static let all: [PreviewTool] = [
        PreviewTool(id: "plantuml", name: "PlantUML", extensions: ["puml", "plantuml", "pu", "wsd", "iuml"],
                    tool: "plantuml", arguments: ["-tsvg", "-pipe"], output: .svg),
        PreviewTool(id: "graphviz", name: "Graphviz", extensions: ["dot", "gv"],
                    tool: "dot", arguments: ["-Tsvg"], output: .svg),
        PreviewTool(id: "drawio", name: "draw.io", extensions: ["drawio", "dio"], tool: "", arguments: [], output: .svg),
        PreviewTool(id: "svg", name: "SVG", extensions: ["svg"], tool: "", arguments: [], output: .svg),
        PreviewTool(id: "asciidoc", name: "AsciiDoc", extensions: ["adoc", "asciidoc", "asc"],
                    tool: "asciidoctor", arguments: ["-o", "-", "-"], output: .html),
        PreviewTool(id: "rst", name: "reStructuredText", extensions: ["rst", "rest"],
                    tool: "pandoc", arguments: ["-f", "rst", "-t", "html", "--standalone"], output: .html),
        PreviewTool(id: "org", name: "Org Mode", extensions: ["org"],
                    tool: "pandoc", arguments: ["-f", "org", "-t", "html", "--standalone"], output: .html),
        PreviewTool(id: "textile", name: "Textile", extensions: ["textile"],
                    tool: "pandoc", arguments: ["-f", "textile", "-t", "html", "--standalone"], output: .html),
        PreviewTool(id: "docbook", name: "DocBook", extensions: ["docbook", "dbk"],
                    tool: "pandoc", arguments: ["-f", "docbook", "-t", "html", "--standalone"], output: .html),
        PreviewTool(id: "man", name: "Man Page", extensions: ["man", "1", "2", "3", "4", "5", "6", "7", "8"],
                    tool: "mandoc", arguments: ["-T", "html", "-O", "fragment"], output: .html),
        PreviewTool(id: "typst", name: "Typst", extensions: ["typ"],
                    tool: "typst", arguments: ["compile", "--format", "pdf", "-", "-"], output: .pdf),
    ]

    public static func forExtension(_ ext: String) -> PreviewTool? {
        let key = ext.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return all.first { $0.extensions.contains(key) }
    }

    /// True when the converter is installed (built-in renderers always are).
    public var isAvailable: Bool { isBuiltIn || ExternalTool.find(tool) != nil }

    /// Renders `source`. Throws `toolMissing` with an install hint when the converter is absent.
    public func render(_ source: Data) throws -> PreviewOutput {
        switch id {
        case "svg":
            return .svg(decodeText(source))
        case "drawio":
            return .svg(try DrawIO.svg(from: source))
        default:
            let data = try ExternalTool.run(tool, arguments: arguments, input: source)
            switch output {
            case .svg: return .svg(decodeText(data))
            case .html: return .html(decodeText(data))
            case .pdf: return .pdf(data)
            }
        }
    }
}

/// draw.io (diagrams.net) files: decodes the compressed `<diagram>` payload and draws vertices and edges as
/// basic SVG shapes. Styles beyond fill, stroke, ellipse and rhombus are ignored.
public enum DrawIO {
    /// The `mxGraphModel` XML of the first diagram (page) of a .drawio file.
    public static func model(from data: Data) throws -> String {
        let text = decodeText(data)
        if text.contains("<mxGraphModel") && !text.contains("<diagram") {
            return text
        }
        guard let root = try? OXNode.parse(data) else { throw FormatError.parse("Not a draw.io file.") }
        guard let diagram = (root.local == "diagram" ? root : root.descendants("diagram").first) else {
            if root.local == "mxGraphModel" { return text }
            throw FormatError.parse("The draw.io file has no diagram.")
        }
        if diagram.descendants("mxGraphModel").first != nil || diagram.elements.contains(where: { $0.local == "mxGraphModel" }) {
            return text
        }
        let payload = diagram.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else { throw FormatError.parse("The draw.io diagram is empty.") }
        return try inflate(payload)
    }

    /// base64 → raw deflate → percent-decoded XML.
    static func inflate(_ payload: String) throws -> String {
        guard let compressed = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else {
            throw FormatError.parse("The draw.io diagram is not valid base64.")
        }
        #if canImport(Darwin)
        guard let raw = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: raw, encoding: .utf8) else {
            throw FormatError.parse("The draw.io diagram could not be decompressed.")
        }
        return text.removingPercentEncoding ?? text
        #else
        throw FormatError.unsupported("compressed draw.io diagrams on this platform (save the diagram uncompressed in draw.io)")
        #endif
    }

    private struct Cell {
        var id: String
        var parent: String?
        var value: String
        var style: String
        var isVertex: Bool
        var isEdge: Bool
        var source: String?
        var target: String?
        var x = 0.0, y = 0.0, width = 0.0, height = 0.0
    }

    public static func svg(from data: Data) throws -> String {
        let modelXML = try model(from: data)
        guard let root = try? OXNode.parse(Data(modelXML.utf8)) else { throw FormatError.parse("The draw.io model is not valid XML.") }
        var cells: [String: Cell] = [:]
        var order: [String] = []
        for node in root.descendants("mxCell") {
            guard let id = node.attrs["id"] else { continue }
            var cell = Cell(id: id, parent: node.attrs["parent"], value: node.attrs["value"] ?? "", style: node.attrs["style"] ?? "",
                            isVertex: node.attrs["vertex"] == "1", isEdge: node.attrs["edge"] == "1",
                            source: node.attrs["source"], target: node.attrs["target"])
            if let geometry = node.elements.first(where: { $0.local == "mxGeometry" }) {
                cell.x = Double(geometry.attrs["x"] ?? "") ?? 0
                cell.y = Double(geometry.attrs["y"] ?? "") ?? 0
                cell.width = Double(geometry.attrs["width"] ?? "") ?? 0
                cell.height = Double(geometry.attrs["height"] ?? "") ?? 0
            }
            cells[id] = cell
            order.append(id)
        }
        func origin(_ cell: Cell, depth: Int = 0) -> (Double, Double) {
            guard depth < 8, let parentID = cell.parent, let parent = cells[parentID], parent.isVertex else { return (cell.x, cell.y) }
            let base = origin(parent, depth: depth + 1)
            return (base.0 + cell.x, base.1 + cell.y)
        }
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        var frames: [String: (x: Double, y: Double, w: Double, h: Double)] = [:]
        for id in order {
            guard let cell = cells[id], cell.isVertex else { continue }
            let (x, y) = origin(cell)
            frames[id] = (x, y, cell.width, cell.height)
            minX = min(minX, x); minY = min(minY, y)
            maxX = max(maxX, x + cell.width); maxY = max(maxY, y + cell.height)
        }
        guard !frames.isEmpty else { throw FormatError.parse("The draw.io diagram has no shapes.") }
        let margin = 20.0
        let width = maxX - minX + margin * 2
        let height = maxY - minY + margin * 2
        var body = ""
        func color(_ style: String, _ key: String, fallback: String) -> String {
            for part in style.split(separator: ";") where part.hasPrefix(key + "=") {
                let value = String(part.dropFirst(key.count + 1))
                if value.hasPrefix("#") || value.allSatisfy({ $0.isLetter }) { return value == "none" ? "none" : value }
            }
            return fallback
        }
        for id in order {
            guard let cell = cells[id], cell.isEdge, let s = cell.source.flatMap({ frames[$0] }), let t = cell.target.flatMap({ frames[$0] }) else { continue }
            body += "<line x1=\"\(fmt(s.x + s.w / 2 - minX + margin))\" y1=\"\(fmt(s.y + s.h / 2 - minY + margin))\" x2=\"\(fmt(t.x + t.w / 2 - minX + margin))\" y2=\"\(fmt(t.y + t.h / 2 - minY + margin))\" stroke=\"#555555\" stroke-width=\"1.5\"/>"
        }
        for id in order {
            guard let cell = cells[id], cell.isVertex, let f = frames[id] else { continue }
            let x = f.x - minX + margin, y = f.y - minY + margin
            let fill = color(cell.style, "fillColor", fallback: "#ffffff")
            let stroke = color(cell.style, "strokeColor", fallback: "#333333")
            let attrs = "fill=\"\(XLSXWriter.escape(fill))\" stroke=\"\(XLSXWriter.escape(stroke))\" stroke-width=\"1.5\""
            if cell.style.contains("ellipse") {
                body += "<ellipse cx=\"\(fmt(x + f.w / 2))\" cy=\"\(fmt(y + f.h / 2))\" rx=\"\(fmt(f.w / 2))\" ry=\"\(fmt(f.h / 2))\" \(attrs)/>"
            } else if cell.style.contains("rhombus") {
                body += "<polygon points=\"\(fmt(x + f.w / 2)),\(fmt(y)) \(fmt(x + f.w)),\(fmt(y + f.h / 2)) \(fmt(x + f.w / 2)),\(fmt(y + f.h)) \(fmt(x)),\(fmt(y + f.h / 2))\" \(attrs)/>"
            } else {
                body += "<rect x=\"\(fmt(x))\" y=\"\(fmt(y))\" width=\"\(fmt(f.w))\" height=\"\(fmt(f.h))\" \(attrs)/>"
            }
            let label = plainLabel(cell.value)
            if !label.isEmpty {
                body += "<text x=\"\(fmt(x + f.w / 2))\" y=\"\(fmt(y + f.h / 2))\" text-anchor=\"middle\" dominant-baseline=\"middle\" font-family=\"sans-serif\" font-size=\"12\" fill=\"#222222\">\(XLSXWriter.escape(label))</text>"
            }
        }
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(fmt(width))\" height=\"\(fmt(height))\" viewBox=\"0 0 \(fmt(width)) \(fmt(height))\">\(body)</svg>"
    }

    /// Cell labels may contain HTML: drop tags and decode the common entities.
    static func plainLabel(_ value: String) -> String {
        var out = ""
        var inTag = false
        for ch in value {
            if ch == "<" { inTag = true; continue }
            if ch == ">" { inTag = false; out += " "; continue }
            if !inTag { out.append(ch) }
        }
        return out.replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func fmt(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
