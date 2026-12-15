import SwiftUI
#if os(macOS)
import AppKit

/// File ▸ File History… and Merge Editor…: Git history + Local History timeline, and the 3-way merge editor.
extension MacOSEditorView {
    func showFileHistory() {
        guard let file = selectedFile, !Self.isUntitled(file), FileManager.default.fileExists(atPath: file) else {
            Alerts.showError("This document has no history yet.",
                             message: "Save it first. Git commits and saved versions then appear in File History.",
                             in: windowReference.window)
            return
        }
        fileHistoryPath = file
    }

    func showMergeEditor() {
        guard hasOpenDocument, !isViewerDocument, let merge = ThreeWayMerge(text: editorContent) else {
            Alerts.showError("This document has no merge conflicts.", in: windowReference.window)
            return
        }
        threeWayMerge = merge
    }
}
#endif
