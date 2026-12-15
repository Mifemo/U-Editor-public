import SwiftUI
#if os(macOS)
import AppKit

/// Unsaved work when the window closes or the app quits (`UnsavedChangesRegistry`).
extension MacOSEditorView {
    /// Titles of the documents of this window with unsaved changes (the active one and stashed tabs).
    var unsavedDocumentTitles: [String] {
        var titles: [String] = []
        if hasOpenDocument, !isSaved, !isViewerDocument, !(selectedFile == nil && editorContent.isEmpty) {
            titles.append(documentTitle)
        }
        for (path, text) in tabBuffers.sorted(by: { $0.key < $1.key }) {
            if Self.isUntitled(path) && text.isEmpty { continue }
            titles.append(tabItems.first { $0.filePath == path }?.title ?? (path as NSString).lastPathComponent)
        }
        return titles
    }

    /// Registers this window with the registry (called on appear).
    func registerUnsavedChangesHandle() {
        UnsavedChangesRegistry.shared.register(windowReference, handle: EditorWindowHandle(
            reference: windowReference,
            unsavedDocuments: { unsavedDocumentTitles },
            saveAll: { saveAllForClosing() },
            shutDown: { shutDownWindowWork() }))
    }

    /// Saves every document of this window that has a file, synchronously (the window is about to close). Returns
    /// false when a save failed or an untitled document remains; the first untitled document is then shown with a
    /// save panel.
    func saveAllForClosing() -> Bool {
        guard saveNamedDocuments() else { return false }
        // Untitled documents need a name: show the first one with a save panel and keep the window open.
        if hasOpenDocument, selectedFile == nil, !isSaved, !editorContent.isEmpty {
            saveCurrentFileAs()
            return false
        }
        if let (path, _) = tabBuffers.first(where: { Self.isUntitled($0.key) && !$0.value.isEmpty }),
           let tab = tabItems.first(where: { $0.filePath == path }) {
            handleTabSelection(tab.id)
            saveCurrentFileAs()
            return false
        }
        return true
    }

    /// Writes every document of this window that has a file (synchronously). Returns false when a save failed (the
    /// error is shown). Used before closing and before Build, Run and Debug, which work on the files on disk.
    @discardableResult
    func saveNamedDocuments() -> Bool {
        var failures: [String] = []
        if hasOpenDocument, !isSaved, !isViewerDocument, let selectedFile {
            let text = Self.cleanedForSave(editorContent)
            do {
                try text.write(toFile: selectedFile, atomically: true, encoding: .utf8)
                savedContent = text
                if editorContent != text { editorContent = text }
                isSaved = true
                lastInAppSaveAt = Date()
            } catch {
                failures.append("\((selectedFile as NSString).lastPathComponent): \(error.localizedDescription)")
            }
        }
        for (path, text) in tabBuffers where !Self.isUntitled(path) {
            do {
                try Self.cleanedForSave(text).write(toFile: path, atomically: true, encoding: .utf8)
                tabBuffers.removeValue(forKey: path)
            } catch {
                failures.append("\((path as NSString).lastPathComponent): \(error.localizedDescription)")
            }
        }
        for index in tabItems.indices where !Self.isUntitled(tabItems[index].filePath) {
            let path = tabItems[index].filePath
            tabItems[index].isDirty = tabBuffers[path] != nil || (path == selectedFile && !isSaved)
        }
        if !failures.isEmpty {
            showErrorAlert("Couldn't save " + failures.joined(separator: "; "))
            return false
        }
        return true
    }

    /// Stops the program and the debugger this window runs, and closes its preview window.
    func shutDownWindowWork() {
        if let runner = activeRunner {
            // Synchronously: when the app quits, a task scheduled by stopBuild() would never run.
            runner.terminateImmediately()
            stopBuild()
        }
        if debugController != nil { stopDebugging() }
        detachedPreview?.close()
    }

    /// The dot in the window's close button.
    func updateWindowEditedState() {
        windowReference.window?.isDocumentEdited = !unsavedDocumentTitles.isEmpty
        windowReference.window?.representedURL = windowDocumentURL
    }
}
#endif
