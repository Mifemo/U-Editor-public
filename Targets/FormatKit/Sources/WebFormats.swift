import Foundation

/// A small HTML to Markdown / plain text converter (no DOM; scans tags).
public enum HTMLText {
    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "copy": "©", "reg": "®",
        "hellip": "…", "mdash": "—", "ndash": "–", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "euro": "€", "bull": "•", "middot": "·", "trade": "™", "laquo": "«", "raquo": "»",
    ]

    public static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let tail = rest[rest.index(after: amp)...]
            if let semi = tail.prefix(10).firstIndex(of: ";") {
                let name = String(tail[..<semi])
                var replacement: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    replacement = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    replacement = UInt32(name.dropFirst()).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else {
                    replacement = entities[name]
                }
                if let replacement {
                    out += replacement
                    rest = tail[tail.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = tail
        }
        return out + rest
    }

    /// Converts HTML. `markdown: false` keeps only the text and line structure.
    public static func convert(_ html: String, markdown: Bool) -> String {
        let chars = Array(html)
        var out = ""
        var i = 0
        var skip: String?
        var inPre = false
        var lists: [(ordered: Bool, n: Int)] = []
        var links: [String?] = []

        func block() {
            while out.hasSuffix(" ") { out.removeLast() }
            if out.isEmpty || out.hasSuffix("\n\n") { return }
            out += out.hasSuffix("\n") ? "\n" : "\n\n"
        }
        func mark(_ s: String) { if markdown { out += s } }

        while i < chars.count {
            if chars[i] != "<" {
                var j = i
                while j < chars.count, chars[j] != "<" { j += 1 }
                if skip == nil {
                    let raw = decodeEntities(String(chars[i..<j]))
                    if inPre { out += raw } else {
                        var collapsed = ""
                        var lastSpace = out.isEmpty || out.hasSuffix(" ") || out.hasSuffix("\n")
                        for ch in raw {
                            if ch.isWhitespace {
                                if !lastSpace { collapsed.append(" "); lastSpace = true }
                            } else { collapsed.append(ch); lastSpace = false }
                        }
                        out += collapsed
                    }
                }
                i = j
                continue
            }
            if i + 3 < chars.count, chars[i + 1] == "!", chars[i + 2] == "-", chars[i + 3] == "-" {
                var j = i + 4
                while j + 2 < chars.count, !(chars[j] == "-" && chars[j + 1] == "-" && chars[j + 2] == ">") { j += 1 }
                i = min(chars.count, j + 3)
                continue
            }
            var j = i + 1
            var quote: Character?
            while j < chars.count {
                let ch = chars[j]
                if let q = quote { if ch == q { quote = nil } } else if ch == "\"" || ch == "'" { quote = ch } else if ch == ">" { break }
                j += 1
            }
            let inner = String(chars[(i + 1)..<min(j, chars.count)])
            i = min(chars.count, j + 1)
            let closing = inner.hasPrefix("/")
            let body = closing ? String(inner.dropFirst()) : inner
            let name = String(body.prefix { $0.isLetter || $0.isNumber }).lowercased()
            if name.isEmpty { continue }
            if let s = skip {
                if closing && name == s { skip = nil }
                continue
            }
            func attr(_ key: String) -> String? {
                guard let r = body.range(of: key + "=", options: .caseInsensitive) else { return nil }
                let after = body[r.upperBound...]
                if let q = after.first, q == "\"" || q == "'" {
                    return decodeEntities(String(after.dropFirst().prefix { $0 != q }))
                }
                return decodeEntities(String(after.prefix { !$0.isWhitespace && $0 != "/" }))
            }
            switch name {
            case "script", "style", "noscript", "template", "head":
                if !closing { skip = name }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                block()
                if !closing, markdown, let level = Int(String(name.last!)) { out += String(repeating: "#", count: level) + " " }
            case "p", "div", "section", "article", "header", "footer", "nav", "main", "table", "tr", "blockquote", "figure", "aside":
                block()
                if name == "blockquote", !closing { mark("> ") }
            case "br":
                while out.hasSuffix(" ") { out.removeLast() }
                out += "\n"
            case "hr":
                block()
                mark("---")
                block()
            case "ul", "ol":
                if closing { if !lists.isEmpty { lists.removeLast() }; if lists.isEmpty { block() } }
                else { if lists.isEmpty { block() }; lists.append((name == "ol", 0)) }
            case "li":
                if !closing {
                    while out.hasSuffix(" ") { out.removeLast() }
                    if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                    let indent = String(repeating: "  ", count: max(0, lists.count - 1))
                    if lists.isEmpty { out += indent + "- " } else {
                        lists[lists.count - 1].n += 1
                        out += indent + (lists[lists.count - 1].ordered ? "\(lists[lists.count - 1].n). " : "- ")
                    }
                }
            case "td", "th":
                if closing { out += " | " }
            case "strong", "b": mark("**")
            case "em", "i": mark("*")
            case "code": if !inPre { mark("`") }
            case "pre":
                block()
                inPre = !closing
                if closing {
                    while out.hasSuffix("\n") { out.removeLast() }
                    out += "\n"
                    mark("```")
                    block()
                } else {
                    mark("```\n")
                }
            case "a":
                if closing {
                    if let href = links.popLast() ?? nil, markdown, !href.isEmpty { out += "](\(href))" }
                } else {
                    let href = attr("href")
                    links.append(markdown ? href : nil)
                    if markdown, href != nil { out += "[" }
                }
            case "img":
                if markdown, let src = attr("src") { out += "![\(attr("alt") ?? "")](\(src))" }
            default: break
            }
        }
        var result = out
        while result.contains("\n\n\n") { result = result.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return result.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }
}

/// HTML pages as Markdown.
public struct HTMLFormat: DocumentFormat {
    public init() {}
    public var id: String { "html" }
    public var name: String { "HTML" }
    public var extensions: [String] { ["html", "htm", "xhtml"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func sniff(_ data: Data) -> Bool {
        let head = decodeText(data.prefix(200)).lowercased()
        return head.contains("<!doctype html") || head.contains("<html")
    }

    public func read(_ data: Data) throws -> FormatDocument {
        .markdown(HTMLText.convert(decodeText(data), markdown: true))
    }
}

/// MHTML web archives (.mht): the HTML part of the MIME container.
public struct MHTMLFormat: DocumentFormat {
    public init() {}
    public var id: String { "mhtml" }
    public var name: String { "MHTML Web Archive" }
    public var extensions: [String] { ["mhtml", "mht"] }
    public var capabilities: FormatCapabilities { [.view, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        let entity = MIME.parse(decodeText(data))
        guard let html = entity.text(ofType: "text/html") else { throw FormatError.parse("No HTML part found") }
        return .markdown(HTMLText.convert(html, markdown: true))
    }
}

/// Safari .webarchive (a plist with the main resource).
public struct WebArchiveFormat: DocumentFormat {
    public init() {}
    public var id: String { "webarchive" }
    public var name: String { "Web Archive" }
    public var extensions: [String] { ["webarchive"] }
    public var capabilities: FormatCapabilities { [.view, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        guard let root = try PlistFormat.object(from: data) as? [String: Any],
              let main = root["WebMainResource"] as? [String: Any],
              let bytes = main["WebResourceData"] as? Data else { throw FormatError.parse("No main resource in web archive") }
        return .markdown(HTMLText.convert(decodeText(bytes), markdown: true))
    }
}

/// Jupyter notebooks as Markdown (cells, code fences, text outputs).
public struct JupyterFormat: DocumentFormat {
    public init() {}
    public var id: String { "ipynb" }
    public var name: String { "Jupyter Notebook" }
    public var extensions: [String] { ["ipynb"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    private func member(_ v: JSONItem?, _ key: String) -> JSONItem? {
        if case .object(let m)? = v { return m.first { $0.key == key }?.value }
        return nil
    }

    private func text(_ v: JSONItem?) -> String {
        switch v {
        case .string(let s)?: return s
        case .array(let items)?: return items.map { item -> String in if case .string(let s) = item { return s } else { return "" } }.joined()
        default: return ""
        }
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let root = try JSONParser.parse(decodeText(data))
        guard case .array(let cells)? = member(root, "cells") else { throw FormatError.parse("Not a notebook: no cells") }
        let meta = member(root, "metadata")
        var language = text(member(member(meta, "language_info"), "name"))
        if language.isEmpty { language = text(member(member(meta, "kernelspec"), "language")) }
        var blocks: [String] = []
        for cell in cells {
            let source = text(member(cell, "source")).trimmingCharacters(in: .newlines)
            switch text(member(cell, "cell_type")) {
            case "markdown": blocks.append(source)
            case "code":
                blocks.append("```\(language)\n\(source)\n```")
                if case .array(let outputs)? = member(cell, "outputs") {
                    for o in outputs {
                        var out = text(member(o, "text"))
                        if out.isEmpty { out = text(member(member(o, "data"), "text/plain")) }
                        if out.isEmpty, let ename = member(o, "ename") { out = text(ename) + ": " + text(member(o, "evalue")) }
                        out = out.trimmingCharacters(in: .newlines)
                        if !out.isEmpty { blocks.append("```text\n\(out)\n```") }
                    }
                }
            default: if !source.isEmpty { blocks.append(source) }
            }
        }
        return .markdown(blocks.joined(separator: "\n\n") + "\n")
    }
}
