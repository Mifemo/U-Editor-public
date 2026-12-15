import Foundation
#if os(macOS)
import AppKit

extension SyntaxTextView {
    /// Pasting an image into Markdown, LaTeX or HTML: the image is saved as PNG to `assets/` next to the document
    /// and a link to it is inserted. Returns false when the pasteboard holds text (or the document is untitled).
    func pasteImageIfPossible() -> Bool {
        let pasteboard = NSPasteboard.general
        guard pasteboard.string(forType: .string) == nil,
              let markup = ImageMarkup(languageId: languageId) else { return false }
        guard let image = NSImage(pasteboard: pasteboard),
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        guard let documentPath else {
            NSSound.beep()
            let alert = NSAlert()
            alert.messageText = "Save the document first"
            alert.informativeText = "Pasted images are stored in an “assets” folder next to the document."
            alert.runModal()
            return true
        }
        let folder = URL(fileURLWithPath: documentPath).deletingLastPathComponent().appendingPathComponent("assets")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = Self.pastedImageName(existing: (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            try png.write(to: folder.appendingPathComponent(name), options: .atomic)
            let snippet = markup.reference(to: "assets/" + name)
            let selection = selectedRange()
            replace(selection, with: snippet,
                    select: NSRange(location: selection.location + (snippet as NSString).length, length: 0))
        } catch {
            NSSound.beep()
        }
        return true
    }

    /// "image-1.png", "image-2.png", … (the first name not in `existing`).
    static func pastedImageName(existing: [String]) -> String {
        let taken = Set(existing.map { $0.lowercased() })
        var index = 1
        while taken.contains("image-\(index).png") { index += 1 }
        return "image-\(index).png"
    }

    /// How an image is referenced in the current document format.
    enum ImageMarkup {
        case markdown, latex, html

        init?(languageId: String?) {
            switch languageId?.lowercased() ?? "" {
            case "markdown", "md", "mdown", "mkd": self = .markdown
            case "latex", "tex": self = .latex
            case "html", "htm": self = .html
            default: return nil
            }
        }

        func reference(to path: String) -> String {
            switch self {
            case .markdown: return "![](\(path))"
            case .latex: return "\\includegraphics[width=\\linewidth]{\(path)}"
            case .html: return "<img src=\"\(path)\" alt=\"\">"
            }
        }
    }
}
#endif
