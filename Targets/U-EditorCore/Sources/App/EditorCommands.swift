import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// What the menus need to know about the active editor window: Show/Hide titles, checkmarks and which commands are
/// available (HIG Menus: disable unavailable items instead of hiding them; toggle titles reflect the state).
struct EditorCommandState: Equatable {
    var hasDocument = false
    /// Markdown, LaTeX or HTML: the Format menu applies.
    var isMarkup = false
    var isMarkdown = false
    var isProjectMode = false
    var isProjectOpen = false
    var layout = "source"
    var isConsoleVisible = false
    var isPreviewVisible = false
    var isChatVisible = false
    var isOutlineVisible = false
    var isFocusMode = false
    var isBuilding = false
    var isRunning = false
    var isDebugging = false
    var canReopenTab = false
    /// The active tab has a neighbour on that side (Window ▸ Move Tab Left / Move Tab Right).
    var canMoveTabLeft = false
    var canMoveTabRight = false
    /// Tasks and new terminals of the window run in a dev container (Product ▸ Docker).
    var isDevContainerActive = false
}

extension FocusedValues {
    @Entry var editorCommandState: EditorCommandState?
}

/// The menu bar (HIG The menu bar): App, File, Edit, View, Format, Navigate, Editor, Product, Debug, Window, Help.
/// Commands post `ue*` notifications that the active editor window handles (see `MacOSEditorView+Notifications`).
struct EditorCommands: Commands {
    @ObservedObject var recents: RecentItemsStore
    @FocusedValue(\.editorCommandState) private var state

    // Settings toggled directly from the menus.
    @AppStorage(SettingsKey.wordWrap) private var wordWrap = true
    @AppStorage(SettingsKey.showLineNumbers) private var showLineNumbers = true
    @AppStorage(SettingsKey.showInvisibles) private var showInvisibles = false
    @AppStorage(SettingsKey.spellCheck) private var spellCheck = false
    @AppStorage(SettingsKey.lspCompletions) private var completions = true
    @AppStorage(SettingsKey.autoClosePairs) private var autoClosePairs = true
    @AppStorage(SettingsKey.showStatusBar) private var showStatusBar = true
    @AppStorage(SettingsKey.calcEnabled) private var calcEnabled = true
    @AppStorage(SettingsKey.previewPages) private var previewPages = false
    @AppStorage(SettingsKey.editorTheme) private var editorTheme = "auto"
    @AppStorage(SettingsKey.styleCheck) private var styleCheck = false
    @AppStorage(SettingsKey.errorLens) private var errorLens = false
    @AppStorage(SettingsKey.bracketPairColors) private var bracketPairColors = false
    @AppStorage(SettingsKey.typewriterScrolling) private var typewriterScrolling = false
    @AppStorage(SettingsKey.focusDimming) private var focusDimming = "off"
    @AppStorage(SettingsKey.vimMode) private var vimMode = false
    /// Not read here: a change of the keymap preset makes the menus rebuild with the preset's shortcuts.
    @AppStorage(SettingsKey.keymapPreset) private var keymapPreset = "xcode"

    var body: some Commands {
        systemCommands
        appCommands
        fileCommands
        editCommands
        viewCommands
        formatAndNavigateMenus
        editorAndBuildMenus
        windowCommands
        helpCommands
    }

    private func post(_ name: Notification.Name, _ object: Any? = nil) {
        NotificationCenter.default.post(name: name, object: object)
    }

    private func postLanguageServerCommand(_ command: LanguageServerCommand) {
        post(.ueLanguageServerCommand, command.rawValue)
    }

    private var hasDocument: Bool { state?.hasDocument ?? false }
    private var hasWindow: Bool { state != nil }

    // MARK: System and App menu

    /// Show/Hide Sidebar (⌃⌘S), Show/Hide Toolbar (⌥⌘T), Customize Toolbar… and Show/Hide Inspector (⌃⌘I).
    @CommandsBuilder private var systemCommands: some Commands {
        SidebarCommands()
        ToolbarCommands()
        InspectorCommands()
    }

