import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Menu-bar notification routing: every `ue*` notification is mapped to an editor action here.
extension MacOSEditorView {
    /// Subscribes to the menu-bar notifications (`ue*` names from `ChromeNotifications`) once and routes them to the matching actions.
    func registerNotificationObservers() {
        guard notificationObservers.isEmpty else { return }

        let center = WindowScopedCenter(reference: windowReference)
        notificationObservers = [
            center.addObserver(forName: .ueNewFile, object: nil, queue: .main) { _ in createNewDocument() },
            center.addObserver(forName: .ueOpenFile, object: nil, queue: .main) { _ in openFileDialog() },
            center.addObserver(forName: .ueNewFolder, object: nil, queue: .main) { _ in newFolderFromSidebar() },
            center.addObserver(forName: .ueOpenFolder, object: nil, queue: .main) { _ in openFolderDialog() },
            center.addObserver(forName: .ueDuplicateFile, object: nil, queue: .main) { _ in duplicateCurrentFile() },
            center.addObserver(forName: .ueSaveFile, object: nil, queue: .main) { _ in saveCurrentFile() },
            center.addObserver(forName: .ueSaveAll, object: nil, queue: .main) { _ in saveAllFiles() },
            center.addObserver(forName: .ueSaveFileAs, object: nil, queue: .main) { notification in
                    if let url = notification.object as? URL {
                        saveCurrentFile(at: url.path)
                    } else {
                        saveCurrentFileAs()
                    }
            },
            center.addObserver(forName: .ueFind, object: nil, queue: .main) { _ in isFindBarVisible.toggle() },
            center.addObserver(forName: .ueFindNext, object: nil, queue: .main) { _ in findAgain(backwards: false) },
            center.addObserver(forName: .ueFindPrevious, object: nil, queue: .main) { _ in findAgain(backwards: true) },
            center.addObserver(forName: .ueUseSelectionForFind, object: nil, queue: .main) { _ in
                let selection = selectedText.trimmingCharacters(in: .newlines)
                guard !selection.isEmpty else { NSSound.beep(); return }
                searchTerm = selection
                isFindBarVisible = true
            },
            center.addObserver(forName: .ueReplace, object: nil, queue: .main) { _ in isFindBarVisible = true },
            center.addObserver(forName: .ueIncreaseFontSize, object: nil, queue: .main) { _ in editorFontSize = min(editorFontSize + 1, 48) },
            center.addObserver(forName: .ueDecreaseFontSize, object: nil, queue: .main) { _ in editorFontSize = max(editorFontSize - 1, 8) },
            center.addObserver(forName: .ueResetFontSize, object: nil, queue: .main) { _ in editorFontSize = EditorSettings.defaultFontSize },
            center.addObserver(forName: .ueToggleFileTree, object: nil, queue: .main) { _ in store.send(.layout(.toggleLeftPanel)) },
            center.addObserver(forName: .ueToggleConsole, object: nil, queue: .main) { _ in
                // The console lives in Project mode; in Document mode the toggle would change nothing visible.
                if isProjectMode { store.send(.layout(.toggleBottomPanel)) } else { showBottomPanel(.console) }
            },
            center.addObserver(forName: .ueTogglePreview, object: nil, queue: .main) { _ in togglePreview() },
            center.addObserver(forName: .ueToggleChat, object: nil, queue: .main) { _ in showRightPanel(.chat) },
            center.addObserver(forName: .ueSetTheme, object: nil, queue: .main) { notification in
                    // Theme > Light / Dark / Auto switch the app appearance; the editor theme is chosen in Settings.
                    guard let themeId = notification.object as? String else { return }
                    switch themeId {
                    case "light": appearance = AppAppearance.light.rawValue
                    case "dark": appearance = AppAppearance.dark.rawValue
                    case "auto", "system": appearance = AppAppearance.system.rawValue
                    default:
                        if Theme.allThemes.contains(where: { $0.id == themeId }) { editorThemeId = themeId }
                    }
            },
            center.addObserver(forName: .ueExportPDF, object: nil, queue: .main) { _ in exportAsPDF() },
            center.addObserver(forName: .ueExportDocument, object: nil, queue: .main) { notification in
                    let format = exportFormat(from: notification.object as? String ?? "pdf")
                    exportDocument(format: format)
            },
            center.addObserver(forName: .ueShowTextStatistics, object: nil, queue: .main) { _ in showTextStatistics() },
            center.addObserver(forName: .ueShowAsTable, object: nil, queue: .main) { _ in showAsTable() },
            center.addObserver(forName: .ueLaTeXCommand, object: nil, queue: .main) { notification in
                handleLaTeXCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueFormatDocument, object: nil, queue: .main) { _ in formatDocument() },
            center.addObserver(forName: .ueReloadPreview, object: nil, queue: .main) { _ in refreshPreview() },
            center.addObserver(forName: .uePreviewZoomIn, object: nil, queue: .main) { _ in previewZoomScale = min(previewZoomScale + 0.1, 2.0) },
            center.addObserver(forName: .uePreviewZoomOut, object: nil, queue: .main) { _ in previewZoomScale = max(previewZoomScale - 0.1, 0.6) },
            center.addObserver(forName: .uePreviewResetZoom, object: nil, queue: .main) { _ in previewZoomScale = 1.0 },
            center.addObserver(forName: .ueGoToLine, object: nil, queue: .main) { _ in goToLine() },
            center.addObserver(forName: .ueToggleBreakpoint, object: nil, queue: .main) { _ in toggleBreakpoint() },
            center.addObserver(forName: .ueStartDebugging, object: nil, queue: .main) { _ in startDebugging() },
            center.addObserver(forName: .ueStopDebugging, object: nil, queue: .main) { _ in stopDebugging() },
            center.addObserver(forName: .ueDebugContinue, object: nil, queue: .main) { _ in debugStep(.continueRun) },
            center.addObserver(forName: .ueDebugStepOver, object: nil, queue: .main) { _ in debugStep(.over) },
            center.addObserver(forName: .ueDebugStepIn, object: nil, queue: .main) { _ in debugStep(.into) },
            center.addObserver(forName: .ueDebugStepOut, object: nil, queue: .main) { _ in debugStep(.out) },
            center.addObserver(forName: .ueQuickOpen, object: nil, queue: .main) { _ in
                if projectRoot != nil { showQuickOpen = true }
            },
            center.addObserver(forName: .ueSymbolSearch, object: nil, queue: .main) { _ in
                if projectRoot != nil { showSymbolSearch = true }
            },
            center.addObserver(forName: .ueCodeActions, object: nil, queue: .main) { _ in
                Task { await showCodeActions() }
            },
            center.addObserver(forName: .ueCloseTab, object: nil, queue: .main) { _ in closeActiveTab() },
            center.addObserver(forName: .ueRefreshFileTree, object: nil, queue: .main) { _ in reloadFileTree() },
            center.addObserver(forName: .ueBuild, object: nil, queue: .main) { _ in buildProject() },
            center.addObserver(forName: .ueRun, object: nil, queue: .main) { _ in runProject() },
            center.addObserver(forName: .ueStop, object: nil, queue: .main) { _ in stopBuild() },
            center.addObserver(forName: .ueTest, object: nil, queue: .main) { _ in testProject() },
            center.addObserver(forName: .ueOpenURLs, object: nil, queue: .main) { notification in
                if let urls = notification.object as? [URL] { openURLs(urls) }
            },
            center.addObserver(forName: .ueShowStartScreen, object: nil, queue: .main) { _ in
                showStartScreen()
            },
            center.addObserver(forName: .ueNewFromTemplate, object: nil, queue: .main) { _ in showTemplatePicker = true },
            center.addObserver(forName: .ueNewProject, object: nil, queue: .main) { _ in createNewProject() },
            center.addObserver(forName: .ueCloseProject, object: nil, queue: .main) { _ in closeProject() },
            center.addObserver(forName: .ueSetWorkspaceMode, object: nil, queue: .main) { notification in
                if let raw = notification.object as? String, let mode = WorkspaceMode(rawValue: raw) { switchMode(to: mode) }
            },
            center.addObserver(forName: .ueSetEditorLayout, object: nil, queue: .main) { notification in
                if let raw = notification.object as? String, let layout = EditorLayout(rawValue: raw) { setLayout(layout) }
            },
            center.addObserver(forName: .ueToggleFocusMode, object: nil, queue: .main) { _ in toggleFocusMode() },
            center.addObserver(forName: .ueToggleOutline, object: nil, queue: .main) { _ in toggleOutline() },
            center.addObserver(forName: .ueDetachPreview, object: nil, queue: .main) { _ in toggleDetachedPreview() },
            center.addObserver(forName: .ueImportDocument, object: nil, queue: .main) { _ in importDocument() },
            center.addObserver(forName: .uePrint, object: nil, queue: .main) { _ in printPreview() },
            center.addObserver(forName: .ueFindInProject, object: nil, queue: .main) { _ in findInProject() },
            center.addObserver(forName: .ueCommandPalette, object: nil, queue: .main) { _ in showCommandPalette.toggle() },
            center.addObserver(forName: .ueRunConfiguration, object: nil, queue: .main) { _ in showRunConfiguration = true },
            center.addObserver(forName: .ueSplitEditor, object: nil, queue: .main) { notification in
                if let raw = notification.object as? String, let split = EditorSplit(rawValue: raw) {
                    if split == .none { editorSplit = .none } else { toggleSplit(split) }
                }
            },
            center.addObserver(forName: .ueTabCommand, object: nil, queue: .main) { notification in
                if let command = notification.object as? String { runTabCommand(command) }
            },
            center.addObserver(forName: .ueAIAction, object: nil, queue: .main) { notification in
                if let raw = notification.object as? String, let action = EditorAIAction(rawValue: raw) {
                    performAIAction(action)
                }
            },
            center.addObserver(forName: .ueTranslateSelection, object: nil, queue: .main) { _ in translateSelection() },
            center.addObserver(forName: .ueTranscribeAudio, object: nil, queue: .main) { _ in transcribeAudioFile() },
            center.addObserver(forName: .ueShareDocument, object: nil, queue: .main) { _ in shareDocument() },
            center.addObserver(forName: .ueLocalHistory, object: nil, queue: .main) { _ in showLocalHistory() },
            center.addObserver(forName: .ueFileHistory, object: nil, queue: .main) { _ in showFileHistory() },
            center.addObserver(forName: .ueMergeEditor, object: nil, queue: .main) { _ in showMergeEditor() },
            center.addObserver(forName: .ueFindReferences, object: nil, queue: .main) { _ in findReferences() },
            center.addObserver(forName: .ueRunTask, object: nil, queue: .main) { _ in showTaskPalette = true },
            center.addObserver(forName: .ueDockerCommand, object: nil, queue: .main) { notification in
                dockerCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueNicheCommand, object: nil, queue: .main) { notification in
                nicheCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueDataCommand, object: nil, queue: .main) { notification in
                dataCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueDependencyCommand, object: nil, queue: .main) { notification in
                dependencyCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueReplCommand, object: nil, queue: .main) { notification in
                replCommand(notification.object as? String ?? "")
            },
            center.addObserver(forName: .ueTodaysNote, object: nil, queue: .main) { _ in openTodaysNote() },
            center.addObserver(forName: .ueOpenInVim, object: nil, queue: .main) { notification in
                openInTerminalEditor(notification.object as? String ?? "vim")
            },
            center.addObserver(forName: .ueOpenWikiLink, object: nil, queue: .main) { notification in
                guard let parts = notification.object as? [String], let target = parts.first else { return }
                openNote(target: target, heading: parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil)
            },
            center.addObserver(forName: .ueEditBreakpoint, object: nil, queue: .main) { _ in editBreakpoint() },
            center.addObserver(forName: .ueBookmark, object: nil, queue: .main) { notification in
                bookmarkCommand(notification.object as? String ?? "toggle")
            },
            center.addObserver(forName: .ueSwitchHeaderSource, object: nil, queue: .main) { _ in switchHeaderSource() },
            center.addObserver(forName: .ueEditUserSnippets, object: nil, queue: .main) { _ in
                openPath(UserSnippets.fileForEditing(languageId: editorLanguageId).path)
            },
            center.addObserver(forName: .ueRenameSymbol, object: nil, queue: .main) { _ in renameSymbol() },
            center.addObserver(forName: .ueLanguageServerCommand, object: nil, queue: .main) { notification in
                if let raw = notification.object as? String, let command = LanguageServerCommand(rawValue: raw) {
                    runLanguageServerCommand(command)
                }
            },
            center.addObserver(forName: .ueJumpToDefinition, object: nil, queue: .main) { _ in
                let (line, column) = (cursor.line, cursor.column)
                Task { await jumpToDefinition(line: line, character: column) }
            },
            center.addObserver(forName: .ueCompare, object: nil, queue: .main) { notification in
                switch notification.object as? String {
                case "saved": compareWithSaved()
                case "clipboard": compareWithClipboard()
                default: compareWithFile()
                }
            }
        ]

        AppDelegate.isEditorReady = true
    }

    /// Registers observers that only run in the active window (see `WindowReference.isActive`).
    struct WindowScopedCenter {
        let reference: WindowReference

        func addObserver(forName name: Notification.Name, object: Any?, queue: OperationQueue?,
                         using block: @escaping (Notification) -> Void) -> NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: object, queue: queue) { [reference] note in
                guard reference.isActive else { return }
                block(note)
            }
        }
    }

    /// Removes all observers added by `registerNotificationObservers`.
    func unregisterNotificationObservers() {
        let center = NotificationCenter.default
        for observer in notificationObservers {
            center.removeObserver(observer)
        }
        notificationObservers.removeAll()
    }
}

#endif
