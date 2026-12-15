import SwiftUI
#if os(macOS)
import AppKit

/// File ▸ Local History… and File ▸ Compare: diffs of the document against the saved file, the clipboard, another
/// file or an earlier version.
extension MacOSEditorView {
    /// The saved file of the active document (nil for untitled documents).
    private var savedPath: String? {
        guard let selectedFile, !Self.isUntitled(selectedFile), FileManager.default.fileExists(atPath: selectedFile) else {
            return nil
        }
        return selectedFile
    }

    func showLocalHistory() {
        guard let path = savedPath else {
            Alerts.showError("This document has no saved versions yet.",
                             message: "Local History keeps a version every time you save.", in: windowReference.window)
            return
        }
        localHistoryPath = path
    }

    func compareWithSaved() {
        guard let path = savedPath, let saved = try? String(contentsOfFile: path, encoding: .utf8) else {
            Alerts.showError("This document hasn’t been saved yet.", in: windowReference.window)
            return
        }
        diffReview = DiffReview(title: "Changes Since Last Save", subtitle: (path as NSString).abbreviatingWithTildeInPath,
                                diff: LineDiff.fileDiff(old: saved, new: editorContent, path: documentTitle),
                                primaryTitle: "Revert to Saved") {
            postToEditor(.ueReplaceDocument, saved)
        }
    }

    func compareWithClipboard() {
        guard let clipboard = NSPasteboard.general.string(forType: .string) else {
            Alerts.showError("The clipboard has no text.", in: windowReference.window)
            return
        }
        let base = selectedText.isEmpty ? editorContent : selectedText
        diffReview = DiffReview(title: "Compare with Clipboard",
                                subtitle: selectedText.isEmpty ? "Left: document · Right: clipboard"
                                                               : "Left: selection · Right: clipboard",
                                diff: LineDiff.fileDiff(old: base, new: clipboard, path: documentTitle))
    }

    func compareWithFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose a file to compare with “\(documentTitle)”."
        panel.prompt = "Compare"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let other = try? String(contentsOf: url, encoding: .utf8) else {
            Alerts.showError("“\(url.lastPathComponent)” isn’t a text file.", in: windowReference.window)
            return
        }
        diffReview = DiffReview(title: "Compare with \(url.lastPathComponent)",
                                subtitle: "Left: \(documentTitle) · Right: \(url.lastPathComponent)",
                                diff: LineDiff.fileDiff(old: editorContent, new: other, path: url.lastPathComponent))
    }
}
#endif
