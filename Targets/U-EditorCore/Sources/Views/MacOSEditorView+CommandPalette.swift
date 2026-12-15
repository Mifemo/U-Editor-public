import SwiftUI
#if os(macOS)
import AppKit

/// Every command for the command palette (⇧⌘P).
extension MacOSEditorView {
    var paletteCommands: [PaletteCommand] {
        func post(_ name: Notification.Name, _ object: Any? = nil) {
            NotificationCenter.default.post(name: name, object: object)
        }
        var commands: [PaletteCommand] = [
            PaletteCommand(id: "file.new", title: "New File", category: "File", shortcut: "⌘N") { createNewDocument() },
            PaletteCommand(id: "file.template", title: "New From Template…", category: "File", shortcut: "⌥⌘N") { showTemplatePicker = true },
            PaletteCommand(id: "file.project", title: "New Project…", category: "File", shortcut: "⌃⌘N") { createNewProject() },
            PaletteCommand(id: "file.open", title: "Open…", category: "File", shortcut: AppShortcuts.open.display) { openFileDialog() },
            PaletteCommand(id: "file.folder", title: "Open Folder…", category: "File", shortcut: "⌥⌘O") { openFolderDialog() },
            PaletteCommand(id: "file.quick", title: "Open Quickly…", category: "Navigate", shortcut: AppShortcuts.openQuickly.display) {
                if projectRoot != nil { showQuickOpen = true }
            },
            PaletteCommand(id: "file.save", title: "Save", category: "File", shortcut: "⌘S") { saveCurrentFile() },
            PaletteCommand(id: "file.saveas", title: "Save As…", category: "File", shortcut: AppShortcuts.saveAs.display) { saveCurrentFileAs() },
            PaletteCommand(id: "file.saveall", title: "Save All", category: "File", shortcut: "⌥⌘S") { saveAllFiles() },
            PaletteCommand(id: "file.import", title: "Import as Markdown…", category: "File") { importDocument() },
            PaletteCommand(id: "file.print", title: "Print…", category: "File", shortcut: "⌘P") { printPreview() },
            PaletteCommand(id: "file.close", title: "Close Tab", category: "File", shortcut: AppShortcuts.closeTab.display) { closeActiveTab() },
            PaletteCommand(id: "file.closeproject", title: "Close Project", category: "File") { closeProject() },
            PaletteCommand(id: "window.welcome", title: "Welcome to U-Editor", category: "Window", shortcut: "⇧⌘1") { showStartScreen() },

            PaletteCommand(id: "edit.find", title: "Find…", category: "Edit", shortcut: AppShortcuts.find.display) { isFindBarVisible = true },
            PaletteCommand(id: "edit.findproject", title: "Find in Project…", category: "Edit", shortcut: "⇧⌘F") { findInProject() },
            PaletteCommand(id: "edit.goto", title: "Go to Line…", category: "Navigate", shortcut: "⌘L") { goToLine() },
            PaletteCommand(id: "edit.symbols", title: "Search Symbols…", category: "Navigate", shortcut: AppShortcuts.searchSymbols.display) {
                if projectRoot != nil { showSymbolSearch = true }
            },
            PaletteCommand(id: "edit.translate", title: "Translate Selection…", category: "Edit") { translateSelection() },
            PaletteCommand(id: "edit.transcribe", title: "Transcribe Audio File…", category: "Edit") { transcribeAudioFile() },
            PaletteCommand(id: "file.templatesFolder", title: "Show Templates Folder", category: "File") {
                try? FileManager.default.createDirectory(atPath: NewFileTemplate.userTemplatesFolder,
                                                         withIntermediateDirectories: true)
                NSWorkspace.shared.open(URL(fileURLWithPath: NewFileTemplate.userTemplatesFolder))
            },
            PaletteCommand(id: "file.todaysNote", title: "Open Today’s Note", category: "File",
                           shortcut: AppShortcuts.todaysNote.display) { openTodaysNote() },
            PaletteCommand(id: "file.share", title: "Share…", category: "File") { shareDocument() },
            PaletteCommand(id: "file.history", title: "Local History…", category: "File") { showLocalHistory() },
            PaletteCommand(id: "file.fileHistory", title: "File History…", category: "File") { showFileHistory() },
            PaletteCommand(id: "file.mergeEditor", title: "Resolve Merge Conflicts…", category: "File") { showMergeEditor() },
            PaletteCommand(id: "file.compareSaved", title: "Compare with Saved", category: "File") { compareWithSaved() },
            PaletteCommand(id: "file.compareClipboard", title: "Compare with Clipboard", category: "File") { compareWithClipboard() },
            PaletteCommand(id: "file.compareFile", title: "Compare with File…", category: "File") { compareWithFile() },
            PaletteCommand(id: "nav.definition", title: "Jump to Definition", category: "Navigate", shortcut: AppShortcuts.jumpToDefinition.display) {
                Task { await jumpToDefinition(line: cursor.line, character: cursor.column) }
            },
            PaletteCommand(id: "nav.references", title: "Find References", category: "Navigate", shortcut: AppShortcuts.findReferences.display) { findReferences() },
            PaletteCommand(id: "edit.rename", title: "Rename Symbol…", category: "Editor", shortcut: AppShortcuts.renameSymbol.display) { renameSymbol() },
            PaletteCommand(id: "edit.format", title: "Format Document", category: "Editor", shortcut: "⌥⇧⌘F") { formatDocument() },
            PaletteCommand(id: "edit.stats", title: "Show Text Statistics", category: "Editor", shortcut: "⌥⌘I") { showTextStatistics() },
            PaletteCommand(id: "edit.table", title: "Show as Table", category: "Editor") { showAsTable() },

            PaletteCommand(id: "view.document", title: "Document Mode", category: "View", shortcut: "⌃⌥⌘1") { switchMode(to: .document) },
            PaletteCommand(id: "view.project", title: "Project Mode", category: "View", shortcut: "⌃⌥⌘2") { switchMode(to: .project) },
            PaletteCommand(id: "view.source", title: "Source Only", category: "View", shortcut: "⌃⌘1") { setLayout(.source) },
            PaletteCommand(id: "view.split", title: "Source and Preview", category: "View", shortcut: "⌃⌘2") { setLayout(.split) },
            PaletteCommand(id: "view.preview", title: "Preview Only", category: "View", shortcut: "⌃⌘3") { setLayout(.preview) },
            PaletteCommand(id: "view.visual", title: "Visual Editor", category: "View", shortcut: "⌃⌘4") { setLayout(.visual) },
            PaletteCommand(id: "view.detach", title: "Open Preview in New Window", category: "View", shortcut: "⌥⇧⌘P") { toggleDetachedPreview() },
            PaletteCommand(id: "view.splitEditor", title: "Split Editor Side by Side", category: "View", shortcut: "⌃⌘\\") { toggleSplit(.sideBySide) },
            PaletteCommand(id: "view.splitstacked", title: "Split Editor Stacked", category: "View", shortcut: "⌃⇧⌘\\") { toggleSplit(.stacked) },
            PaletteCommand(id: "view.focus", title: isFocusMode ? "Exit Focus Mode" : "Enter Focus Mode", category: "View", shortcut: "⌥⌘↩") { toggleFocusMode() },
            PaletteCommand(id: "view.sidebar", title: store.layoutState.leftPanelVisible ? "Hide Sidebar" : "Show Sidebar", category: "View", shortcut: "⌃⌘S") { store.send(.layout(.toggleLeftPanel)) },
            PaletteCommand(id: "view.outline", title: "Show Outline", category: "View", shortcut: "⌃⌘O") { showSidebarTab(.outline) },
            PaletteCommand(id: "view.issues", title: "Show Issues", category: "View") { showSidebarTab(.issues) },
            PaletteCommand(id: "view.todos", title: "Show TODOs", category: "View") { showSidebarTab(.todos) },
            PaletteCommand(id: "view.console", title: store.layoutState.bottomPanelVisible && isProjectMode ? "Hide Console" : "Show Console", category: "View", shortcut: "⌃`") {
                if isProjectMode { store.send(.layout(.toggleBottomPanel)) } else { showBottomPanel(.console) }
            },
            PaletteCommand(id: "view.terminal", title: "Show Terminal", category: "View") { showBottomPanel(.terminal) },
            PaletteCommand(id: "view.git", title: "Show Git", category: "View") { showBottomPanel(.git) },
            PaletteCommand(id: "view.chat", title: isRightPanelShown && rightPanelTab == .chat ? "Hide AI Chat" : "Show AI Chat", category: "View", shortcut: "⇧⌘I") { showRightPanel(.chat) },
            PaletteCommand(id: "view.pages", title: previewPages ? "Show Preview as One Page" : "Show Preview as Pages", category: "View") {
                previewPages.toggle()
            },
            PaletteCommand(id: "view.calc", title: calcEnabled ? "Turn Calculations Off" : "Turn Calculations On", category: "View", shortcut: "⌥⌘=") {
                calcEnabled.toggle()
            },
            PaletteCommand(id: "view.wrap", title: editorWordWrap ? "Turn Word Wrap Off" : "Turn Word Wrap On", category: "View") {
                editorWordWrap.toggle()
            },
            PaletteCommand(id: "view.minimap", title: editorShowMinimap ? "Hide Minimap" : "Show Minimap", category: "View") {
                editorShowMinimap.toggle()
            },

            PaletteCommand(id: "product.build", title: "Build", category: "Product", shortcut: "⇧⌘B") { buildProject() },
            PaletteCommand(id: "product.run", title: "Run", category: "Product", shortcut: "⌘R") { runProject() },
            PaletteCommand(id: "product.test", title: "Test", category: "Product", shortcut: AppShortcuts.test.display) { testProject() },
            PaletteCommand(id: "product.stop", title: "Stop", category: "Product", shortcut: AppShortcuts.stop.display) { stopBuild() },
            PaletteCommand(id: "product.task", title: "Run Task…", category: "Product", shortcut: AppShortcuts.runTask.display) {
                showTaskPalette = true
            },
            PaletteCommand(id: "editor.userSnippets", title: "Edit User Snippets…", category: "Editor") {
                openPath(UserSnippets.fileForEditing(languageId: editorLanguageId).path)
            },
            PaletteCommand(id: "product.tasksFile", title: "Edit Tasks File…", category: "Product") { editTasksFile() },
            PaletteCommand(id: "product.config", title: "Run Configuration…", category: "Product") { showRunConfiguration = true },
            PaletteCommand(id: "debug.start", title: "Start Debugging", category: "Debug", shortcut: "⌥⇧⌘D") { startDebugging() },
            PaletteCommand(id: "debug.breakpoint", title: "Add or Remove Breakpoint", category: "Debug", shortcut: "⌘\\") { toggleBreakpoint() },

            PaletteCommand(id: "app.settings", title: "Settings…", category: "App", shortcut: "⌘,") { showPreferences() }
        ]
        commands.append(contentsOf: languageServerPaletteCommands)
        commands.append(contentsOf: dockerPaletteCommands)
        commands.append(contentsOf: replPaletteCommands)
        commands.append(contentsOf: dataPaletteCommands)
        commands.append(contentsOf: dependencyPaletteCommands)
        commands.append(contentsOf: nichePaletteCommands)
        commands.append(contentsOf: notebookPaletteCommands)
        commands.append(contentsOf: vimPaletteCommands)
        for format in ExportManager.ExportFormat.allCases {
            commands.append(PaletteCommand(id: "export.\(format.fileExtension)", title: "Export as \(format.rawValue)…",
                                           category: "Export") { exportDocument(format: format) })
        }
        for command in EditorCommand.allCases {
            commands.append(PaletteCommand(id: "editor.\(command.rawValue)", title: command.title, category: "Format") {
                postToEditor(.ueEditorCommand, command.rawValue)
            })
        }
        for action in EditorAIAction.allCases {
            commands.append(PaletteCommand(id: "ai.\(action.rawValue)", title: action.title, category: "AI",
                                           shortcut: action == .editSelection ? AppShortcuts.aiEdit.display : "") {
                performAIAction(action)
            })
        }
        for theme in Theme.allThemes {
            commands.append(PaletteCommand(id: "theme.\(theme.id)", title: "Editor Theme: \(theme.name)", category: "Theme") {
                editorThemeId = theme.id
            })
        }
        return commands
    }

    /// Shows the bottom panel on `tab` (opening it if needed).
    func showBottomPanel(_ tab: BottomPanelTab) {
        if !isProjectMode { switchMode(to: .project) }
        bottomPanelTab = tab
        if !store.layoutState.bottomPanelVisible { store.send(.layout(.toggleBottomPanel)) }
    }
}
#endif
