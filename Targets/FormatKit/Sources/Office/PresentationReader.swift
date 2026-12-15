import Foundation

/// PPTX and ODP to an outline: one `## Slide N: Title` section per slide, bullets for body text, notes as a quote.
public enum PresentationReader {
    public static func markdown(fromPPTX archive: any ZipArchive) throws -> String {
        guard let presentation = OfficeArchive.parseXML(archive, "ppt/presentation.xml") else {
            throw FormatError.parse("Not a PowerPoint file (ppt/presentation.xml missing).")
        }
        let rels = OfficePath.relationships(archive, part: "ppt/presentation.xml")
        var paths: [String] = []
        for id in presentation.descendants("sldId") {
            if let rid = id.attrs["r:id"], let rel = rels[rid] {
                paths.append(OfficePath.resolve(rel.target, relativeTo: "ppt/presentation.xml"))
            }
        }
        if paths.isEmpty {
            // No slide list: fall back to slideN.xml numeric order.
            let names = ((try? archive.entryNames()) ?? []).filter {
                $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml")
            }
            paths = names.sorted { (numericSuffix($0), $0) < (numericSuffix($1), $1) }
        }
        var slides: [(title: String, body: MDBlocks, notes: String)] = []
        for path in paths {
            guard let root = OfficeArchive.parseXML(archive, path) else { continue }
            var title = ""
            var body = MDBlocks()
            shapes(in: root, title: &title, body: &body)
            var notes = ""
            let slideRels = OfficePath.relationships(archive, part: path)
            if let rel = slideRels.values.first(where: { $0.type.hasSuffix("/notesSlide") }),
               let notesRoot = OfficeArchive.parseXML(archive, OfficePath.resolve(rel.target, relativeTo: path)) {
                var ignoredTitle = ""
                var notesBody = MDBlocks()
                shapes(in: notesRoot, title: &ignoredTitle, body: &notesBody, notesMode: true)
                notes = notesBody.joined()
            }
            slides.append((title, body, notes))
        }
        return OfficeMarkdown.renderOutline(slides)
    }

    private static func numericSuffix(_ name: String) -> Int {
        Int(name.filter { $0.isNumber }) ?? 0
    }

    private static func shapes(in node: OXNode, title: inout String, body: inout MDBlocks, notesMode: Bool = false) {
        for element in node.elements {
            switch element.local {
            case "sp":
                shape(element, title: &title, body: &body, notesMode: notesMode)
            case "graphicFrame":
                if !notesMode, let tbl = element.descendants("tbl").first { body.add(table(tbl)) }
            case "pic":
                if !notesMode {
                    let alt = element.descendants("cNvPr").first?.attr("descr") ?? ""
                    if !alt.isEmpty { body.add("![\(alt)]()") }
                }
            case "spTree", "grpSp", "cSld":
                shapes(in: element, title: &title, body: &body, notesMode: notesMode)
            default:
                break
            }
        }
    }

    private static func shape(_ sp: OXNode, title: inout String, body: inout MDBlocks, notesMode: Bool) {
        let type = sp.descendants("ph").first?.attr("type")
        let hasPlaceholder = sp.descendants("ph").first != nil
        guard let txBody = sp.child("txBody") else { return }
        if ["dt", "ftr", "sldNum", "sldImg", "hdr"].contains(type ?? "") { return }
        if notesMode && type != "body" { return }
        let isTitle = type == "title" || type == "ctrTitle"
        for p in txBody.kids("p") {
            var text = ""
            for item in p.elements {
                switch item.local {
                case "r", "fld": text += item.child("t")?.plainText ?? ""
                case "br": text += " "
                default: break
                }
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if isTitle {
                title += (title.isEmpty ? "" : " ") + OfficeMarkdown.escape(text)
                continue
            }
            let props = p.child("pPr")
            let level = props?.attr("lvl").flatMap { Int($0) } ?? 0
            let explicitBullet = props?.child("buChar") != nil || props?.child("buAutoNum") != nil
            let noBullet = props?.child("buNone") != nil
            let isBody = type == "body" || (hasPlaceholder && type == nil) || explicitBullet
            let escaped = OfficeMarkdown.escape(text)
            if notesMode {
                body.add(escaped)
            } else if isBody && !noBullet {
                body.add(String(repeating: "    ", count: min(max(level, 0), 8)) + "- " + escaped, list: true)
            } else {
                body.add(escaped)
            }
        }
    }

    private static func table(_ tbl: OXNode) -> String {
        var rows: [[String]] = []
        for tr in tbl.kids("tr") {
            rows.append(tr.kids("tc").map { cell in
                cell.descendants("t").map { $0.plainText }.joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            })
        }
        guard let header = rows.first else { return "" }
        return FormatMarkdown.renderTable(TableModel(header: header, rows: Array(rows.dropFirst())))
            .trimmingCharacters(in: .newlines)
    }

    // MARK: ODP

    public static func markdown(fromODP archive: any ZipArchive) throws -> String {
        guard let content = OfficeArchive.parseXML(archive, "content.xml") else {
            throw FormatError.parse("Not an OpenDocument file (content.xml missing).")
        }
        var roots = [content]
        if let styles = OfficeArchive.parseXML(archive, "styles.xml") { roots.append(styles) }
        let converter = ODFConverter(styleRoots: roots)
        guard let presentation = content.descendants("presentation").first else {
            throw FormatError.parse("The document has no presentation body.")
        }
        var slides: [(title: String, body: MDBlocks, notes: String)] = []
        for page in presentation.kids("page") {
            var title = ""
            var body = MDBlocks()
            for frame in page.kids("frame") {
                let cls = frame.attr("class") ?? ""
                if cls == "title" {
                    title = OfficeMarkdown.escape(frame.descendants("p").map { $0.plainText }.joined(separator: " "))
                    continue
                }
                if let box = frame.child("text-box") {
                    converter.blocks(of: box, into: &body)
                } else if let image = frame.descendants("image").first, let href = image.attrs["xlink:href"] {
                    body.add("![\(frame.child("desc")?.plainText ?? "")](\(href))")
                }
            }
            var notes = ""
            if let notesNode = page.child("notes") {
                var notesBlocks = MDBlocks()
                for frame in notesNode.kids("frame") where (frame.attr("class") ?? "") == "notes" {
                    if let box = frame.child("text-box") { converter.blocks(of: box, into: &notesBlocks) }
                }
                notes = notesBlocks.joined()
            }
            slides.append((title.trimmingCharacters(in: .whitespacesAndNewlines), body, notes))
        }
        return OfficeMarkdown.renderOutline(slides)
    }
}
