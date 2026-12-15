import Foundation

/// The preview shows `[[Note]]`, `[[Note#Heading]]` and `[[Note|text]]` as links with the `ueditor-note:` scheme; the
/// preview opens them in the editor like ⌘-click does.
enum WikiLinkPreview {
    static let scheme = "ueditor-note"

    /// Markdown with every wiki-link (not in code, not an `![[embed]]`) replaced by a Markdown link.
    static func transform(_ markdown: String) -> String {
        let links = NoteLinks.wikiLinks(in: markdown)
        guard !links.isEmpty else { return markdown }
        var result = markdown as NSString
        for link in links.reversed() {
            let text = (link.alias ?? link.target).replacingOccurrences(of: "]", with: "\\]")
            result = result.replacingCharacters(in: link.range, with: "[\(text)](\(url(for: link)))") as NSString
        }
        return result as String
    }

    static func url(for link: NoteLinks.WikiLink) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "()#?")
        let target = link.target.addingPercentEncoding(withAllowedCharacters: allowed) ?? link.target
        let heading = link.heading.map { "#" + ($0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0) } ?? ""
        return "\(scheme):\(target)\(heading)"
    }

    /// Target and heading of a clicked `ueditor-note:` URL.
    static func parse(_ url: URL) -> (target: String, heading: String?)? {
        guard url.scheme == scheme else { return nil }
        let raw = url.absoluteString.dropFirst(scheme.count + 1)
        let parts = raw.split(separator: "#", maxSplits: 1).map(String.init)
        guard let first = parts.first, let target = first.removingPercentEncoding, !target.isEmpty else { return nil }
        return (target, parts.count > 1 ? parts[1].removingPercentEncoding : nil)
    }
}