    @CommandsBuilder private var appCommands: some Commands {
        // The standard About panel with credits (HIG: About lives in the app menu).
        CommandGroup(replacing: .appInfo) {
            Button("About U-Editor") {
                let credits = NSAttributedString(
                    string: "A native editor for documents and code.\n© 2026 U-Editor Contributors",
                    attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                                 .foregroundColor: NSColor.secondaryLabelColor]
                )
                NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
            }
        }
    }

    // MARK: File

    @CommandsBuilder private var fileCommands: some Commands {
        // Replaces SwiftUI's own "New Window ⌘N", which took ⌘N away from New File.
        CommandGroup(replacing: .newItem) {
            Button(AppShortcuts.newFile.title) { post(.ueNewFile) }
                .keyboardShortcut(AppShortcuts.newFile)
            Button(AppShortcuts.newFromTemplate.title) { post(.ueNewFromTemplate) }
                .keyboardShortcut(AppShortcuts.newFromTemplate)
            Button(AppShortcuts.newFolder.title) { post(.ueNewFolder) }
                .keyboardShortcut(AppShortcuts.newFolder)
                .disabled(!(state?.isProjectOpen ?? false))
            Menu("New Scratch File") {
                ForEach(ScratchFile.languageIds, id: \.self) { id in
                    Button(LanguagePackStore.shared.pack(id: id)?.name ?? id) { post(.ueReplCommand, "scratch:" + id) }
                }
            }
            .disabled(!hasWindow)
            Button(AppShortcuts.newProject.title) { post(.ueNewProject) }
                .keyboardShortcut(AppShortcuts.newProject)
            NewWindowCommand()
                .keyboardShortcut(AppShortcuts.newWindow)
            Button(AppShortcuts.todaysNote.title) {
                if hasWindow { post(.ueTodaysNote) } else { EditorWindows.dispatch(.todaysNote) }
            }
            .keyboardShortcut(AppShortcuts.todaysNote)

            Divider()

            Button(AppShortcuts.open.title) { post(.ueOpenFile) }
                .keyboardShortcut(AppShortcuts.open)
            Button(AppShortcuts.openFolder.title) { post(.ueOpenFolder) }
                .keyboardShortcut(AppShortcuts.openFolder)
            openRecentMenu

            Divider()

            Button(AppShortcuts.closeTab.title) { post(.ueCloseTab) }
                .keyboardShortcut(AppShortcuts.closeTab)
            Button(AppShortcuts.closeWindow.title) { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut(AppShortcuts.closeWindow)
            Button("Close Project") { post(.ueCloseProject) }
                .disabled(!(state?.isProjectOpen ?? false))
        }

        // Replace SwiftUI's default Save (which expects an NSDocument-based app) with our notification dispatch so
        // Cmd-S actually triggers the editor's save path.
        CommandGroup(replacing: .saveItem) {
            Button(AppShortcuts.save.title) { post(.ueSaveFile) }
                .keyboardShortcut(AppShortcuts.save)
                .disabled(!hasDocument)
            Button(AppShortcuts.duplicate.title) { post(.ueDuplicateFile) }
                .keyboardShortcut(AppShortcuts.duplicate)
                .disabled(!hasDocument)
            Button(AppShortcuts.saveAs.title) { post(.ueSaveFileAs) }
                .keyboardShortcut(AppShortcuts.saveAs)
                .disabled(!hasDocument)
            Button(AppShortcuts.saveAll.title) { post(.ueSaveAll) }
                .keyboardShortcut(AppShortcuts.saveAll)
                .disabled(!hasDocument)
        }

        CommandGroup(after: .importExport) {
            Button("Import as Markdown…", systemImage: "square.and.arrow.down") { post(.ueImportDocument) }
            Menu("Export As", systemImage: "square.and.arrow.up.on.square") {
                Button("PDF…") { post(.ueExportDocument, "pdf") }
                    .keyboardShortcut(AppShortcuts.exportPDF)
                Button("HTML…") { post(.ueExportDocument, "html") }
                Button("Markdown…") { post(.ueExportDocument, "markdown") }
                Button("LaTeX…") { post(.ueExportDocument, "latex") }
                Button("Rich Text (RTF)…") { post(.ueExportDocument, "rtf") }
                Button("Plain Text…") { post(.ueExportDocument, "text") }
                Button("Word Document…") { post(.ueExportDocument, "docx") }
                Button("Pages Document…") { post(.ueExportDocument, "pages") }
            }
            .disabled(!hasDocument)
            Button("Share…", systemImage: "square.and.arrow.up") { post(.ueShareDocument) }
                .disabled(!hasDocument)
            Divider()
            Group {
                Button("Local History…", systemImage: "clock.arrow.circlepath") { post(.ueLocalHistory) }
                Button("File History…", systemImage: "arrow.triangle.branch") { post(.ueFileHistory) }
                Button("Resolve Merge Conflicts…", systemImage: "arrow.triangle.merge") { post(.ueMergeEditor) }
                Menu("Compare", systemImage: "rectangle.split.2x1") {
                    Button("Compare with Saved") { post(.ueCompare, "saved") }
                    Button("Compare with Clipboard") { post(.ueCompare, "clipboard") }
                    Button("Compare with File…") { post(.ueCompare, "file") }
                }
            }
            .disabled(!hasDocument)
        }

        CommandGroup(replacing: .printItem) {
            Button(AppShortcuts.pageSetup.title) { NSApp.runPageLayout(nil) }
                .keyboardShortcut(AppShortcuts.pageSetup)
            Button(AppShortcuts.print.title) { post(.uePrint) }
                .keyboardShortcut(AppShortcuts.print)
                .disabled(!hasDocument)
        }
    }

    /// File ▸ Open Recent: recent projects and files (also in the Welcome window).
    private var openRecentMenu: some View {
        Menu("Open Recent") {
            let projects = recents.existingProjects
            let files = recents.existingFiles
            if !projects.isEmpty {
                Section("Projects") {
                    ForEach(projects, id: \.self) { path in
                        Button(RecentItemsStore.menuTitle(for: path, among: projects)) {
                            post(.ueOpenURLs, [URL(fileURLWithPath: path)])
                        }
                    }
                }
            }
            if !files.isEmpty {
                Section("Files") {
                    ForEach(files, id: \.self) { path in
                        Button(RecentItemsStore.menuTitle(for: path, among: files)) {
                            post(.ueOpenURLs, [URL(fileURLWithPath: path)])
                        }
                    }
                }
            }
            Divider()
            Button("Clear Menu") { recents.clear() }
                .disabled(projects.isEmpty && files.isEmpty)
        }
    }

    // MARK: Edit

    /// Additions to the system Edit menu (Undo, Cut, Copy, Paste, Select All come from AppKit).
    @CommandsBuilder private var editCommands: some Commands {
        CommandGroup(after: .pasteboard) {
            Button("Paste as Markdown", systemImage: "doc.on.clipboard") { post(.uePasteAsMarkdown) }
                .disabled(!(state?.isMarkdown ?? false))
            Divider()
            Button(AppShortcuts.toggleComment.title) { post(.ueToggleComment) }
                .keyboardShortcut(AppShortcuts.toggleComment)
            Button(AppShortcuts.duplicateLine.title) { post(.ueDuplicateLine) }
                .keyboardShortcut(AppShortcuts.duplicateLine)
            Button(AppShortcuts.deleteLine.title) { post(.ueEditorCommand, EditorCommand.deleteLines.rawValue) }
                .keyboardShortcut(AppShortcuts.deleteLine)
            Button(AppShortcuts.moveLineUp.title) { post(.ueMoveLineUp) }
                .keyboardShortcut(AppShortcuts.moveLineUp)
            Button(AppShortcuts.moveLineDown.title) { post(.ueMoveLineDown) }
                .keyboardShortcut(AppShortcuts.moveLineDown)
            Button(AppShortcuts.joinLines.title) { post(.ueEditorCommand, EditorCommand.joinLines.rawValue) }
                .keyboardShortcut(AppShortcuts.joinLines)
            Divider()
            // Several cursors (⌥-drag also makes a column selection).
            Group {
                Button(AppShortcuts.selectNextOccurrence.title) {
                    post(.ueEditorCommand, EditorCommand.selectNextOccurrence.rawValue)
                }
                .keyboardShortcut(AppShortcuts.selectNextOccurrence)
                Button(AppShortcuts.selectAllOccurrences.title) {
                    post(.ueEditorCommand, EditorCommand.selectAllOccurrences.rawValue)
                }
                .keyboardShortcut(AppShortcuts.selectAllOccurrences)
                Button(AppShortcuts.addCursorAbove.title) { post(.ueEditorCommand, EditorCommand.addCursorAbove.rawValue) }
                    .keyboardShortcut(AppShortcuts.addCursorAbove)
                Button(AppShortcuts.addCursorBelow.title) { post(.ueEditorCommand, EditorCommand.addCursorBelow.rawValue) }
                    .keyboardShortcut(AppShortcuts.addCursorBelow)
            }
        }

        // Find (the editor's own find bar supports regular expressions), then the standard text submenus that
        // replacing `.textEditing` would otherwise remove.
        CommandGroup(replacing: .textEditing) {
            findMenu
            spellingMenu
            substitutionsMenu
            transformationsMenu
            speechMenu
            Divider()
            Button("Translate Selection…", systemImage: "translate") { post(.ueTranslateSelection) }
                .disabled(!hasDocument)
            Button("Transcribe Audio File…", systemImage: "waveform") { post(.ueTranscribeAudio) }
                .disabled(!hasDocument)
        }
    }

    private var findMenu: some View {
        Menu("Find") {
            Button(AppShortcuts.find.title) { post(.ueFind) }
                .keyboardShortcut(AppShortcuts.find)
            Button(AppShortcuts.findAndReplace.title) { post(.ueReplace) }
                .keyboardShortcut(AppShortcuts.findAndReplace)
            Button(AppShortcuts.findInProject.title) { post(.ueFindInProject) }
                .keyboardShortcut(AppShortcuts.findInProject)
            Divider()
            Button(AppShortcuts.findNext.title) { post(.ueFindNext) }
                .keyboardShortcut(AppShortcuts.findNext)
            Button(AppShortcuts.findPrevious.title) { post(.ueFindPrevious) }
                .keyboardShortcut(AppShortcuts.findPrevious)
            Button(AppShortcuts.useSelectionForFind.title) { post(.ueUseSelectionForFind) }
                .keyboardShortcut(AppShortcuts.useSelectionForFind)
        }
        .disabled(!hasWindow)
    }

    private var spellingMenu: some View {
        Menu("Spelling and Grammar") {
            Button(AppShortcuts.showSpelling.title) { send("showGuessPanel:") }
                .keyboardShortcut(AppShortcuts.showSpelling)
            Button(AppShortcuts.checkSpelling.title) { send("checkSpelling:") }
                .keyboardShortcut(AppShortcuts.checkSpelling)
            Divider()
            Toggle("Check Spelling While Typing", isOn: $spellCheck)
        }
    }

    private var substitutionsMenu: some View {
        Menu("Substitutions") {
            Button("Show Substitutions") { send("orderFrontSubstitutionsPanel:") }
        }
    }

    private var transformationsMenu: some View {
        Menu("Transformations") {
            Button("Make Upper Case") { send("uppercaseWord:") }
            Button("Make Lower Case") { send("lowercaseWord:") }
            Button("Capitalize") { send("capitalizeWord:") }
            Divider()
            ForEach([EditorCommand.titleCase, .camelCase, .snakeCase, .kebabCase], id: \.self) { command in
                Button(command.title) { post(.ueEditorCommand, command.rawValue) }
                    .disabled(!hasDocument)
            }
        }
    }

    private var speechMenu: some View {
        Menu("Speech") {
            Button("Start Speaking") { send("startSpeaking:") }
            Button("Stop Speaking") { send("stopSpeaking:") }
        }
    }

    /// Sends a standard AppKit action to the first responder (the focused text view).
    private func send(_ action: String) {
        NSApp.sendAction(Selector((action)), to: nil, from: nil)
    }

    // MARK: View

    @CommandsBuilder private var viewCommands: some Commands {
        CommandGroup(before: .sidebar) {
            Button(AppShortcuts.commandPalette.title) { post(.ueCommandPalette) }
                .keyboardShortcut(AppShortcuts.commandPalette)
                .disabled(!hasWindow)
            Divider()
            modeItems
            Divider()
            layoutItems
            Divider()
        }

        CommandGroup(after: .sidebar) {
            panelItems
            Divider()
            previewMenu
            editorThemeMenu
            Divider()
            textSizeItems
            Divider()
        }
    }

    @ViewBuilder private var modeItems: some View {
        Toggle(AppShortcuts.documentMode.title, isOn: Binding(
            get: { hasWindow && !(state?.isProjectMode ?? false) },
            set: { _ in post(.ueSetWorkspaceMode, "document") }
        ))
        .keyboardShortcut(AppShortcuts.documentMode)
        .disabled(!hasWindow)
        Toggle(AppShortcuts.projectMode.title, isOn: Binding(
            get: { state?.isProjectMode ?? false },
            set: { _ in post(.ueSetWorkspaceMode, "project") }
        ))
        .keyboardShortcut(AppShortcuts.projectMode)
        .disabled(!hasWindow)
    }

    @ViewBuilder private var layoutItems: some View {
        layoutToggle(AppShortcuts.sourceLayout, "source")
        layoutToggle(AppShortcuts.splitLayout, "split")
        layoutToggle(AppShortcuts.previewLayout, "preview")
        layoutToggle(AppShortcuts.visualLayout, "visual")
            .disabled(!(state?.isMarkdown ?? false))
        Button(AppShortcuts.previewWindow.title) { post(.ueDetachPreview) }
            .keyboardShortcut(AppShortcuts.previewWindow)
            .disabled(!hasDocument)
        Menu("Split Editor") {
            Button("Side by Side", systemImage: "rectangle.split.2x1") { post(.ueSplitEditor, "sideBySide") }
                .keyboardShortcut(AppShortcuts.splitSideBySide)
            Button("Stacked", systemImage: "rectangle.split.1x2") { post(.ueSplitEditor, "stacked") }
                .keyboardShortcut(AppShortcuts.splitStacked)
            Button("Close Split") { post(.ueSplitEditor, "none") }
        }
        .disabled(!hasDocument)
    }

    /// A layout item with a checkmark on the active layout.
    private func layoutToggle(_ shortcut: AppShortcut, _ layout: String) -> some View {
        Toggle(shortcut.title, isOn: Binding(
            get: { hasDocument && state?.layout == layout },
            set: { _ in post(.ueSetEditorLayout, layout) }
        ))
        .keyboardShortcut(shortcut)
        .disabled(!hasDocument)
    }

    @ViewBuilder private var panelItems: some View {
        Button((state?.isOutlineVisible ?? false) ? "Hide Outline" : "Show Outline") { post(.ueToggleOutline) }
            .keyboardShortcut(AppShortcuts.outline)
            .disabled(!hasWindow)
        Button((state?.isPreviewVisible ?? false) ? "Hide Preview" : "Show Preview") { post(.ueTogglePreview) }
            .keyboardShortcut(AppShortcuts.preview)
            .disabled(!hasWindow)
        Button((state?.isChatVisible ?? false) ? "Hide AI Chat" : "Show AI Chat") { post(.ueToggleChat) }
            .keyboardShortcut(AppShortcuts.aiChat)
            .disabled(!hasWindow)
        Button((state?.isConsoleVisible ?? false) ? "Hide Console" : "Show Console") { post(.ueToggleConsole) }
            .keyboardShortcut(AppShortcuts.console)
            .disabled(!hasWindow)
        Button(showStatusBar ? "Hide Status Bar" : "Show Status Bar") { showStatusBar.toggle() }
        Button((state?.isFocusMode ?? false) ? "Exit Focus Mode" : "Enter Focus Mode") { post(.ueToggleFocusMode) }
            .keyboardShortcut(AppShortcuts.focusMode)
            .disabled(!hasWindow)
        Picker("Focus On", selection: $focusDimming) {
            Text("Everything").tag("off")
            Text("Current Sentence").tag("sentence")
            Text("Current Paragraph").tag("paragraph")
        }
        Toggle("Typewriter Scrolling", isOn: $typewriterScrolling)
    }

    private var previewMenu: some View {
        Menu("Preview") {
            Button(AppShortcuts.reloadPreview.title) { post(.ueReloadPreview) }
                .keyboardShortcut(AppShortcuts.reloadPreview)
            Toggle("Show as Pages", isOn: $previewPages)
            Divider()
            // ⇧⌘+ would collide with the editor font size (⌘+ is typed with Shift on many keyboards).
            Button("Zoom In", systemImage: "plus.magnifyingglass") { post(.uePreviewZoomIn) }
                .keyboardShortcut(AppShortcuts.previewZoomIn)
            Button("Zoom Out", systemImage: "minus.magnifyingglass") { post(.uePreviewZoomOut) }
                .keyboardShortcut(AppShortcuts.previewZoomOut)
            Button("Actual Size") { post(.uePreviewResetZoom) }
                .keyboardShortcut(AppShortcuts.previewActualSize)
        }
        .disabled(!hasDocument)
    }

    /// Editor syntax themes (the window appearance is chosen in Settings › Appearance).
    private var editorThemeMenu: some View {
        Picker("Editor Theme", selection: $editorTheme) {
            Text("Automatic").tag("auto")
            Divider()
            ForEach(Theme.allThemes, id: \.id) { theme in
                Text(theme.name).tag(theme.id)
            }
        }
    }

    @ViewBuilder private var textSizeItems: some View {
        Button("Bigger") { post(.ueIncreaseFontSize) }
            .keyboardShortcut(AppShortcuts.biggerText)
        Button("Smaller") { post(.ueDecreaseFontSize) }
            .keyboardShortcut(AppShortcuts.smallerText)
        Button("Actual Size") { post(.ueResetFontSize) }
            .keyboardShortcut(AppShortcuts.actualSizeText)
    }

    /// Format ▸ LaTeX: symbols, comment and change markup, search in the PDF, word count (LaTeX files only).
    @ViewBuilder private var latexMenu: some View {
        Menu("LaTeX") {
            Menu("Insert Symbol") {
                ForEach(LaTeXTools.symbolGroups) { group in
                    Menu(group.title) {
                        ForEach(group.symbols) { symbol in
                            Button("\(symbol.glyph)  \(symbol.command)") { post(.ueLaTeXCommand, "symbol:" + symbol.command) }
                        }
                    }
                }
            }
            Menu("Mark Up Selection") {
                ForEach(LaTeXTools.Markup.allCases, id: \.self) { markup in
                    Button(markup.title) { post(.ueLaTeXCommand, "markup:" + markup.rawValue) }
                }
            }
            Divider()
            Button("Show Caret in PDF") { post(.ueLaTeXCommand, "forward") }
            Button("Word Count…") { post(.ueLaTeXCommand, "wordCount") }
        }
        .disabled(!(state?.isMarkup ?? false) || (state?.isMarkdown ?? false))
    }

    // MARK: Format and Navigate

    @CommandsBuilder private var formatAndNavigateMenus: some Commands {
        // Markdown / LaTeX / HTML formatting; unavailable for code.
        CommandMenu("Format") {
            Group {
                formatButton(.bold, AppShortcuts.bold)
                formatButton(.italic, AppShortcuts.italic)
                formatButton(.underline, AppShortcuts.underline)
                formatButton(.strikethrough, AppShortcuts.strikethrough)
                formatButton(.inlineCode, nil)
                formatButton(.highlight, nil)
                formatButton(.math, nil)
                formatButton(.link, AppShortcuts.link)
            }
            Divider()
            Menu("Heading") {
                ForEach(1...6, id: \.self) { level in
                    Button("Heading \(level)") { post(.ueEditorCommand, "heading\(level)") }
                }
            }
            Group {
                formatButton(.quote, nil)
                formatButton(.bulletList, nil)
                formatButton(.numberedList, nil)
                formatButton(.taskList, nil)
                formatButton(.codeBlock, nil)
            }
            Divider()
            formatButton(.renumberList, nil)
            Divider()
            Group {
                Menu("Table") {
                    ForEach([EditorCommand.insertTable, .formatTable, .insertTableRow, .insertTableColumn], id: \.self) { command in
                        Button(command.title) { post(.ueEditorCommand, command.rawValue) }
                    }
                }
                Button(EditorCommand.insertFootnote.title) { post(.ueEditorCommand, EditorCommand.insertFootnote.rawValue) }
                Button(EditorCommand.goToFootnote.title) { post(.ueEditorCommand, EditorCommand.goToFootnote.rawValue) }
            }
            .disabled(!(state?.isMarkdown ?? false))
            Divider()
            latexMenu
        }

        CommandMenu("Navigate") {
            Button(AppShortcuts.openQuickly.title) { post(.ueQuickOpen) }
                .keyboardShortcut(AppShortcuts.openQuickly)
                .disabled(!(state?.isProjectOpen ?? false))
            Button(AppShortcuts.searchSymbols.title) { post(.ueSymbolSearch) }
                .keyboardShortcut(AppShortcuts.searchSymbols)
                .disabled(!hasWindow)
            Button(AppShortcuts.goToLine.title) { post(.ueGoToLine) }
                .keyboardShortcut(AppShortcuts.goToLine)
                .disabled(!hasDocument)
            Group {
                Button(AppShortcuts.toggleBookmark.title) { post(.ueBookmark, "toggle") }
                    .keyboardShortcut(AppShortcuts.toggleBookmark)
                Button(AppShortcuts.nextBookmark.title) { post(.ueBookmark, "next") }
                    .keyboardShortcut(AppShortcuts.nextBookmark)
                Button(AppShortcuts.previousBookmark.title) { post(.ueBookmark, "previous") }
                    .keyboardShortcut(AppShortcuts.previousBookmark)
                Button("Show Bookmarks…", systemImage: "bookmark") { post(.ueBookmark, "list") }
                Button(AppShortcuts.switchHeaderSource.title) { post(.ueSwitchHeaderSource) }
                    .keyboardShortcut(AppShortcuts.switchHeaderSource)
            }
            .disabled(!hasDocument)
            Divider()
            Group {
                Button(AppShortcuts.jumpToDefinition.title) { post(.ueJumpToDefinition) }
                    .keyboardShortcut(AppShortcuts.jumpToDefinition)
                Button(AppShortcuts.findReferences.title) { post(.ueFindReferences) }
                    .keyboardShortcut(AppShortcuts.findReferences)
                Button(AppShortcuts.renameSymbol.title) { post(.ueRenameSymbol) }
                    .keyboardShortcut(AppShortcuts.renameSymbol)
                Button(AppShortcuts.peekDefinition.title) { postLanguageServerCommand(.peekDefinition) }
                    .keyboardShortcut(AppShortcuts.peekDefinition)
                Button(AppShortcuts.peekReferences.title) { postLanguageServerCommand(.peekReferences) }
                    .keyboardShortcut(AppShortcuts.peekReferences)
                Button(AppShortcuts.callHierarchy.title) { postLanguageServerCommand(.callHierarchy) }
                    .keyboardShortcut(AppShortcuts.callHierarchy)
                Button(AppShortcuts.typeHierarchy.title) { postLanguageServerCommand(.typeHierarchy) }
                    .keyboardShortcut(AppShortcuts.typeHierarchy)
            }
            .disabled(!hasDocument)
            Button(AppShortcuts.codeActions.title) { post(.ueCodeActions) }
                .keyboardShortcut(AppShortcuts.codeActions)
                .disabled(!hasDocument)
            Divider()
            Button(AppShortcuts.nextTab.title) { post(.ueTabCommand, "next") }
                .keyboardShortcut(AppShortcuts.nextTab)
                .disabled(!hasDocument)
            Button(AppShortcuts.previousTab.title) { post(.ueTabCommand, "previous") }
                .keyboardShortcut(AppShortcuts.previousTab)
                .disabled(!hasDocument)
            Button(AppShortcuts.reopenTab.title) { post(.ueTabCommand, "reopen") }
                .keyboardShortcut(AppShortcuts.reopenTab)
                .disabled(!(state?.canReopenTab ?? false))
            Menu("Show Tab") {
                ForEach(1...9, id: \.self) { number in
                    Button(number == 9 ? "Last Tab" : "Tab \(number)") { post(.ueTabCommand, "\(number)") }
                        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [.command])
                }
            }
            .disabled(!hasDocument)
        }
    }

    @ViewBuilder
    private func formatButton(_ command: EditorCommand, _ shortcut: AppShortcut?) -> some View {
        let button = Button(command.title) { post(.ueEditorCommand, command.rawValue) }
            .disabled(!(state?.isMarkup ?? false))
        if let shortcut {
            button.keyboardShortcut(shortcut)
        } else {
            button
        }
    }

    // MARK: Window

    /// Window ▸ Move Tab Left / Move Tab Right (no shortcut: every free-looking combination is taken by the editor or
    /// the system). Disabled at the edges of the tab strip.
    @CommandsBuilder private var windowCommands: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Move Tab Left") { post(.ueTabCommand, "moveLeft") }
                .disabled(!(state?.canMoveTabLeft ?? false))
            Button("Move Tab Right") { post(.ueTabCommand, "moveRight") }
                .disabled(!(state?.canMoveTabRight ?? false))
        }
    }

    // MARK: Editor, Product, Debug

    /// Editor ▸ Lines: operations on the selected lines (all lines without a selection).
    private var linesMenu: some View {
        Menu("Lines") {
            ForEach([EditorCommand.sortLines, .sortLinesDescending, .reverseLines, .uniqueLines, .shuffleLines],
                    id: \.self) { command in
                Button(command.title) { post(.ueEditorCommand, command.rawValue) }
            }
            Divider()
            Button(EditorCommand.trimTrailingWhitespace.title) {
                post(.ueEditorCommand, EditorCommand.trimTrailingWhitespace.rawValue)
            }
        }
    }

    /// Editor ▸ AI: actions on the selection or the document (see `EditorAIAction`).
    private var aiMenu: some View {
        Menu {
            Button(AppShortcuts.aiEdit.title) { post(.ueAIAction, EditorAIAction.editSelection.rawValue) }
                .keyboardShortcut(AppShortcuts.aiEdit)
            Divider()
            ForEach([EditorAIAction.explain, .fixDiagnostic, .document, .summarize], id: \.self) { action in
                Button(action.title) { post(.ueAIAction, action.rawValue) }
            }
        } label: {
            Label("AI", systemImage: "sparkles")
        }
        .disabled(!hasDocument)
    }

    @CommandsBuilder private var editorAndBuildMenus: some Commands {
        CommandMenu("Editor") {
            Toggle("Word Wrap", isOn: $wordWrap)
            Toggle("Line Numbers", isOn: $showLineNumbers)
            Toggle("Invisible Characters", isOn: $showInvisibles)
            Toggle("Auto-Close Brackets", isOn: $autoClosePairs)
            Toggle("Code Completion", isOn: $completions)
            Toggle("Style Check", isOn: $styleCheck)
            Toggle("Inline Problems", isOn: $errorLens)
            Toggle("Bracket Pair Colors", isOn: $bracketPairColors)
            Button("Edit User Snippets…", systemImage: "curlybraces") { post(.ueEditUserSnippets) }
            Toggle(AppShortcuts.calculations.title, isOn: $calcEnabled)
                .keyboardShortcut(AppShortcuts.calculations)
            Toggle(AppShortcuts.vimMode.title, isOn: $vimMode)
                .keyboardShortcut(AppShortcuts.vimMode)
            Divider()
            Button(AppShortcuts.textStatistics.title) { post(.ueShowTextStatistics) }
                .keyboardShortcut(AppShortcuts.textStatistics)
                .disabled(!hasDocument)
            Button("Show as Table") { post(.ueShowAsTable) }
                .disabled(!hasDocument)
            Button(AppShortcuts.formatDocument.title) { post(.ueFormatDocument) }
                .keyboardShortcut(AppShortcuts.formatDocument)
                .disabled(!hasDocument)
            Button(AppShortcuts.organizeImports.title) { postLanguageServerCommand(.organizeImports) }
                .keyboardShortcut(AppShortcuts.organizeImports)
                .disabled(!hasDocument)
            Button("Fix All Problems") { postLanguageServerCommand(.fixAll) }
                .disabled(!hasDocument)
            Button("Refactor…") { postLanguageServerCommand(.refactor) }
                .disabled(!hasDocument)
            Button("Open in Vim") { post(.ueOpenInVim, "vim") }
                .disabled(!hasDocument)
            Button("Open in Neovim") { post(.ueOpenInVim, "nvim") }
                .disabled(!hasDocument)
            Divider()
            Button(AppShortcuts.sendToRepl.title) { post(.ueReplCommand, "sendLine") }
                .keyboardShortcut(AppShortcuts.sendToRepl)
                .disabled(!hasDocument)
            Button(AppShortcuts.sendChunkToRepl.title) { post(.ueReplCommand, "sendChunk") }
                .keyboardShortcut(AppShortcuts.sendChunkToRepl)
                .disabled(!hasDocument)
            Button("Send File to REPL") { post(.ueReplCommand, "sendFile") }
                .disabled(!hasDocument)
            Button("Start REPL") { post(.ueReplCommand, "start") }
                .disabled(!hasDocument)
            Button("Show Environment") { post(.ueReplCommand, "show") }
                .disabled(!hasWindow)
            Button("Show Notebook") { post(.ueReplCommand, "notebook:show") }
                .disabled(!hasWindow)
            Button("Run Notebook Cell") { post(.ueReplCommand, "notebook:runCell") }
                .disabled(!hasDocument)
            Button("Run Notebook Cell in REPL") { post(.ueReplCommand, "notebook:runCellRepl") }
            Button("Run All Notebook Cells") { post(.ueReplCommand, "notebook:runAll") }
                .disabled(!hasDocument)
            Button("Knit or Render Document") { post(.ueReplCommand, "notebook:render") }
                .disabled(!hasDocument)
            Divider()
            Group {
                Button(AppShortcuts.fold.title) { post(.ueEditorCommand, EditorCommand.toggleFold.rawValue) }
                    .keyboardShortcut(AppShortcuts.fold)
                Button(AppShortcuts.foldAll.title) { post(.ueEditorCommand, EditorCommand.foldAll.rawValue) }
                    .keyboardShortcut(AppShortcuts.foldAll)
                Button(AppShortcuts.unfoldAll.title) { post(.ueEditorCommand, EditorCommand.unfoldAll.rawValue) }
                    .keyboardShortcut(AppShortcuts.unfoldAll)
            }
            .disabled(!hasDocument)
            Divider()
            Group {
                Button(AppShortcuts.expandSelection.title) { post(.ueEditorCommand, EditorCommand.expandSelection.rawValue) }
                    .keyboardShortcut(AppShortcuts.expandSelection)
                Button(AppShortcuts.shrinkSelection.title) { post(.ueEditorCommand, EditorCommand.shrinkSelection.rawValue) }
                    .keyboardShortcut(AppShortcuts.shrinkSelection)
                linesMenu
            }
            .disabled(!hasDocument)
            Divider()
            aiMenu
            Divider()
            Group {
                Button("Insert Table of Contents") {
                    post(.ueEditorCommand, EditorCommand.insertTableOfContents.rawValue)
                }
                Button("Tidy Markdown") { post(.ueEditorCommand, EditorCommand.tidyMarkdown.rawValue) }
            }
            .disabled(!(state?.isMarkdown ?? false))
        }

        CommandMenu("Product") {
            let busy = (state?.isBuilding ?? false) || (state?.isRunning ?? false)
            Button(AppShortcuts.build.title) { post(.ueBuild) }
                .keyboardShortcut(AppShortcuts.build)
                .disabled(!(state?.isProjectMode ?? false) || busy)
            Button(AppShortcuts.run.title) { post(.ueRun) }
                .keyboardShortcut(AppShortcuts.run)
                .disabled(!(state?.isProjectMode ?? false) || busy)
            Button(AppShortcuts.test.title) { post(.ueTest) }
                .keyboardShortcut(AppShortcuts.test)
                .disabled(!(state?.isProjectMode ?? false) || busy)
            Button(AppShortcuts.stop.title) { post(.ueStop) }
                .keyboardShortcut(AppShortcuts.stop)
                .disabled(!busy)
            Divider()
            Button(AppShortcuts.runTask.title) { post(.ueRunTask) }
                .keyboardShortcut(AppShortcuts.runTask)
                .disabled(!hasWindow || busy)
            Button("Run Configuration…", systemImage: "gearshape") { post(.ueRunConfiguration) }
                .disabled(!(state?.isProjectOpen ?? false))
            dockerMenu
            Group {
                dataMenu
                packagesMenu
            }
            specialtyMenu
        }

        CommandMenu("Debug") {
            let debugging = state?.isDebugging ?? false
            Button(AppShortcuts.breakpoint.title) { post(.ueToggleBreakpoint) }
                .keyboardShortcut(AppShortcuts.breakpoint)
                .disabled(!hasDocument)
            Button("Edit Breakpoint…") { post(.ueEditBreakpoint) }
                .disabled(!hasDocument)
            Divider()
            Button(AppShortcuts.startDebugging.title) { post(.ueStartDebugging) }
                .keyboardShortcut(AppShortcuts.startDebugging)
                .disabled(!hasDocument || debugging)
            Button("Stop Debugging", systemImage: "stop.fill") { post(.ueStopDebugging) }
                .disabled(!debugging)
            Divider()
            Group {
                Button(AppShortcuts.continueDebugging.title) { post(.ueDebugContinue) }
                    .keyboardShortcut(AppShortcuts.continueDebugging)
                Button(AppShortcuts.stepOver.title) { post(.ueDebugStepOver) }
                    .keyboardShortcut(AppShortcuts.stepOver)
                Button(AppShortcuts.stepInto.title) { post(.ueDebugStepIn) }
                    .keyboardShortcut(AppShortcuts.stepInto)
                Button(AppShortcuts.stepOut.title) { post(.ueDebugStepOut) }
                    .keyboardShortcut(AppShortcuts.stepOut)
            }
            .disabled(!debugging)
        }
    }

    /// Product ▸ Docker. No shortcuts of its own: the commands are few and mostly used from the panel.
    @ViewBuilder private var dockerMenu: some View {
        Menu("Docker") {
            Button("Show Docker") { post(.ueDockerCommand, "show") }
                .disabled(!hasWindow)
            Divider()
            Button("Build Image…") { post(.ueDockerCommand, "build") }
                .disabled(!hasWindow)
            Button("Build and Run Image…") { post(.ueDockerCommand, "buildAndRun") }
                .disabled(!hasWindow)
            Divider()
            Button("Compose Up") { post(.ueDockerCommand, "composeUp") }
                .disabled(!hasWindow)
            Button("Compose Down") { post(.ueDockerCommand, "composeDown") }
                .disabled(!hasWindow)
            Divider()
            Button("Reopen in Container") { post(.ueDockerCommand, "reopenInContainer") }
                .disabled(!(state?.isProjectOpen ?? false))
            Button("Open Terminal in Dev Container") { post(.ueDockerCommand, "terminalInContainer") }
                .disabled(!(state?.isDevContainerActive ?? false))
            Button("Reopen Locally") { post(.ueDockerCommand, "reopenLocally") }
                .disabled(!(state?.isDevContainerActive ?? false))
            Button("Stop Dev Container") { post(.ueDockerCommand, "stopDevContainer") }
                .disabled(!(state?.isDevContainerActive ?? false))
        }
    }

    /// Product ▸ Specialty Tools: G-code, AppleScript dictionaries, COBOL copybooks.
    @ViewBuilder private var specialtyMenu: some View {
        Menu("Specialty Tools") {
            Button("Preview G-code Toolpath…") { post(.ueNicheCommand, "gcode") }
                .disabled(!hasDocument)
            Button("Browse AppleScript Dictionary…") { post(.ueNicheCommand, "sdef") }
                .disabled(!hasWindow)
            Button("Open COBOL Copybook") { post(.ueNicheCommand, "copybook") }
                .disabled(!hasDocument)
        }
    }

    /// Product ▸ Data. Running a statement or request is ⌘↩ in a `.sql` / `.http` file (Editor ▸ Send to REPL).
    @ViewBuilder private var dataMenu: some View {
        Menu("Data") {
            Button("Show Data") { post(.ueDataCommand, "show") }
                .disabled(!hasWindow)
            Button("Show Results") { post(.ueDataCommand, "results") }
                .disabled(!hasWindow)
            Divider()
            Button("Run SQL Statement") { post(.ueDataCommand, "runSQL") }
                .disabled(!hasDocument)
            Button("Explain SQL Statement") { post(.ueDataCommand, "explainSQL") }
                .disabled(!hasDocument)
            Button("Send HTTP Request") { post(.ueDataCommand, "sendHTTP") }
                .disabled(!hasDocument)
        }
    }

    /// Product ▸ Packages: dependency list and the Xcode scheme chosen in Navigator ▸ Dependencies.
    @ViewBuilder private var packagesMenu: some View {
        Menu("Packages") {
            Button("Show Dependencies") { post(.ueDependencyCommand, "show") }
                .disabled(!(state?.isProjectOpen ?? false))
            Button("Check for Dependency Updates") { post(.ueDependencyCommand, "check") }
                .disabled(!(state?.isProjectOpen ?? false))
            Divider()
            Button("Build Xcode Scheme") { post(.ueDependencyCommand, "xcodeBuild") }
                .disabled(!(state?.isProjectOpen ?? false))
            Button("Test Xcode Scheme") { post(.ueDependencyCommand, "xcodeTest") }
                .disabled(!(state?.isProjectOpen ?? false))
            Button("Clean Xcode Scheme") { post(.ueDependencyCommand, "xcodeClean") }
                .disabled(!(state?.isProjectOpen ?? false))
        }
    }

    // MARK: Help

    @CommandsBuilder private var helpCommands: some Commands {
        // Replaces the default "U-Editor Help" item (which only says that no help is available).
        CommandGroup(replacing: .help) {
            Button(AppShortcuts.help.title) { HelpWindowController.show() }
                .keyboardShortcut(AppShortcuts.help)
            KeyboardShortcutsCommand()
            Menu("Syntax Guides") {
                ForEach(HelpGuides.syntaxGuides) { guide in
                    Button(guide.title) { HelpWindowController.show(guideId: guide.id) }
                }
            }
            Divider()
            Button("U-Editor on GitHub") {
                if let url = URL(string: "https://github.com/Mifemo/U-Editor/blob/main/docs/Help.md") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

/// Help ▸ Keyboard Shortcuts (opens its window).
private struct KeyboardShortcutsCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(AppShortcuts.keyboardShortcuts.title) { openWindow(id: EditorWindows.shortcutsId) }
            .keyboardShortcut(AppShortcuts.keyboardShortcuts)
    }
}
#endif
