import Foundation

/// Minimal Markdown-to-HTML renderer for live preview. Covers the
/// common-90% subset: headings, paragraphs, bold/italic/code, fenced
/// code blocks, unordered and ordered lists, blockquotes, horizontal
/// rules, links, images, and inline HTML pass-through.
///
/// This is deliberately self-contained — no dependency on cmark or
/// swift-markdown — so the preview is always available.
public enum MarkdownRenderer {

    /// Render Markdown source to an HTML body fragment (no <html>/<head>).
    public static func renderBody(_ markdown: String) -> String {
        // Math spans are lifted out first so `_`, `*` and `<` inside
        // formulas are not treated as Markdown; KaTeX typesets them later.
        let (text, maths) = extractMath(markdown)
        var html = renderBlocks(text)
        for (index, math) in maths.enumerated() {
            html = html.replacingOccurrences(of: mathPlaceholder(index), with: escapeHTML(math))
        }
        return html
    }

    private static func renderBlocks(_ markdown: String) -> String {
        let lines = markdown.components(separatedBy: "\n")
        var output = ""
        var i = 0

        while i < lines.count {
            let raw = lines[i]

            // Fenced code block: ``` or ~~~ optionally followed by a language.
            if let fence = matchFence(raw) {
                var code = ""
                i += 1
                while i < lines.count, matchFence(lines[i]) == nil {
                    if !code.isEmpty { code.append("\n") }
                    code.append(lines[i])
                    i += 1
                }
                if i < lines.count { i += 1 } // skip closing fence
                let langClass = fence.language.isEmpty ? "" : " class=\"language-\(escapeAttribute(fence.language))\""
                output += "<pre><code\(langClass)>\(escapeHTML(code))</code></pre>\n"
                continue
            }

            // Setext heading: a non-empty line followed by === or --- on
            // the next line becomes <h1> or <h2>.
            if i + 1 < lines.count, !raw.trimmingCharacters(in: .whitespaces).isEmpty {
                let next = lines[i + 1].trimmingCharacters(in: .whitespaces)
                if !next.isEmpty {
                    if next.allSatisfy({ $0 == "=" }) {
                        output += "<h1>\(renderInline(raw.trimmingCharacters(in: .whitespaces)))</h1>\n"
                        i += 2; continue
                    } else if next.allSatisfy({ $0 == "-" }) && next.count >= 2 {
                        output += "<h2>\(renderInline(raw.trimmingCharacters(in: .whitespaces)))</h2>\n"
                        i += 2; continue
                    }
                }
            }

            // ATX heading: 1-6 leading #s.
            let trimmedLeading = raw.drop(while: { $0 == " " })
            if let level = atxHeadingLevel(trimmedLeading) {
                let content = trimmedLeading.dropFirst(level)
                    .drop(while: { $0 == " " })
                    .trimmingCharacters(in: CharacterSet(charactersIn: " #"))
                output += "<h\(level)>\(renderInline(content))</h\(level)>\n"
                i += 1; continue
            }

            // Horizontal rule.
            let hrTrim = raw.trimmingCharacters(in: .whitespaces)
            if hrTrim.count >= 3, hrTrim.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" }),
               Set(hrTrim).count == 1 {
                output += "<hr>\n"
                i += 1; continue
            }

            // Blockquote.
            if raw.first == ">" || raw.hasPrefix(" >") {
                var quoteLines: [String] = []
                while i < lines.count, lines[i].first == ">" || lines[i].hasPrefix(" >") {
                    var l = lines[i]
                    while l.first == " " { l.removeFirst() }
                    if l.first == ">" { l.removeFirst() }
                    if l.first == " " { l.removeFirst() }
                    quoteLines.append(l)
                    i += 1
                }
                output += "<blockquote>\n\(renderBody(quoteLines.joined(separator: "\n")))</blockquote>\n"
                continue
            }

            // Unordered list.
            if isUnorderedListItem(raw) {
                var items: [String] = []
                while i < lines.count, isUnorderedListItem(lines[i]) {
                    items.append(stripListMarker(lines[i]))
                    i += 1
                }
                output += "<ul>\n"
                for item in items {
                    output += "<li>\(renderInline(item))</li>\n"
                }
                output += "</ul>\n"
                continue
            }

            // Ordered list.
            if isOrderedListItem(raw) {
                var items: [String] = []
                while i < lines.count, isOrderedListItem(lines[i]) {
                    items.append(stripOrderedMarker(lines[i]))
                    i += 1
                }
                output += "<ol>\n"
                for item in items {
                    output += "<li>\(renderInline(item))</li>\n"
                }
                output += "</ol>\n"
                continue
            }

            // Paragraph: consume until blank line.
            if raw.trimmingCharacters(in: .whitespaces).isEmpty {
                i += 1
                continue
            }
            var para: [String] = [raw]
            i += 1
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                  matchFence(lines[i]) == nil,
                  atxHeadingLevel(lines[i].drop(while: { $0 == " " })) == nil,
                  !isUnorderedListItem(lines[i]),
                  !isOrderedListItem(lines[i]),
                  !(lines[i].first == ">" || lines[i].hasPrefix(" >")) {
                para.append(lines[i])
                i += 1
            }
            let joined = para.joined(separator: " ")
            output += "<p>\(renderInline(joined))</p>\n"
        }

        return output
    }

