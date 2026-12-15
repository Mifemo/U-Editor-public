import SwiftUI
#if os(macOS)
import AppKit

/// Images, PDFs and documents open in a Quick Look tab (see `FileViewer`).
extension MacOSEditorView {
    /// True when the active document is shown in the viewer instead of the editor.
    var isViewerDocument: Bool {
        guard let selectedFile else { return false }
        return FileViewer.isViewerFile(selectedFile) && !forcedTextPaths.contains(selectedFile)
    }

    /// Whether `path` opens in the viewer (unless the user chose "Open as Text").
    func opensInViewer(_ path: String) -> Bool {
        FileViewer.isViewerFile(path) && !forcedTextPaths.contains(path)
    }

    /// Shows `path` in a viewer tab (nothing is read as text, nothing can be saved).
    func openViewer(_ path: String) {
        guard confirmDiscardUnsavedChanges(opening: path) else { return }
        stopWatchingActiveFile()
        Task { await lspBridge.closeCurrentFile() }
        selectedFile = path
        if !isProjectOpen { currentProjectPath = (path as NSString).deletingLastPathComponent }
        savedContent = ""
        editorContent = ""
        isSaved = true
        editorLanguageId = nil
        diffMarkers = [:]
        addTabForFile(path)
        updateActiveTabStatus()
        noteOpenedFile(path)
    }

    /// "Edit as Markdown": converts the viewed document into a new untitled Markdown document.
    func editViewerFileAsMarkdown(_ path: String) {
        do {
            let markdown = try DocumentImporter.markdown(from: URL(fileURLWithPath: path))
            let base = NewFileTemplate.template(id: "blank-md") ?? NewFileTemplate.default
            createNewDocument(template: NewFileTemplate(id: base.id, title: base.title, subtitle: base.subtitle,
                                                        fileExtension: "md", symbol: base.symbol,
                                                        category: base.category, contents: markdown))
        } catch {
            consoleOutput.append("❌ Could not convert \((path as NSString).lastPathComponent): \(error.localizedDescription)")
        }
    }

    /// "Open as Text": shows the source of e.g. an RTF file in the editor.
    func openViewerFileAsText(_ path: String) {
        forcedTextPaths.insert(path)
        selectedFile = nil
        loadFile(at: path, confirmed: true)
    }
}
#endif
