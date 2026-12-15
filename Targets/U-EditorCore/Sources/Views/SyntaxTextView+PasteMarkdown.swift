import AppKit
import MarkdownCore

/// Edit ▸ Paste as Markdown: rich text from a browser, Pages, Word or Mail (HTML or RTF on the pasteboard) is
/// converted to Markdown with the HTML importer; plain text is pasted as it is.
extension SyntaxTextView {
    @objc func handlePasteAsMarkdown(_ note: Notification) {
        guard isTarget(of: note) else { return }
        pasteAsMarkdown(nil)
    }

    @objc func pasteAsMarkdown(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        var html = pasteboard.string(forType: .html)
        if html == nil, let rtf = pasteboard.data(forType: .rtf),
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil),
           let data = try? attributed.data(from: NSRange(location: 0, length: attributed.length),
                                           documentAttributes: [.documentType: NSAttributedString.DocumentType.html]) {
            html = String(data: data, encoding: .utf8)
        }
        let markdown: String
        if let html, !html.isEmpty {
            markdown = HTMLParser().convertToMarkdown(html).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let text = pasteboard.string(forType: .string) {
            markdown = text
        } else {
            NSSound.beep()
            return
        }
        let range = selectedRange()
        replace(range, with: markdown, select: NSRange(location: range.location + (markdown as NSString).length, length: 0))
        window?.makeFirstResponder(self)
    }
}
