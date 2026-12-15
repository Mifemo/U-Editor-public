import Foundation

/// Markdown to a minimal valid EPUB 3 package: one XHTML chapter per top-level heading, a navigation document
/// and the OPF manifest. The `mimetype` entry comes first.
public enum EpubWriter {
    public static func entries(markdown: String, title: String? = nil, author: String? = nil,
                               identifier: String = "urn:uuid:" + UUID().uuidString) -> [(name: String, data: Data)] {
        let blocks = MarkdownModel.parse(markdown)
        var resolvedTitle = title ?? ""
        if resolvedTitle.isEmpty {
            for case .heading(_, let runs) in blocks { resolvedTitle = MarkdownModel.plain(runs); break }
        }
        if resolvedTitle.isEmpty { resolvedTitle = "Untitled" }

        // Split at H1 (a leading run of blocks before the first H1 stays its own chapter).
        var chapters: [(title: String, blocks: [MarkdownBlock])] = []
        for block in blocks {
            if case .heading(1, let runs) = block {
                chapters.append((MarkdownModel.plain(runs), [block]))
            } else if chapters.isEmpty {
                chapters.append((resolvedTitle, [block]))
            } else {
                chapters[chapters.count - 1].blocks.append(block)
            }
        }
        if chapters.isEmpty { chapters = [(resolvedTitle, [])] }

        var result: [(name: String, data: Data)] = [
            (name: "mimetype", data: Data("application/epub+zip".utf8)),
            (name: "META-INF/container.xml", data: Data((xmlHeader + "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>").utf8)),
        ]
        var manifest = "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>"
        var spine = ""
        var toc = ""
        for (offset, chapter) in chapters.enumerated() {
            let file = String(format: "chapter%03d.xhtml", offset + 1)
            manifest += "<item id=\"c\(offset + 1)\" href=\"\(file)\" media-type=\"application/xhtml+xml\"/>"
            spine += "<itemref idref=\"c\(offset + 1)\"/>"
            toc += "<li><a href=\"\(file)\">\(XLSXWriter.escape(chapter.title))</a></li>"
            let xhtml = page(title: chapter.title, body: html(chapter.blocks))
            result.append((name: "OEBPS/" + file, data: Data(xhtml.utf8)))
        }
        let nav = page(title: resolvedTitle, body: "<nav epub:type=\"toc\" id=\"toc\"><h1>\(XLSXWriter.escape(resolvedTitle))</h1><ol>\(toc)</ol></nav>",
                       extraNamespace: " xmlns:epub=\"http://www.idpf.org/2007/ops\"")
        result.append((name: "OEBPS/nav.xhtml", data: Data(nav.utf8)))
        let creator = (author ?? "").isEmpty ? "" : "<dc:creator>\(XLSXWriter.escape(author ?? ""))</dc:creator>"
        let opf = xmlHeader + "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"bookid\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:identifier id=\"bookid\">\(XLSXWriter.escape(identifier))</dc:identifier><dc:title>\(XLSXWriter.escape(resolvedTitle))</dc:title>\(creator)<dc:language>en</dc:language><meta property=\"dcterms:modified\">2000-01-01T00:00:00Z</meta></metadata><manifest>\(manifest)</manifest><spine>\(spine)</spine></package>"
        result.append((name: "OEBPS/content.opf", data: Data(opf.utf8)))
        return result
    }

    /// Writes the book to `url` (needs the `zip` tool).
    public static func write(markdown: String, title: String? = nil, author: String? = nil, to url: URL) throws {
        try ShellZipArchive.write(entries: entries(markdown: markdown, title: title, author: author), to: url)
    }

    private static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"

    private static func page(title: String, body: String, extraNamespace: String = "") -> String {
        xmlHeader + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\"\(extraNamespace) lang=\"en\"><head><meta charset=\"utf-8\"/><title>\(XLSXWriter.escape(title))</title></head><body>\(body)</body></html>"
    }

    private static func runs(_ list: [InlineRun]) -> String {
        var out = ""
        for run in list {
            var piece = XLSXWriter.escape(run.text)
            if run.code { piece = "<code>\(piece)</code>" }
            if run.bold { piece = "<strong>\(piece)</strong>" }
            if run.italic { piece = "<em>\(piece)</em>" }
            if run.strike { piece = "<del>\(piece)</del>" }
            if let target = run.link { piece = "<a href=\"\(XLSXWriter.escape(target))\">\(piece)</a>" }
            out += piece
        }
        return out
    }

    private static func html(_ blocks: [MarkdownBlock]) -> String {
        var xml = ""
        for block in blocks {
            switch block {
            case .heading(let level, let content): xml += "<h\(level)>\(runs(content))</h\(level)>"
            case .paragraph(let content): xml += "<p>\(runs(content))</p>"
            case .quote(let content): xml += "<blockquote><p>\(runs(content))</p></blockquote>"
            case .rule: xml += "<hr/>"
            case .code(let text): xml += "<pre><code>\(XLSXWriter.escape(text))</code></pre>"
            case .list(let ordered, let items): xml += list(items, tag: ordered ? "ol" : "ul")
            case .table(let header, let rows):
                xml += "<table><thead><tr>" + header.map { "<th>\(runs($0))</th>" }.joined() + "</tr></thead><tbody>"
                for row in rows { xml += "<tr>" + row.map { "<td>\(runs($0))</td>" }.joined() + "</tr>" }
                xml += "</tbody></table>"
            }
        }
        return xml
    }

    private static func list(_ items: [ListEntry], tag: String) -> String {
        var xml = ""
        var current = -1
        for item in items {
            let depth = min(item.depth, current + 1)
            if current == -1 {
                xml += "<\(tag)><li>"
                current = 0
            } else if depth > current {
                xml += "<\(tag)><li>"
                current = depth
            } else {
                xml += "</li>"
                while current > depth {
                    xml += "</\(tag)></li>"
                    current -= 1
                }
                xml += "<li>"
            }
            xml += runs(item.runs)
        }
        guard current >= 0 else { return "" }
        xml += "</li>"
        while current > 0 {
            xml += "</\(tag)></li>"
            current -= 1
        }
        return xml + "</\(tag)>"
    }
}
