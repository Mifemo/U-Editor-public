import Foundation

/// Markdown to a minimal valid Word package (.docx): Heading1-6, Quote and Code paragraph styles, bullet and
/// numbered lists (9 levels), pipe tables, hyperlinks, bold/italic/strike/code runs.
public enum DocxWriter {
    public static func entries(markdown: String) -> [(name: String, data: Data)] {
        let (body, links) = documentBody(MarkdownModel.parse(markdown))
        let ns = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
        let document = xmlHeader + "<w:document \(ns)><w:body>\(body)<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"708\" w:footer=\"708\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        let types = xmlHeader + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/><Override PartName=\"/word/numbering.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml\"/></Types>"
        let rels = xmlHeader + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>"
        var docRels = xmlHeader + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        docRels += "<Relationship Id=\"rIdStyles\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        docRels += "<Relationship Id=\"rIdNumbering\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering\" Target=\"numbering.xml\"/>"
        for (id, target) in links {
            docRels += "<Relationship Id=\"\(id)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink\" Target=\"\(XLSXWriter.escape(target))\" TargetMode=\"External\"/>"
        }
        docRels += "</Relationships>"
        return [
            (name: "[Content_Types].xml", data: Data(types.utf8)),
            (name: "_rels/.rels", data: Data(rels.utf8)),
            (name: "word/document.xml", data: Data(document.utf8)),
            (name: "word/_rels/document.xml.rels", data: Data(docRels.utf8)),
            (name: "word/styles.xml", data: Data(stylesXML().utf8)),
            (name: "word/numbering.xml", data: Data(numberingXML().utf8)),
        ]
    }

    /// Writes the document to `url` (needs the `zip` tool).
    public static func write(markdown: String, to url: URL) throws {
        try ShellZipArchive.write(entries: entries(markdown: markdown), to: url)
    }

    private static let xmlHeader = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

    // MARK: Body

    private static func documentBody(_ blocks: [MarkdownBlock]) -> (String, [(String, String)]) {
        var xml = ""
        var links: [(String, String)] = []
        func linkID(_ target: String) -> String {
            if let existing = links.first(where: { $0.1 == target }) { return existing.0 }
            let id = "rIdLink\(links.count + 1)"
            links.append((id, target))
            return id
        }
        func runs(_ list: [InlineRun]) -> String {
            var out = ""
            for run in list {
                var props = ""
                if run.code { props += "<w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/>" }
                if run.bold { props += "<w:b/>" }
                if run.italic { props += "<w:i/>" }
                if run.strike { props += "<w:strike/>" }
                if run.link != nil { props += "<w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/>" }
                let rPr = props.isEmpty ? "" : "<w:rPr>\(props)</w:rPr>"
                let piece = "<w:r>\(rPr)<w:t xml:space=\"preserve\">\(XLSXWriter.escape(run.text))</w:t></w:r>"
                if let target = run.link {
                    out += "<w:hyperlink r:id=\"\(linkID(target))\">\(piece)</w:hyperlink>"
                } else {
                    out += piece
                }
            }
            return out
        }
        func paragraph(_ list: [InlineRun], style: String? = nil, extra: String = "") -> String {
            let pStyle = style.map { "<w:pStyle w:val=\"\($0)\"/>" } ?? ""
            let pPr = (pStyle + extra).isEmpty ? "" : "<w:pPr>\(pStyle)\(extra)</w:pPr>"
            return "<w:p>\(pPr)\(runs(list))</w:p>"
        }

        for block in blocks {
            switch block {
            case .heading(let level, let content):
                xml += paragraph(content, style: "Heading\(level)")
            case .paragraph(let content):
                xml += paragraph(content)
            case .quote(let content):
                xml += paragraph(content, style: "Quote")
            case .rule:
                xml += "<w:p><w:pPr><w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"999999\"/></w:pBdr></w:pPr></w:p>"
            case .code(let text):
                for line in text.components(separatedBy: "\n") {
                    xml += paragraph([InlineRun(text: line, code: true)], style: "Code")
                }
            case .list(let ordered, let items):
                for item in items {
                    let level = min(item.depth, 8)
                    let numId = ordered ? 2 : 1
                    xml += paragraph(item.runs, style: "ListParagraph",
                                     extra: "<w:numPr><w:ilvl w:val=\"\(level)\"/><w:numId w:val=\"\(numId)\"/></w:numPr>")
                }
            case .table(let header, let rows):
                xml += "<w:tbl><w:tblPr><w:tblW w:w=\"0\" w:type=\"auto\"/><w:tblBorders>"
                for side in ["top", "left", "bottom", "right", "insideH", "insideV"] {
                    xml += "<w:\(side) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"999999\"/>"
                }
                xml += "</w:tblBorders></w:tblPr>"
                let columns = max(header.count, rows.map { $0.count }.max() ?? 0)
                func row(_ cells: [[InlineRun]], bold: Bool) -> String {
                    var tr = "<w:tr>"
                    for column in 0..<columns {
                        var cell = column < cells.count ? cells[column] : []
                        if bold { for k in cell.indices { cell[k].bold = true } }
                        tr += "<w:tc><w:tcPr><w:tcW w:w=\"0\" w:type=\"auto\"/></w:tcPr>\(paragraph(cell))</w:tc>"
                    }
                    return tr + "</w:tr>"
                }
                xml += row(header, bold: true)
                for cells in rows { xml += row(cells, bold: false) }
                xml += "</w:tbl><w:p/>"
            }
        }
        if xml.isEmpty { xml = "<w:p/>" }
        return (xml, links)
    }

