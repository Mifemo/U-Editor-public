import Foundation

/// EPUB to Markdown: title from the OPF metadata, chapters in spine order converted from XHTML.
public enum EpubReader {
    public static func markdown(from archive: any ZipArchive) throws -> String {
        guard let container = OfficeArchive.parseXML(archive, "META-INF/container.xml"),
              let opfPath = container.descendants("rootfile").first?.attrs["full-path"],
              let opf = OfficeArchive.parseXML(archive, opfPath) else {
            throw FormatError.parse("Not an EPUB (META-INF/container.xml or the package file is missing).")
        }
        var manifest: [String: String] = [:]
        for item in opf.descendants("item") {
            if let id = item.attrs["id"], let href = item.attrs["href"] { manifest[id] = href }
        }
        var blocks = MDBlocks()
        let title = opf.descendants("title").first?.plainText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !title.isEmpty { blocks.add("# " + OfficeMarkdown.escape(title)) }
        let author = opf.descendants("creator").first?.plainText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !author.isEmpty { blocks.add("*" + OfficeMarkdown.escape(author) + "*") }

        for itemref in opf.descendants("itemref") {
            guard itemref.attrs["linear"] != "no", let idref = itemref.attrs["idref"], let href = manifest[idref] else { continue }
            let path = OfficePath.resolve(href, relativeTo: opfPath)
            guard let data = try? archive.read(path) else { continue }
            let markdown = HTMLText.convert(bodyHTML(decodeText(data)), markdown: true)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            blocks.add(markdown)
        }
        let text = blocks.joined()
        return text.isEmpty ? "" : text + "\n"
    }

    /// The part of an XHTML document inside <body> (the whole text when there is none).
    static func bodyHTML(_ html: String) -> String {
        guard let open = html.range(of: "<body", options: .caseInsensitive),
              let close = html[open.upperBound...].firstIndex(of: ">") else { return html }
        let start = html.index(after: close)
        if let end = html.range(of: "</body>", options: [.caseInsensitive, .backwards]), end.lowerBound >= start {
            return String(html[start..<end.lowerBound])
        }
        return String(html[start...])
    }
}