    /// Render Markdown wrapped in a styled full HTML document.
    /// - Parameter baseDirectory: folder of the Markdown file; relative
    ///   local images are inlined as data: URIs so the sandboxed preview
    ///   can display them.
    public static func renderDocument(_ markdown: String, darkMode: Bool, baseDirectory: URL? = nil) -> String {
        var body = renderBody(markdown)
        if let baseDirectory { body = inlineLocalImages(body, baseDirectory: baseDirectory) }
        let hasMath = body.contains("$") || body.contains("\\(") || body.contains("\\[")
        let nonce = UUID().uuidString
        // Scripts run only if they carry the per-render nonce (KaTeX
        // loader below); any <script> embedded in the Markdown is blocked.
        let csp = "default-src 'none'; img-src data: file: https: http:; style-src 'unsafe-inline' https://cdn.jsdelivr.net; font-src https://cdn.jsdelivr.net data:; script-src 'nonce-\(nonce)' https://cdn.jsdelivr.net; form-action 'none'; base-uri 'none'"
        let math = hasMath ? """
        <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css">
        <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>
        <script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js"></script>
        <script nonce="\(nonce)">
        window.addEventListener('load', function () {
          if (typeof renderMathInElement !== 'function') return;
          renderMathInElement(document.body, {
            delimiters: [
              {left: '$$', right: '$$', display: true},
              {left: '\\\\[', right: '\\\\]', display: true},
              {left: '$', right: '$', display: false},
              {left: '\\\\(', right: '\\\\)', display: false}
            ],
            ignoredTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code'],
            throwOnError: false
          });
        });
        </script>
        """ : ""
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(csp)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(stylesheet(darkMode: darkMode))
        img { max-width: 100%; }
        </style>
        \(math)
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: - Math

    private static func mathPlaceholder(_ index: Int) -> String { "\u{E000}\(index)\u{E001}" }

    /// Replace `$…$`, `$$…$$`, `\(…\)` and `\[…\]` (outside code) with
    /// placeholders; returns the rewritten text and the original spans.
    static func extractMath(_ markdown: String) -> (String, [String]) {
        var maths: [String] = []
        var out = ""
        var inFence = false
        var pending = ""   // non-fence text, scanned as one unit so $$…$$ may span lines

        func flush() {
            out += replaceMath(in: pending, maths: &maths)
            pending = ""
        }

        let lines = markdown.components(separatedBy: "\n")
        for (n, line) in lines.enumerated() {
            let sep = n < lines.count - 1 ? "\n" : ""
            if matchFence(line) != nil {
                if !inFence { flush() }
                inFence.toggle()
                out += line + sep
            } else if inFence {
                out += line + sep
            } else {
                pending += line + sep
            }
        }
        flush()
        return (out, maths)
    }

    private static func replaceMath(in text: String, maths: inout [String]) -> String {
        let chars = Array(text)
        var out = ""
        var i = 0

        func find(_ needle: [Character], from: Int, sameLine: Bool) -> Int? {
            var j = from
            while j + needle.count <= chars.count {
                if sameLine && chars[j] == "\n" { return nil }
                if Array(chars[j..<j + needle.count]) == needle { return j }
                if chars[j] == "\\" { j += 2; continue }
                j += 1
            }
            return nil
        }
        func emit(_ end: Int, _ closeLen: Int) {
            maths.append(String(chars[i..<end + closeLen]))
            out += mathPlaceholder(maths.count - 1)
            i = end + closeLen
        }

        while i < chars.count {
            let c = chars[i]
            // Inline code: copy through the matching backtick run untouched.
            if c == "`" {
                var run = 0
                while i + run < chars.count, chars[i + run] == "`" { run += 1 }
                let ticks = [Character](repeating: "`", count: run)
                if let end = find(ticks, from: i + run, sameLine: false) {
                    out += String(chars[i..<end + run]); i = end + run; continue
                }
                out += String(chars[i..<i + run]); i += run; continue
            }
            if c == "\\", i + 1 < chars.count {
                let d = chars[i + 1]
                if d == "(", let end = find(["\\", ")"], from: i + 2, sameLine: false) { emit(end, 2); continue }
                if d == "[", let end = find(["\\", "]"], from: i + 2, sameLine: false) { emit(end, 2); continue }
                out.append(c); out.append(d); i += 2; continue   // keeps `\$` literal
            }
            if c == "$" {
                if i + 1 < chars.count, chars[i + 1] == "$" {
                    if let end = find(["$", "$"], from: i + 2, sameLine: false) { emit(end, 2); continue }
                } else if i + 1 < chars.count, !chars[i + 1].isWhitespace, chars[i + 1] != "\n",
                          let end = find(["$"], from: i + 1, sameLine: true),
                          end > i + 1, !chars[end - 1].isWhitespace,
                          !(end + 1 < chars.count && chars[end + 1].isNumber) {
                    emit(end, 1); continue
                }
            }
            out.append(c); i += 1
        }
        return out
    }

    // MARK: - Local images

    /// Rewrite `<img src="relative/path.png">` to data: URIs (≤ 15 MB each).
    static func inlineLocalImages(_ html: String, baseDirectory: URL) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<img ([^>]*?)src=\"([^\"]+)\"") else { return html }
        let ns = html as NSString
        var result = ""
        var last = 0
        for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            last = m.range.location + m.range.length
            let whole = ns.substring(with: m.range)
            let src = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: "&amp;", with: "&")
            if src.contains("://") || src.hasPrefix("data:") { result += whole; continue }
            let decoded = src.removingPercentEncoding ?? src
            let url = decoded.hasPrefix("/") ? URL(fileURLWithPath: decoded)
                                             : baseDirectory.appendingPathComponent(decoded)
            // Type and size first: `![](/dev/zero)` or a 4 GB video must not be read.
            let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "pdf"]
            guard imageExtensions.contains(url.pathExtension.lowercased()),
                  let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular,
                  let size = attributes[.size] as? NSNumber, size.intValue <= 15_000_000,
                  let data = try? Data(contentsOf: url) else { result += whole; continue }
            let mime: String
            switch url.pathExtension.lowercased() {
            case "png": mime = "image/png"
            case "jpg", "jpeg": mime = "image/jpeg"
            case "gif": mime = "image/gif"
            case "svg": mime = "image/svg+xml"
            case "webp": mime = "image/webp"
            case "heic": mime = "image/heic"
            case "pdf": mime = "application/pdf"
            default: result += whole; continue
            }
            result += "<img \(ns.substring(with: m.range(at: 1)))src=\"data:\(mime);base64,\(data.base64EncodedString())\""
        }
        result += ns.substring(from: last)
        return result
    }

    // MARK: - Inline

    /// Render inline-level markdown: code, bold, italic, links, images.
    /// The function operates on a single logical paragraph (newlines
    /// already collapsed to spaces by the caller).
    private static func renderInline(_ input: any StringProtocol) -> String {
        let raw = String(input)
        var out = ""
        var i = raw.startIndex

        while i < raw.endIndex {
            let c = raw[i]

            // Inline code: `…`
            if c == "`" {
                if let end = raw.range(of: "`", range: raw.index(after: i)..<raw.endIndex) {
                    let inner = raw[raw.index(after: i)..<end.lowerBound]
                    out += "<code>\(escapeHTML(String(inner)))</code>"
                    i = raw.index(after: end.lowerBound)
                    continue
                }
            }

            // Image: ![alt](url)
            if c == "!", raw.index(after: i) < raw.endIndex, raw[raw.index(after: i)] == "[" {
                if let img = parseLink(raw, startingAt: raw.index(after: i)) {
                    out += "<img alt=\"\(escapeAttribute(img.text))\" src=\"\(escapeAttribute(img.url))\">"
                    i = img.endIndex
                    continue
                }
            }

            // Link: [text](url)
            if c == "[" {
                if let link = parseLink(raw, startingAt: i) {
                    out += "<a href=\"\(escapeAttribute(link.url))\">\(renderInline(link.text))</a>"
                    i = link.endIndex
                    continue
                }
            }

            // Bold: **…** or __…__
            if c == "*", let next = raw.index(i, offsetBy: 1, limitedBy: raw.endIndex), next < raw.endIndex, raw[next] == "*" {
                let start = raw.index(i, offsetBy: 2)
                if let end = raw.range(of: "**", range: start..<raw.endIndex) {
                    out += "<strong>\(renderInline(raw[start..<end.lowerBound]))</strong>"
                    i = raw.index(end.lowerBound, offsetBy: 2)
                    continue
                }
            }

            // Italic: *…* (avoiding ** already handled above)
            if c == "*" {
                let start = raw.index(after: i)
                if start < raw.endIndex, raw[start] != "*" {
                    if let end = raw.range(of: "*", range: start..<raw.endIndex) {
                        out += "<em>\(renderInline(raw[start..<end.lowerBound]))</em>"
                        i = raw.index(after: end.lowerBound)
                        continue
                    }
                }
            }

            // Escape HTML-sensitive characters.
            switch c {
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            default: out.append(c)
            }
            i = raw.index(after: i)
        }

        return out
    }

    // MARK: - Block helpers

    /// Result of detecting a fenced code block opening.
    private struct FenceMatch { let language: String }

    private static func matchFence(_ line: String) -> FenceMatch? {
        let trimmed = line.drop(while: { $0 == " " })
        if trimmed.hasPrefix("```") {
            return FenceMatch(language: String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces))
        }
        if trimmed.hasPrefix("~~~") {
            return FenceMatch(language: String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private static func atxHeadingLevel(_ s: any StringProtocol) -> Int? {
        var count = 0
        for ch in s {
            if ch == "#" { count += 1; if count > 6 { return nil } }
            else { break }
        }
        if count >= 1, count <= 6 {
            let after = s.dropFirst(count)
            if after.first == " " || after.isEmpty { return count }
        }
        return nil
    }

    private static func isUnorderedListItem(_ line: String) -> Bool {
        let trimmed = line.drop(while: { $0 == " " })
        guard let first = trimmed.first, first == "-" || first == "*" || first == "+" else { return false }
        let after = trimmed.dropFirst()
        return after.first == " "
    }

    private static func stripListMarker(_ line: String) -> String {
        var s = line.drop(while: { $0 == " " })
        if !s.isEmpty { s.removeFirst() }
        return String(s.drop(while: { $0 == " " }))
    }

    private static func isOrderedListItem(_ line: String) -> Bool {
        let trimmed = line.drop(while: { $0 == " " })
        var digits = 0
        for ch in trimmed {
            if ch.isNumber { digits += 1 } else { break }
            if digits > 9 { return false }
        }
        guard digits >= 1 else { return false }
        let after = trimmed.dropFirst(digits)
        guard let dot = after.first, dot == "." || dot == ")" else { return false }
        return after.dropFirst().first == " "
    }

    private static func stripOrderedMarker(_ line: String) -> String {
        var s = line.drop(while: { $0 == " " })
        while let first = s.first, first.isNumber { s = s.dropFirst() }
        if !s.isEmpty { s = s.dropFirst() } // dot/paren
        return String(s.drop(while: { $0 == " " }))
    }

    // MARK: - Link parsing

    /// Result of parsing `[text](url)`: text, url and the end index.
    private struct LinkParse { let text: String; let url: String; let endIndex: String.Index }

    private static func parseLink(_ raw: String, startingAt i: String.Index) -> LinkParse? {
        guard raw[i] == "[" else { return nil }
        var depth = 1
        var textEnd = raw.index(after: i)
        while textEnd < raw.endIndex {
            let c = raw[textEnd]
            if c == "[" { depth += 1 }
            else if c == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            textEnd = raw.index(after: textEnd)
        }
        guard textEnd < raw.endIndex, raw[textEnd] == "]" else { return nil }
        let parenStart = raw.index(after: textEnd)
        guard parenStart < raw.endIndex, raw[parenStart] == "(" else { return nil }
        var parenEnd = raw.index(after: parenStart)
        while parenEnd < raw.endIndex, raw[parenEnd] != ")" {
            parenEnd = raw.index(after: parenEnd)
        }
        guard parenEnd < raw.endIndex else { return nil }
        let text = String(raw[raw.index(after: i)..<textEnd])
        let url = String(raw[raw.index(after: parenStart)..<parenEnd])
        return LinkParse(text: text, url: url, endIndex: raw.index(after: parenEnd))
    }

    // MARK: - Escaping

    private static func escapeHTML(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(c)
            }
        }
        return out
    }

    private static func escapeAttribute(_ s: String) -> String {
        escapeHTML(s).replacingOccurrences(of: "\n", with: " ")
    }

    // MARK: - Style

    private static func stylesheet(darkMode: Bool) -> String {
        let bg = darkMode ? "#1E1E1E" : "#FFFFFF"
        let fg = darkMode ? "#E0E0E0" : "#1F1F1F"
        let subtle = darkMode ? "#999" : "#666"
        let codeBg = darkMode ? "#2A2A2A" : "#F4F4F4"
        let codeFg = darkMode ? "#F4F4F4" : "#1F1F1F"
        let border = darkMode ? "#3A3A3A" : "#E0E0E0"
        let link = darkMode ? "#62A0FF" : "#0066CC"
        return """
        body {
            margin: 0;
            padding: 24px;
            font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif, "Apple Color Emoji", "Segoe UI Emoji", "Noto Color Emoji";
            font-size: 14px;
            line-height: 1.6;
            background: \(bg);
            color: \(fg);
        }
        h1, h2, h3, h4, h5, h6 { margin-top: 1.4em; margin-bottom: 0.5em; line-height: 1.25; }
        h1 { font-size: 2em; border-bottom: 1px solid \(border); padding-bottom: 0.3em; }
        h2 { font-size: 1.5em; border-bottom: 1px solid \(border); padding-bottom: 0.3em; }
        p { margin: 0.6em 0; }
        a { color: \(link); text-decoration: none; }
        a:hover { text-decoration: underline; }
        code {
            font-family: "SF Mono", Menlo, Monaco, monospace;
            font-size: 0.9em;
            background: \(codeBg);
            color: \(codeFg);
            padding: 0.15em 0.35em;
            border-radius: 3px;
        }
        pre {
            background: \(codeBg);
            padding: 12px 14px;
            border-radius: 6px;
            overflow-x: auto;
        }
        pre code { background: none; padding: 0; }
        blockquote {
            border-left: 3px solid \(border);
            padding-left: 12px;
            margin: 0.8em 0;
            color: \(subtle);
        }
        ul, ol { padding-left: 1.6em; }
        li { margin: 0.2em 0; }
        hr { border: 0; border-top: 1px solid \(border); margin: 1.6em 0; }
        img { max-width: 100%; }
        """
    }
}
