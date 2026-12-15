import Foundation

/// Markdown to a minimal valid OpenDocument text package (.odt).
public enum OpenDocumentWriter {
    public static func entries(markdown: String, title: String? = nil) -> [(name: String, data: Data)] {
        let ns = "xmlns:office=\"urn:oasis:names:tc:opendocument:xmlns:office:1.0\" xmlns:text=\"urn:oasis:names:tc:opendocument:xmlns:text:1.0\" xmlns:table=\"urn:oasis:names:tc:opendocument:xmlns:table:1.0\" xmlns:style=\"urn:oasis:names:tc:opendocument:xmlns:style:1.0\" xmlns:fo=\"urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" xmlns:svg=\"urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:meta=\"urn:oasis:names:tc:opendocument:xmlns:meta:1.0\""
        let content = header + "<office:document-content \(ns) office:version=\"1.2\">" + automaticStyles()
            + "<office:body><office:text>\(body(MarkdownModel.parse(markdown)))</office:text></office:body></office:document-content>"
        let styles = header + "<office:document-styles \(ns) office:version=\"1.2\"><office:styles><style:style style:name=\"Standard\" style:family=\"paragraph\"/></office:styles></office:document-styles>"
        let meta = header + "<office:document-meta \(ns) office:version=\"1.2\"><office:meta><dc:title>\(XLSXWriter.escape(title ?? ""))</dc:title></office:meta></office:document-meta>"
        let manifest = header + "<manifest:manifest xmlns:manifest=\"urn:oasis:names:tc:opendocument:xmlns:manifest:1.0\" manifest:version=\"1.2\"><manifest:file-entry manifest:full-path=\"/\" manifest:version=\"1.2\" manifest:media-type=\"application/vnd.oasis.opendocument.text\"/><manifest:file-entry manifest:full-path=\"content.xml\" manifest:media-type=\"text/xml\"/><manifest:file-entry manifest:full-path=\"styles.xml\" manifest:media-type=\"text/xml\"/><manifest:file-entry manifest:full-path=\"meta.xml\" manifest:media-type=\"text/xml\"/></manifest:manifest>"
        return [
            (name: "mimetype", data: Data("application/vnd.oasis.opendocument.text".utf8)),
            (name: "META-INF/manifest.xml", data: Data(manifest.utf8)),
            (name: "content.xml", data: Data(content.utf8)),
            (name: "styles.xml", data: Data(styles.utf8)),
            (name: "meta.xml", data: Data(meta.utf8)),
        ]
    }

    /// Writes the document to `url` (needs the `zip` tool).
    public static func write(markdown: String, title: String? = nil, to url: URL) throws {
        try ShellZipArchive.write(entries: entries(markdown: markdown, title: title), to: url)
    }

    private static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"

    private static func spanStyleName(_ run: InlineRun) -> String? {
        if run.code { return "Tcode" }
        var name = ""
        if run.bold { name += "b" }
        if run.italic { name += "i" }
        if run.strike { name += "s" }
        return name.isEmpty ? nil : "T" + name
    }

    private static func automaticStyles() -> String {
        var xml = "<office:automatic-styles>"
        for bold in [false, true] {
            for italic in [false, true] {
                for strike in [false, true] where bold || italic || strike {
                    var name = "T"
                    var props = ""
                    if bold { name += "b"; props += " fo:font-weight=\"bold\"" }
                    if italic { name += "i"; props += " fo:font-style=\"italic\"" }
                    if strike { name += "s"; props += " style:text-line-through-style=\"solid\"" }
                    xml += "<style:style style:name=\"\(name)\" style:family=\"text\"><style:text-properties\(props)/></style:style>"
                }
            }
        }
        xml += "<style:style style:name=\"Tcode\" style:family=\"text\"><style:text-properties style:font-name=\"Menlo\" fo:font-family=\"Menlo\"/></style:style>"
        xml += "<style:style style:name=\"Quote\" style:family=\"paragraph\"><style:paragraph-properties fo:margin-left=\"1cm\"/><style:text-properties fo:font-style=\"italic\"/></style:style>"
        xml += "<style:style style:name=\"CodeBlock\" style:family=\"paragraph\"><style:text-properties style:font-name=\"Menlo\" fo:font-family=\"Menlo\"/></style:style>"
        for (name, ordered) in [("LBullet", false), ("LNumber", true)] {
            xml += "<text:list-style style:name=\"\(name)\">"
            for level in 1...9 {
                let indent = "<style:list-level-properties text:list-level-position-and-space-mode=\"label-alignment\"><style:list-level-label-alignment text:label-followed-by=\"listtab\" text:list-tab-stop-position=\"\(Double(level) * 0.635 + 0.635)cm\" fo:text-indent=\"-0.635cm\" fo:margin-left=\"\(Double(level) * 0.635 + 0.635)cm\"/></style:list-level-properties>"
                if ordered {
                    xml += "<text:list-level-style-number text:level=\"\(level)\" style:num-suffix=\".\" style:num-format=\"1\">\(indent)</text:list-level-style-number>"
                } else {
                    xml += "<text:list-level-style-bullet text:level=\"\(level)\" text:bullet-char=\"\u{2022}\">\(indent)</text:list-level-style-bullet>"
                }
            }
            xml += "</text:list-style>"
        }
        return xml + "</office:automatic-styles>"
    }