    // MARK: Parts

    private static func stylesXML() -> String {
        var xml = xmlHeader + "<w:styles xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">"
        xml += "<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Helvetica Neue\" w:hAnsi=\"Helvetica Neue\" w:cs=\"Helvetica Neue\"/><w:sz w:val=\"22\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after=\"120\" w:line=\"276\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults>"
        xml += "<w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/><w:qFormat/></w:style>"
        let sizes = [40, 32, 28, 26, 24, 22]
        for level in 1...6 {
            xml += "<w:style w:type=\"paragraph\" w:styleId=\"Heading\(level)\"><w:name w:val=\"heading \(level)\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:qFormat/><w:pPr><w:keepNext/><w:spacing w:before=\"240\" w:after=\"120\"/><w:outlineLvl w:val=\"\(level - 1)\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"\(sizes[level - 1])\"/></w:rPr></w:style>"
        }
        xml += "<w:style w:type=\"paragraph\" w:styleId=\"Quote\"><w:name w:val=\"Quote\"/><w:basedOn w:val=\"Normal\"/><w:qFormat/><w:pPr><w:ind w:left=\"720\"/></w:pPr><w:rPr><w:i/></w:rPr></w:style>"
        xml += "<w:style w:type=\"paragraph\" w:styleId=\"Code\"><w:name w:val=\"Code\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:spacing w:after=\"0\"/></w:pPr><w:rPr><w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/><w:sz w:val=\"20\"/></w:rPr></w:style>"
        xml += "<w:style w:type=\"paragraph\" w:styleId=\"ListParagraph\"><w:name w:val=\"List Paragraph\"/><w:basedOn w:val=\"Normal\"/><w:qFormat/><w:pPr><w:spacing w:after=\"40\"/></w:pPr></w:style>"
        return xml + "</w:styles>"
    }

    private static func numberingXML() -> String {
        var xml = xmlHeader + "<w:numbering xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\">"
        for (abstractId, ordered) in [(0, false), (1, true)] {
            xml += "<w:abstractNum w:abstractNumId=\"\(abstractId)\"><w:multiLevelType w:val=\"hybridMultilevel\"/>"
            for level in 0..<9 {
                let format = ordered ? "decimal" : "bullet"
                let text = ordered ? "%\(level + 1)." : "\u{2022}"
                xml += "<w:lvl w:ilvl=\"\(level)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(format)\"/><w:lvlText w:val=\"\(text)\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\(720 * (level + 1))\" w:hanging=\"360\"/></w:pPr></w:lvl>"
            }
            xml += "</w:abstractNum>"
        }
        xml += "<w:num w:numId=\"1\"><w:abstractNumId w:val=\"0\"/></w:num><w:num w:numId=\"2\"><w:abstractNumId w:val=\"1\"/></w:num>"
        return xml + "</w:numbering>"
    }
}
