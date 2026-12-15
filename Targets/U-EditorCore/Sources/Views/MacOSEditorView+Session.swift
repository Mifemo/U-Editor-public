import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Session restore, Go to Line and the snapshot of the editor handed to the chat.
extension MacOSEditorView {
    /// Navigate ▸ Go to Line (⌘L): a small floating field (see `GoToLineView`).
    func goToLine() {
        guard hasOpenDocument else { return }
        showGoToLine = true
    }

    /// What the chat may attach automatically: selection, open file (unsaved buffer included) and project folder.
    func editorContextSnapshot() -> EditorContextSnapshot {
        let selection = selectedText.isEmpty ? nil : String(selectedText.prefix(30_000))
        var lines: ClosedRange<Int>?
        if let selection {
            let start = cursorLine + 1
            lines = start...(start + selection.filter { $0 == "\n" }.count)
        }
        return EditorContextSnapshot(
            currentFile: selectedFile.map { URL(fileURLWithPath: $0) },
            selectedText: selection,
            projectRoot: currentProjectPath.isEmpty ? nil : URL(fileURLWithPath: currentProjectPath),
            openFiles: tabItems.filter { !Self.isUntitled($0.filePath) }.map { URL(fileURLWithPath: $0.filePath) },
            currentFileContent: selectedFile == nil ? nil : editorContent,
            currentLanguage: editorLanguageId,
            selectedLineRange: lines
        )
    }

    /// Writes the current project folder, open tabs and active tab to the `SessionStore`.
    /// Skipped while a restore is running so the half-restored state does not overwrite the saved session.
    func saveSession() {
        guard ownsSession, !isRestoringSession else { return }
        SessionStore.save(EditorSession(
            projectPath: isProjectOpen && !currentProjectPath.isEmpty ? currentProjectPath : nil,
            openFiles: tabItems.map(\.filePath).filter { !Self.isUntitled($0) },
            activeFile: tabItems.first(where: { $0.id == activeTabId && !Self.isUntitled($0.filePath) })?.filePath
        ))
    }

    /// Reopens the project and tabs of the previous run when "Restore tabs on launch" is on (Settings > General).
    /// Files that were deleted in the meantime are skipped; only the active file's content is loaded eagerly.
    func restoreSessionIfEnabled() {
        guard UserDefaults.standard.bool(forKey: "restoreTabsOnLaunch"),
              !isProjectOpen, tabItems.isEmpty,
              let saved = SessionStore.load() else { return }
        let session = SessionStore.pruned(saved)
        guard session.projectPath != nil || !session.openFiles.isEmpty else { return }

        isRestoringSession = true
        if let project = session.projectPath {
            currentProjectPath = project
            loadProjectFromPath(project)
        }
        Task {
            await MainActor.run {
                for path in session.openFiles { addTabForFile(path) }
            }
            // Without a saved active file the last tab is shown (an empty editor under a file tab would be confusing).
            if let active = session.activeFile ?? session.openFiles.last {
                await loadFileAsync(at: active)
            }
            await MainActor.run { isRestoringSession = false }
            await MainActor.run { saveSession() }
        }
    }
}

#endif
