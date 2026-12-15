import Foundation
import FormatKit
#if canImport(AppKit) && canImport(PDFKit)
import AppKit
import PDFKit
#endif

/// Preview-pane HTML for FormatKit previewers (PlantUML, Graphviz, draw.io, SVG, AsciiDoc, reST, Org, Typst…)
/// and for `.log` files (level-coloured rows). A missing converter shows its install hint instead of failing.
enum ToolPreview {
    /// True when `ext` has a FormatKit previewer or is a log file.
    static func handles(_ ext: String) -> Bool {
        let key = ext.lowercased()
        return key == "log" || PreviewTool.forExtension(key) != nil
    }

    /// The preview page for `text`, or nil when `ext` is not handled. Runs converters synchronously: call off the main thread.
    static func html(ext: String, text: String, isDark: Bool) -> String? {
        let key = ext.lowercased()
        if key == "log" { return page(body: logTable(text), isDark: isDark) }
        guard let tool = PreviewTool.forExtension(key) else { return nil }
        guard tool.isAvailable else {
            return page(body: notice("\(tool.name) preview needs “\(tool.tool)”. \(ExternalTool.installHint(tool.tool))"), isDark: isDark)
        }
        do {
            switch try tool.render(Data(text.utf8)) {
            case .html(let html):
                return PreviewRenderer.htmlDocument(html)
            case .svg(let svg):
                return page(body: "<div class=\"diagram\">\(svg)</div>", isDark: isDark)
            case .pdf(let data):
                return page(body: pdfPages(data), isDark: isDark)
            }
        } catch {
            return page(body: notice("\(tool.name) preview failed: \(escape(error.localizedDescription))"), isDark: isDark)
        }
    }

    /// Log lines as a table: line number, level (coloured), text. Capped so huge logs stay responsive.
    static func logTable(_ text: String, limit: Int = 5000) -> String {
        let entries = LogParser.parse(text)
        var rows = ""
        for entry in entries.prefix(limit) {
            let level = entry.level.map { String(describing: $0) } ?? "none"
            rows += "<tr class=\"lvl-\(level)\"><td class=\"n\">\(entry.lineNumber)</td>"
                + "<td class=\"l\">\(entry.level?.title ?? "")</td>"
                + "<td class=\"t\">\(escape(entry.text))</td></tr>\n"
        }
        if entries.count > limit {
            rows += "<tr><td></td><td></td><td class=\"t\">… \(entries.count - limit) more lines (open as text to see all)</td></tr>"
        }
        return "<table class=\"log\">\(rows)</table>"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func notice(_ message: String) -> String {
        "<p class=\"notice\">\(escape(message))</p>"
    }

    /// Typst output: each page as an inline PNG (macOS only; elsewhere a notice).
    private static func pdfPages(_ data: Data) -> String {
        #if canImport(AppKit) && canImport(PDFKit)
        guard let document = PDFDocument(data: data) else { return notice("The converter produced no readable PDF.") }
        var out = ""
        for index in 0..<min(document.pageCount, 30) {
            guard let page = document.page(at: index) else { continue }
            let image = page.thumbnail(of: CGSize(width: 1000, height: 1400), for: .mediaBox)
            if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                out += "<img class=\"pdfpage\" alt=\"Page \(index + 1)\" src=\"data:image/png;base64,\(png.base64EncodedString())\">"
            }
        }
        return out.isEmpty ? notice("The converter produced no pages.") : out
        #else
        return notice("PDF output is not shown in this preview.")
        #endif
    }

    private static func page(body: String, isDark: Bool) -> String {
        let fg = isDark ? "#e6e6e6" : "#1d1d1f"
        let bg = isDark ? "#1e1e1e" : "#ffffff"
        let css = """
        body{font:13px -apple-system,system-ui,sans-serif;color:\(fg);background:\(bg);margin:16px}
        .diagram{text-align:center}.diagram svg{max-width:100%;height:auto}
        .pdfpage{display:block;max-width:100%;margin:0 auto 12px;box-shadow:0 1px 4px rgba(0,0,0,.3)}
        .notice{color:#8e8e93}
        table.log{border-collapse:collapse;width:100%;font:12px ui-monospace,Menlo,monospace}
        td{padding:1px 6px;vertical-align:top;white-space:pre-wrap}td.n{color:#8e8e93;text-align:right;width:1%}
        td.l{width:1%;font-weight:600}
        .lvl-warning td.l,.lvl-warning td.t{color:#b26a00}
        .lvl-error td.l,.lvl-error td.t,.lvl-critical td.l,.lvl-critical td.t{color:#d70015}
        .lvl-debug td.t,.lvl-trace td.t{color:#8e8e93}
        """
        let policy = "default-src 'none'; style-src 'unsafe-inline'; img-src data:"
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
            + "<meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">"
            + "<style>\(css)</style></head><body>\(body)</body></html>"
    }
}
