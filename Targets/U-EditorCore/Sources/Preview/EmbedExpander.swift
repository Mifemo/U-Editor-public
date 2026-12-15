import Foundation
import MarkdownCore

/// Expands Obsidian-style embeds — `![[path]]` or `![[path|label]]` — so one file can be shown inside another in
/// the preview (ported from Xcode-Markdown). Images become image markup, Markdown/text files are inlined, LaTeX and
/// HTML files are converted, other files become code blocks. Paths are relative to the host document's folder;
/// anything that cannot be read stays as written.
enum EmbedExpander {
    /// The format of the document that contains the embed.
    enum Host {
        case markdown, latex, html
    }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "svg", "webp", "heic", "tiff", "bmp", "pdf"]

    private static let regex = try? NSRegularExpression(pattern: #"!\[\[([^\]\|]+?)(?:\|([^\]]*))?\]\]"#)

    /// Embedded text files larger than this are left as written.
    static let maximumFileSize = 2_000_000

    /// Expands every embed in `text` (not inside code blocks or inline code). `depth` stops include cycles (embedded
    /// files may embed others). Embeds can only read files below `allowedRoot` (default: the enclosing git
    /// repository, else the document's folder) and never from hidden folders such as `.ssh`.
    static func expand(_ text: String, baseDirectory: URL?, host: Host = .markdown, depth: Int = 0,
                       allowedRoot: URL? = nil) -> String {
        guard depth < 4, text.contains("![["), let regex else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let root = allowedRoot ?? baseDirectory.map(defaultRoot(for:))
        let code = codeRanges(in: ns)

        var result = ""
        var cursor = 0
        for match in matches {
            if code.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) { continue }
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let path = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let labelRange = match.range(at: 2)
            let label = labelRange.location != NSNotFound ? ns.substring(with: labelRange) : nil
            result += replacement(path: path, label: label, host: host, baseDirectory: baseDirectory, depth: depth,
                                  allowedRoot: root)
            cursor = NSMaxRange(match.range)
        }
        result += ns.substring(from: cursor)
        return result
    }

    /// The enclosing git repository of `folder`, else `folder` itself.
    static func defaultRoot(for folder: URL) -> URL {
        var candidate = folder.standardizedFileURL
        while candidate.path != "/" {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent(".git").path) { return candidate }
            candidate.deleteLastPathComponent()
        }
        return folder.standardizedFileURL
    }

    /// Whether `url` may be embedded: inside `root` (after resolving symlinks and "..") and not in a hidden folder.
    static func isAllowed(_ url: URL, root: URL?) -> Bool {
        guard let root else { return false }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        guard resolved == rootPath || resolved.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else { return false }
        let relative = resolved.dropFirst(rootPath.count)
        return !relative.split(separator: "/").contains { $0.hasPrefix(".") }
    }

    /// Reads a regular, small, non-binary text file.
    static func readText(_ url: URL) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.intValue <= maximumFileSize,
              let data = try? Data(contentsOf: url) else { return nil }
        if data.prefix(8192).contains(0) { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Fenced code blocks and inline code spans of Markdown text (embeds there are shown as written).
    static func codeRanges(in text: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var fenceStart: Int?
        var fenceMarker = ""
        var location = 0
        while location < text.length {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            let content = text.substring(with: line)
            let trimmed = content.trimmingCharacters(in: .whitespaces)
            if let start = fenceStart {
                if trimmed.hasPrefix(fenceMarker) {
                    ranges.append(NSRange(location: start, length: NSMaxRange(line) - start))
                    fenceStart = nil
                }
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fenceStart = line.location
                fenceMarker = String(trimmed.prefix(3))
            } else if content.contains("`") {
                // Inline code: pairs of backticks on the line.
                var open: Int?
                for (offset, unit) in content.utf16.enumerated() where unit == 96 {
                    if let start = open {
                        ranges.append(NSRange(location: line.location + start, length: offset - start + 1))
                        open = nil
                    } else {
                        open = offset
                    }
                }
            }
            location = NSMaxRange(line)
        }
        if let start = fenceStart { ranges.append(NSRange(location: start, length: text.length - start)) }
        return ranges
    }

    private static func replacement(path: String, label: String?, host: Host, baseDirectory: URL?, depth: Int,
                                    allowedRoot: URL?) -> String {
        let literal = "![[\(path)\(label.map { "|\($0)" } ?? "")]]"
        guard let baseDirectory else { return literal }
        let fileURL = path.hasPrefix("/") ? URL(fileURLWithPath: path) : baseDirectory.appendingPathComponent(path)
        let ext = fileURL.pathExtension.lowercased()
        let name = label ?? fileURL.lastPathComponent

        if imageExtensions.contains(ext) {
            switch host {
            case .latex: return "\\includegraphics{\(path)}"
            case .html: return "<img src=\"\(escapeAttribute(path))\" alt=\"\(escapeAttribute(name))\">"
            case .markdown: return "![\(name)](\(path.replacingOccurrences(of: " ", with: "%20")))"
            }
        }

        guard isAllowed(fileURL, root: allowedRoot), let raw = readText(fileURL) else {
            return literal
        }
        let inner = expand(raw, baseDirectory: fileURL.deletingLastPathComponent(), host: host, depth: depth + 1,
                           allowedRoot: allowedRoot)

        switch host {
        case .latex:
            switch ext {
            case "tex", "latex": return inner
            case "md", "markdown", "txt", "": return LaTeXExporter().export(markdown: inner)
            case "html", "htm": return LaTeXExporter().export(markdown: HTMLParser().convertToMarkdown(inner))
            default: return "\\begin{verbatim}\n\(inner)\n\\end{verbatim}"
            }
        case .html:
            switch ext {
            case "html", "htm": return inner
            case "md", "markdown", "txt", "": return HTMLRenderer(theme: .light).renderBody(markdown: inner)
            case "tex", "latex": return HTMLRenderer(theme: .light).renderBody(latex: inner)
            default: return "<pre>\(escapeHTML(inner))</pre>"
            }
        case .markdown:
            switch ext {
            case "md", "markdown", "txt", "": return inner
            case "tex", "latex": return LaTeXParser().convertToMarkdown(inner)
            case "html", "htm": return inner
            default: return PreviewRenderer.codeListing(inner, language: ext)
            }
        }
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttribute(_ text: String) -> String {
        escapeHTML(text).replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// `target` relative to the folder `baseDirectory` (with `..` where needed), for portable references.
    static func relativePath(from baseDirectory: URL, to target: URL) -> String {
        let base = baseDirectory.standardizedFileURL.pathComponents
        let destination = target.standardizedFileURL.pathComponents
        var index = 0
        while index < base.count, index < destination.count, base[index] == destination[index] { index += 1 }
        let components = Array(repeating: "..", count: max(0, base.count - index)) + Array(destination[index...])
        return components.isEmpty ? target.lastPathComponent : components.joined(separator: "/")
    }

    /// The embed text for `target` in the document `host` (File tree ▸ Copy Reference, Insert Reference).
    static func reference(to target: URL, fromDocument host: URL?) -> String {
        let relative = host.map { relativePath(from: $0.deletingLastPathComponent(), to: target) } ?? target.path
        return "![[\(relative)]]"
    }
}