    private static func runs(_ list: [InlineRun]) -> String {
        var out = ""
        for run in list {
            var piece = XLSXWriter.escape(run.text)
            if let style = spanStyleName(run) {
                piece = "<text:span text:style-name=\"\(style)\">\(piece)</text:span>"
            }
            if let target = run.link {
                piece = "<text:a xlink:type=\"simple\" xlink:href=\"\(XLSXWriter.escape(target))\">\(piece)</text:a>"
            }
            out += piece
        }
        return out
    }

    private static func body(_ blocks: [MarkdownBlock]) -> String {
        var xml = ""
        var tableCount = 0
        for block in blocks {
            switch block {
            case .heading(let level, let content):
                xml += "<text:h text:outline-level=\"\(level)\">\(runs(content))</text:h>"
            case .paragraph(let content):
                xml += "<text:p>\(runs(content))</text:p>"
            case .quote(let content):
                xml += "<text:p text:style-name=\"Quote\">\(runs(content))</text:p>"
            case .rule:
                xml += "<text:p/>"
            case .code(let text):
                for line in text.components(separatedBy: "\n") {
                    xml += "<text:p text:style-name=\"CodeBlock\">\(XLSXWriter.escape(line))</text:p>"
                }
            case .list(let ordered, let items):
                xml += list(items, style: ordered ? "LNumber" : "LBullet")
            case .table(let header, let rows):
                let columns = max(header.count, rows.map { $0.count }.max() ?? 0)
                tableCount += 1
                xml += "<table:table table:name=\"Table\(tableCount)\"><table:table-column table:number-columns-repeated=\"\(max(columns, 1))\"/>"
                func row(_ cells: [[InlineRun]]) -> String {
                    var tr = "<table:table-row>"
                    for column in 0..<columns {
                        let cell = column < cells.count ? cells[column] : []
                        tr += "<table:table-cell office:value-type=\"string\"><text:p>\(runs(cell))</text:p></table:table-cell>"
                    }
                    return tr + "</table:table-row>"
                }
                xml += "<table:table-header-rows>\(row(header))</table:table-header-rows>"
                for cells in rows { xml += row(cells) }
                xml += "</table:table>"
            }
        }
        return xml
    }

    /// Nested `text:list` elements from a flat list of depth-tagged entries.
    private static func list(_ items: [ListEntry], style: String) -> String {
        var xml = ""
        var current = -1
        for item in items {
            let depth = min(item.depth, current + 1)
            if current == -1 {
                xml += "<text:list text:style-name=\"\(style)\"><text:list-item>"
                current = 0
            } else if depth > current {
                xml += "<text:list><text:list-item>"
                current = depth
            } else {
                xml += "</text:list-item>"
                while current > depth {
                    xml += "</text:list></text:list-item>"
                    current -= 1
                }
                xml += "<text:list-item>"
            }
            xml += "<text:p>\(runs(item.runs))</text:p>"
        }
        guard current >= 0 else { return "" }
        xml += "</text:list-item>"
        while current > 0 {
            xml += "</text:list></text:list-item>"
            current -= 1
        }
        return xml + "</text:list>"
    }
}
