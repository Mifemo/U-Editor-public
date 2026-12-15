import SwiftUI
import TextEngineLib
import ComposableArchitecture
import Combine
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import Translation
#endif

#if os(macOS)

/// Main macOS editor view with a chrome-focused layout.
struct MacOSEditorView: View {
    let store: StoreOf<AppReducer>

    // Panel sizes (remembered across launches).
    @AppStorage(SettingsKey.previewWidth) var previewWidth: Double = 380
    @AppStorage(SettingsKey.bottomPanelHeight) var bottomPanelHeight: Double = 220
    @AppStorage(SettingsKey.splitPreviewWidth) var splitPreviewWidth: Double = 460

    // Settings (Settings window); the editor reacts to changes immediately.
    @AppStorage(SettingsKey.appearance) var appearance: String = AppAppearance.system.rawValue
    @AppStorage(SettingsKey.editorTheme) var editorThemeId: String = "auto"
    @AppStorage(SettingsKey.showStatusBar) var showStatusBar: Bool = true
    @AppStorage(SettingsKey.compactTabs) var compactTabs: Bool = false
    @AppStorage(SettingsKey.fontName) var editorFontName: String = ""
    @AppStorage(SettingsKey.fontSize) var editorFontSize: Double = 14
    @AppStorage(SettingsKey.lineSpacing) var editorLineSpacing: Double = 1.2
    @AppStorage(SettingsKey.tabWidth) var editorTabWidth: Int = 4
    @AppStorage(SettingsKey.insertSpaces) var editorInsertSpaces: Bool = true
    @AppStorage(SettingsKey.wordWrap) var editorWordWrap: Bool = true
    @AppStorage(SettingsKey.showLineNumbers) var editorShowLineNumbers: Bool = true
    @AppStorage(SettingsKey.highlightCurrentLine) var editorHighlightCurrentLine: Bool = true
    @AppStorage(SettingsKey.showInvisibles) var editorShowInvisibles: Bool = false
    @AppStorage(SettingsKey.autoIndent) var editorAutoIndent: Bool = true
    @AppStorage(SettingsKey.autoClosePairs) var editorAutoClosePairs: Bool = true
    @AppStorage(SettingsKey.spellCheck) var editorSpellCheck: Bool = false
    @AppStorage(SettingsKey.lspCompletions) var editorCompletions: Bool = true
    @AppStorage(SettingsKey.snippets) var editorSnippets: Bool = true
    @AppStorage(SettingsKey.latexmkOnSave) var latexmkOnSave: Bool = false
    @AppStorage(SettingsKey.listContinuation) var editorListContinuation: Bool = true
    @AppStorage(SettingsKey.smartTypography) var editorSmartTypography: Bool = false
    @AppStorage(SettingsKey.vimMode) var editorVimMode: Bool = false
    @AppStorage(SettingsKey.vimRC) var editorVimRC: String = ""
    @AppStorage(SettingsKey.lint) var editorLint: Bool = true
    @AppStorage(SettingsKey.syntaxEngine) var editorSyntaxEngine: String = "automatic"
    @AppStorage(SettingsKey.scaledHeadings) var editorScaledHeadings: Bool = true
    @AppStorage(SettingsKey.showMinimap) var editorShowMinimap: Bool = false
    @AppStorage(SettingsKey.indentGuides) var editorIndentGuides: Bool = true
    @AppStorage(SettingsKey.inlineBlame) var editorInlineBlame: Bool = false
    @AppStorage(SettingsKey.rulers) var editorRulers: String = ""
    @AppStorage(SettingsKey.showTrailingWhitespace) var editorShowTrailingWhitespace: Bool = false
    @AppStorage(SettingsKey.aiInlineSuggestions) var aiInlineSuggestions: Bool = false
    @AppStorage(SettingsKey.consoleFontSize) var consoleFontSize: Double = 11
    @AppStorage(SettingsKey.calcEnabled) var calcEnabled: Bool = true
    @AppStorage(SettingsKey.calcInline) var calcInline: Bool = true
    @AppStorage(SettingsKey.calcBlocks) var calcBlocks: Bool = true
    @AppStorage(SettingsKey.calcTables) var calcTables: Bool = true
    @AppStorage(SettingsKey.calcInPreview) var calcInPreview: Bool = true
    @AppStorage(SettingsKey.calcPrecision) var calcPrecision: Int = 6
    @AppStorage(SettingsKey.previewFontSize) var previewFontSize: Double = 16
    @AppStorage(SettingsKey.previewMath) var previewMath: Bool = true
    @AppStorage(SettingsKey.previewCodeHighlighting) var previewCodeHighlighting: Bool = true
    @AppStorage(SettingsKey.previewScrollSync) var previewScrollSync: Bool = true
    @AppStorage(SettingsKey.previewPages) var previewPages: Bool = false
    @AppStorage(SettingsKey.showHiddenFiles) var showHiddenFiles: Bool = false
    @AppStorage(SettingsKey.excludedNames) var excludedNames: String = EditorSettings.defaultExcludedNames
    @Environment(\.colorScheme) var systemColorScheme

    @State var selectedFile: String? = nil
    @State var editorContent: String = ""
    @State var consoleOutput: [String] = []
    @State var projectRoot: ProjectNode?
    @State var isLoading = false
    @State var isSaved = true
    /// The text that matches the file on disk. A change event only marks the document dirty when the text really
    /// differs from it (loading a file assigns the text too and must not look like an edit).
    @State var savedContent = ""
    /// Unsaved text of files whose tab is not active (path -> text). Restored when the tab is selected again.
    /// Untitled documents are stored under their `untitled:` pseudo path.
    @State var tabBuffers: [String: String] = [:]
    /// Pending auto-save (debounced); see `scheduleAutoSave`.
    @State var autoSaveTask: Task<Void, Never>?
    @State var currentProjectPath: String = ""
    @State var isFindBarVisible = false
    @State var searchTerm = ""
    @State var replaceTerm = ""
    @State var findCaseSensitive = false
    @State var findWholeWord = false
    @State var findRegex = false
    /// "Match 2 of 5" / "No matches", shown in the find bar.
    @State var findStatus = ""
    /// Scalar offset where "Find Next" continues searching (end of the previous match).
    @State var findCursor = 0
    @State var previewZoomScale: CGFloat = 1.0
    /// The rendered preview (updated shortly after the text or a preview setting changes, see `previewRenderKey`).
    @State var renderedPreviewHTML = ""
    /// Bumped by Reload Preview to render again with unchanged text (embedded files may have changed).
    @State var previewRevision = 0
    /// Paper and headers of the Pages view; refreshed when the settings change.
    @State var pageLayout = EditorSettings.pageLayout
    @State var previewFindText = ""
    @State var previewFindRequest: PreviewFindRequest?
    @State var previewFindFailed = false
    @State var previewHandle = PreviewHandle()
    @State var editorLanguageId: String? = nil
    @State var latexPDFURL: URL? = nil
    @State var latexLog: String = ""
    @State var latexCompiling = false
    @State var latexRevision = 0
    @State var showLaTeXLog = false
    /// LaTeX: the temporary copy that was compiled, the file that was compiled, and the forward-search target.
    @State var latexTexURL: URL? = nil
    @State var latexRootPath: String? = nil
    @State var latexSyncTarget: LaTeXSyncPosition? = nil
    @State var latexSyncToken = 0
    @State var showStatistics = false
    /// Editor ▸ Show as Table sheet.
    @State var showTableGrid = false
    /// Product ▸ Specialty Tools sheet (G-code preview, AppleScript dictionary).
    @State var nicheSheet: NicheSheet?
    @State var showCommandPalette = false
    /// Files of closed tabs, newest last (⇧⌘T).
    @State var recentlyClosedPaths: [String] = []
    /// Viewer files the user chose to edit as text ("Open as Text").
    @State var forcedTextPaths: Set<String> = []
    /// Status bar: who last changed the caret line.
    @State var blameText = ""
    /// Commit details of the caret line for the blame popover.
    @State var blameDetails: GitBlame.Details?
    @State var showsBlameDetails = false
    /// Inlay hints of the open file, per 0-based line (Settings › Editor › Inlay hints).
    @State var inlayHints: [Int: String] = [:]
    @State var inlayHintsFile: String?
    @AppStorage(SettingsKey.inlayHints) var editorInlayHints: Bool = true
    @AppStorage(SettingsKey.errorLens) var editorErrorLens: Bool = false
    // Language-server depth (see +LSPDepth): code actions, peek, hierarchies, semantic tokens, code lens, inline values.
    @AppStorage(SettingsKey.semanticTokens) var semanticTokensEnabled: Bool = false
    @AppStorage(SettingsKey.codeLens) var codeLensEnabled: Bool = false
    @AppStorage(SettingsKey.lightbulb) var lightbulbEnabled: Bool = true
    @AppStorage(SettingsKey.bracketPairColors) var bracketPairColors: Bool = false
    /// The code actions listed in the Show Code Actions palette (nil: palette closed).
    @State var codeActionItems: [CodeAction]?
    /// 0-based line that shows the light bulb in the gutter.
    @State var lightbulbLine: Int?
    @State var peekResults: PeekResults?
    @State var hierarchyModel: HierarchyModel?
    /// Semantic tokens of the open file, the length of the text they belong to and a counter bumped on every change.
    @State var semanticSpans: [HighlightSpan] = []
    @State var semanticSpansLength = 0
    @State var semanticRevision = 0
    @State var semanticSpansFile: String?
    /// Code lens summaries and the values of a paused program, per 0-based line (drawn after the line's text).
    @State var codeLensLines: [Int: String] = [:]
    @State var codeLensFile: String?
    /// Commands of the code lenses per 0-based line (run on a click, `workspace/executeCommand`).
    @State var codeLensCommands: [Int: [LSPCommand]] = [:]
    @State var inlineValueLines: [Int: String] = [:]
    /// The text of the open document after the last edit the language server asked for (`workspace/applyEdit`).
    @State var serverEditText: String?
    @State var editorSplit: EditorSplit = .none
    @State var showRunConfiguration = false
    /// Call stack of the paused debug session (empty while running).
    @State var debugFrames: [StackFrame] = []
    @State var isDebugPaused = false
    /// Bumped whenever the debugger pauses with a new call stack.
    @State var debugPauseCount = 0
    /// The terminal was opened in this window (it then stays alive while other bottom tabs are shown).
    /// The window's terminal tabs (Terminal in the bottom area).
    @StateObject var terminalSessions = TerminalSessions()
    /// Variables, plots and data of the running R/Python REPLs (bottom panel ▸ Environment).
    @StateObject var replBridge = ReplBridge()
    /// Cells of the active notebook-like document (bottom panel ▸ Notebook).
    @StateObject var notebookModel = NotebookModel()
    @ObservedObject var bookmarkStore = BookmarkStore.shared
    @StateObject var testExplorer = TestExplorerModel()
    /// Docker panel and dev container. A plain `@State` (not observed): only the panel redraws when Docker is polled.
    @State var docker = DockerModel()
    /// SQL client and HTTP client (Navigator ▸ Data, bottom panel ▸ Results).
    @StateObject var sqlTools = SQLModel()
    @StateObject var httpTools = HTTPModel()
    /// Navigator ▸ Dependencies: manifests, outdated check and the Xcode scheme picker.
    @StateObject var dependencyTools = DependencyModel()
    @StateObject var xcodeSchemes = XcodeSchemeModel()
    @State var showBookmarkList = false
    /// The notes of `notesRoot` (wiki-links, backlinks, tags); rebuilt in the background.
    @State var noteIndex: NoteLinks.Index?
    /// Symbols of the open document for the jump bar.
    @State var documentSymbols: [SymbolNode] = []
    @AppStorage(SettingsKey.showJumpBar) var showJumpBar: Bool = true
    @AppStorage(SettingsKey.styleCheck) var styleCheck: Bool = false
    @AppStorage(SettingsKey.stickyScroll) var editorStickyScroll: Bool = true
    @AppStorage(SettingsKey.typewriterScrolling) var typewriterScrolling: Bool = false
    @AppStorage(SettingsKey.focusDimming) var focusDimming: String = "off"
    /// Refreshes the file tree when files appear, disappear or are renamed on disk.
    @State var treeWatcher = ProjectTreeWatcher()
    /// Structure problems found by `DocumentLinter` (shown together with the language server's diagnostics).
    @State var lintDiagnostics: [Diagnostic] = []
    @State var notificationObservers: [NSObjectProtocol] = []
    @State var tabItems: [TabBarView.TabItem] = []
    @State var activeTabId: String?
    @State var isBuilding = false
    @State var isRunning = false
    /// Problems found in the output of the last Build, Run or Test (Navigator ▸ Issues), and where that output
    /// starts in `consoleOutput`.
    @State var buildIssues: [IssueItem] = []
    @State var processOutputStart = 0
    /// Problems the language pack's linter found in the saved file, and a counter bumped by every save.
    @State var packLintDiagnostics: [Diagnostic] = []
    @State var packLintFile: String?
    @State var packLintRevision = 0
    @AppStorage(SettingsKey.packLint) var packLintEnabled: Bool = true
    @AppStorage(SettingsKey.missingToolPrompt) var missingToolPromptEnabled: Bool = true
    /// The bar offering to install a language's missing tools.
    @State var toolPrompt: MissingToolsPrompt?
    @State var bottomPanelTab: BottomPanelTab = .console
    @State var rightPanelTab: RightPanelTab = .preview
    @State var activeRunner: ProcessRunner?
    @StateObject var lspBridge = LSPEditorBridge()
    @State var fileWatcher = FileSystemWatcher()
    @State var watchedFilePath: String?
    /// Wall-clock time of the most recent in-app save; events
    /// arriving within ~1s are assumed to be our own write echoing
    /// back from the kernel.
    @State var lastInAppSaveAt: Date?
    @State var showExternalChangeAlert = false
    @State var pendingExternalContent: String?
    /// 0-based caret line (kept for the code that only needs the line) and the full caret/selection info.
    @State var cursorLine: Int = 0
    @State var cursor = EditorCursor()
    /// Vim mode: what the status bar shows (nil when Vim mode is off).
    @State var vimStatus: VimStatus?
    @State var pendingScrollLine: Int?
    @State var showQuickOpen = false
    @State var showSymbolSearch = false
    @State var showGoToLine = false
    @State var showAIEditPrompt = false
    @State var showTaskPalette = false
    /// A diff waiting for Accept/Cancel (AI edit, Local History, Compare).
    @State var diffReview: DiffReview?
    @State var showTranslation = false
    /// The file whose Local History sheet is open.
    @State var localHistoryPath: String?
    /// The file whose File History (Git + Local History) sheet is open.
    @State var fileHistoryPath: String?
    /// The conflicts open in the 3-way merge editor.
    @State var threeWayMerge: ThreeWayMerge?
    @State var referenceResults: ReferenceResults?
    /// Bumped when the active file's encoding or line ending changes (the format lives in `TextFileFormats`).
    @State var fileFormatRevision = 0
    @State var renameTarget: RenameTarget?
    @State var translationText = ""
    @State var isTranscribing = false
    @State var transcriptionTask: Task<Void, Never>?
    @State var diffMarkers: [Int: DiffMarker] = [:]
    /// True while `restoreSessionIfEnabled` is rebuilding tabs, so `saveSession` does not persist partial state.
    @State var isRestoringSession = false
    /// The AI chat's state container (messages, streaming, provider); created once per editor view.
    @State var chatStore = Store(initialState: ChatState(currentProvider: ChatReducer.loadPersistedProvider())) { ChatReducer() }
    /// The text currently selected in the editor (empty if none); part of the chat's automatic context.
    @State var selectedText = ""
    /// Breakpoint lines (1-based) per file path, and the running debug session, if any (see `+Debug`).
    @State var breakpointLines: [String: Set<Int>] = [:]
    @State var debugController: DebuggerController?
    /// Conditions, hit counts and log messages of breakpoints: path → 1-based line → options.
    @State var breakpointOptions: [String: [Int: BreakpointOptions]] = [:]
    @State var editingBreakpoint: BreakpointEditTarget?
    // File tree state (see `+FileTree`).
    @State var fileTreeExpanded: Set<String> = []
    @State var fileTreeSelection: String?
    @State var fileTreeFilter = ""
    /// Folder the terminal starts in ("Open in Terminal"); nil = the project folder.
    @State var terminalDirectory: String?
    /// The window this editor lives in; menu commands only act in the active window.
    @StateObject var windowReference = WindowReference()
    @Environment(\.openWindow) var openWindow
    @Environment(\.openSettings) var openSettings
    /// This window restores and saves the session ("Restore tabs on launch"); other windows leave it alone.
    @State var ownsSession = false
    // Start screen, Document/Project mode, layouts and focus mode (see `+Modes`).
    @State var workspaceMode: WorkspaceMode = .document
    /// True from the moment a folder is opened as the project (also while its tree is still loading).
    @State var isProjectOpen = false
    /// Source / Split / Preview per tab id (tabs without an entry use the mode's default).
    @State var tabLayouts: [String: EditorLayout] = [:]
    /// File extension of untitled documents created from a template (by their `untitled:` pseudo path).
    @State var untitledExtensions: [String: String] = [:]
    @State var isFocusMode = false
    @State var detachedPreview: DetachedPreviewWindowController?
    @State var sidebarTab: SidebarTab = .files
    /// Bumped to focus the project search field.
    @State var searchFocusToken = 0
    @State var showTemplatePicker = false
    @State var isDropTargeted = false

    /// Tabs of the right-hand panel (Preview, AI Chat, ...).
    enum RightPanelTab: String, CaseIterable, Identifiable {
        case preview = "Preview"
        case chat = "AI Chat"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .preview: return "eye"
            case .chat: return "sparkles"
            }
        }
    }

    /// Tabs of the bottom panel (Console, Terminal, ...).
    enum BottomPanelTab: String, CaseIterable, Identifiable {
        case console = "Console"
        case terminal = "Terminal"
        case git = "Git"
        case debug = "Debug"
        case repl = "Environment"
        case notebook = "Notebook"
        case results = "Results"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .console: return "list.bullet.rectangle"
            case .terminal: return "terminal"
            case .git: return "arrow.triangle.branch"
            case .debug: return "ladybug"
            case .repl: return "chart.xyaxis.line"
            case .notebook: return "text.book.closed"
            case .results: return "tablecells"
            }
        }
    }

    // MARK: - Settings-derived values

    /// The effective appearance (Settings › Appearance is applied app-wide through `NSApp.appearance`, so the
    /// environment already reflects it).
    var isDarkAppearance: Bool { systemColorScheme == .dark }

    /// The editor color theme; "auto" follows the appearance (Xcode Light / Xcode Dark).
    var editorTheme: Theme {
        if let theme = Theme.allThemes.first(where: { $0.id == editorThemeId }) { return theme }
        return isDarkAppearance ? .xcodeDark : .xcodeLight
    }

    var editorOptions: EditorOptions {
        EditorOptions(
            fontName: editorFontName,
            fontSize: CGFloat(min(max(editorFontSize, 8), 48)),
            lineSpacing: CGFloat(editorLineSpacing),
            tabWidth: max(1, editorTabWidth),
            insertSpaces: editorInsertSpaces,
            wordWrap: editorWordWrap,
            showLineNumbers: editorShowLineNumbers,
            highlightCurrentLine: editorHighlightCurrentLine,
            showInvisibles: editorShowInvisibles,
            autoIndent: editorAutoIndent,
            autoClosePairs: editorAutoClosePairs,
            spellCheck: editorSpellCheck,
            completionsEnabled: editorCompletions,
            snippets: editorSnippets,
            listContinuation: editorListContinuation,
            smartTypography: editorSmartTypography,
            syntaxEngine: SyntaxEngine(rawValue: editorSyntaxEngine) ?? .automatic,
            scaledHeadings: editorScaledHeadings,
            showMinimap: editorShowMinimap,
            indentGuides: editorIndentGuides,
            rulerColumns: EditorGuides.rulerColumns(from: editorRulers) + packColumns.rulers,
            fixedFormEnd: packColumns.fixedForm ? (packColumns.rulers.max() ?? 72) : nil,
            showTrailingWhitespace: editorShowTrailingWhitespace,
            typewriterScrolling: typewriterScrolling,
            focusDimming: isFocusMode ? focusDimming : "off",
            stickyScroll: editorStickyScroll,
            bracketPairColors: bracketPairColors,
            inlineSuggestions: aiInlineSuggestions,
            calc: calcOptions,
            vimMode: editorVimMode,
            vimRC: editorVimRC
        )
    }

    var calcOptions: CalcOptions {
        CalcOptions(enabled: calcEnabled, inline: calcInline, blocks: calcBlocks, tables: calcTables,
                    fractionDigits: max(0, min(12, calcPrecision)))
    }

    /// True when the editor shows a document (a file or an untitled buffer); otherwise the welcome screen is shown.
    var hasOpenDocument: Bool { selectedFile != nil || !tabItems.isEmpty }

    // MARK: - Body

    /// The window content with its title and the work that follows the text (preview, blame, lint). Split from
    /// `body` to keep each modifier chain small enough for the type checker.
    var windowWithBackgroundWork: some View {
        windowContent
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowAccessor(reference: windowReference))
        .navigationTitle(windowTitle)
        .navigationSubtitle(hasOpenDocument ? (projectName ?? "") : "")
        .focusedSceneValue(\.editorCommandState, commandState)
        // The proxy icon and title menu of the saved file (set on the window directly: switching the modifier on and
        // off would rebuild the editor and lose its undo history).
        .onChange(of: windowDocumentURL) { url in windowReference.window?.representedURL = url }
        .onAppear {
            registerNotificationObservers()
            registerUnsavedChangesHandle()
            registerWindowRequestHandler()
            openInitialContent()
            NotificationCenter.default.post(name: .ueEditorWindowDidOpen, object: nil)
        }
        .onChange(of: isSaved) { _ in updateWindowEditedState() }
        .onChange(of: tabBuffers) { _ in updateWindowEditedState() }
        // Remember what is open so "Restore tabs on launch" can bring it back.
        .onChange(of: searchTerm) { _ in
            findCursor = 0
            findStatus = ""
        }
        .onChange(of: editorContent) { newValue in
            guard !isViewerDocument else { return }
            isSaved = (newValue == savedContent)
            updateActiveTabStatus()
            if selectedFile != nil { lspBridge.updateFile(content: newValue) }
            scheduleAutoSave()
        }
        // Renders the preview off the main thread, a moment after typing pauses.
        .task(id: previewRenderKey) {
            let key = previewRenderKey
            if !renderedPreviewHTML.isEmpty {
                try? await Task.sleep(nanoseconds: 120_000_000)
                if Task.isCancelled { return }
            }
            let html = await Task.detached(priority: .userInitiated) {
                PreviewRenderer.document(text: key.text, languageId: key.languageId, options: key.options)
            }.value
            if Task.isCancelled { return }
            renderedPreviewHTML = html
        }
        .onChange(of: renderedPreviewHTML) { _ in updateDetachedPreview() }
        .task(id: "\(selectedFile ?? "")#\(cursorLine)#\(isProjectOpen)#\(isSaved)") {
            // Blame describes the saved file: with unsaved edits the line numbers no longer match.
            guard isProjectOpen, isSaved, let file = selectedFile, !isViewerDocument else {
                if !blameText.isEmpty { blameText = "" }
                return
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            if Task.isCancelled { return }
            let text = await GitBlame.summary(forLine: cursorLine, of: file) ?? ""
            if !Task.isCancelled, text != blameText { blameText = text }
        }
        .task(id: InlayHintKey(text: editorContent, file: selectedFile, enabled: editorInlayHints)) {
            // Inlay hints, a moment after typing pauses (the server has the latest text by then).
            if inlayHintsFile != selectedFile {
                inlayHintsFile = selectedFile
                if !inlayHints.isEmpty { inlayHints = [:] }
            }
            guard editorInlayHints, selectedFile != nil, !isViewerDocument else {
                if !inlayHints.isEmpty { inlayHints = [:] }
                return
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
            // A server that is still starting gets a little longer.
            if !lspBridge.hasActiveServer { try? await Task.sleep(nanoseconds: 2_500_000_000) }
            guard !Task.isCancelled, lspBridge.hasActiveServer else { return }
            let lineCount = editorContent.utf8.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
            let hints = await lspBridge.requestInlayHints(startLine: 0, endLine: min(lineCount, 20_000))
            if Task.isCancelled { return }
            let summaries = InlayHint.lineSummaries(hints)
            if summaries != inlayHints { inlayHints = summaries }
        }
        .task(id: LintKey(text: editorContent, languageId: editorLanguageId, enabled: editorLint, style: styleCheck)) {
            let key = LintKey(text: editorContent, languageId: editorLanguageId, enabled: editorLint, style: styleCheck)
            guard key.enabled || key.style else {
                if !lintDiagnostics.isEmpty { lintDiagnostics = [] }
                return
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let isProse = TextEditing.DocumentKind.from(languageId: key.languageId) == .markdown
                || ["text", "plain", "plaintext", "txt"].contains(key.languageId?.lowercased() ?? "")
            let found = await Task.detached(priority: .utility) {
                (key.enabled ? DocumentLinter.diagnostics(in: key.text, languageId: key.languageId) : [])
                    + (key.style && isProse ? StyleCheck.diagnostics(in: key.text) : [])
            }.value
            if Task.isCancelled { return }
            // New ids would re-highlight the editor; only publish real changes.
            if found.map(\.message) != lintDiagnostics.map(\.message) || found.map(\.range) != lintDiagnostics.map(\.range) {
                lintDiagnostics = found
            }
        }
    }

    var body: some View {
        withLSPDepth(withToolingWork(windowWithBackgroundWork))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).receive(on: RunLoop.main)) { _ in
            let layout = EditorSettings.pageLayout
            if layout != pageLayout { pageLayout = layout }
        }
        .onChange(of: tabItems) { _ in saveSession() }
        .onChange(of: cursorLine) { line in
            if let selectedFile { CaretMemory.remember(line: line, for: selectedFile) }
        }
        .onChange(of: activeTabId) { _ in saveSession() }
        .onChange(of: currentProjectPath) { _ in saveSession() }
        .onChange(of: isProjectOpen) { _ in saveSession() }
        .onChange(of: showHiddenFiles) { _ in reloadFileTree() }
        .onChange(of: excludedNames) { _ in reloadFileTree() }
        .onDisappear {
            unregisterNotificationObservers()
            UnsavedChangesRegistry.shared.unregister(windowReference)
            EditorWindows.unregister(windowReference)
            if ownsSession { EditorWindows.sessionOwnerClaimed = false }
            stopWatchingActiveFile()
            shutDownWindowWork()
            terminalSessions.closeAll()
            replBridge.stop()
            treeWatcher.stop()
        }
        // Files and folders dropped anywhere on the window open as documents / projects.
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedItems(providers)
        }
        .sheet(isPresented: $showRunConfiguration) {
            RunConfigurationView(folder: effectiveWorkingDirectory(), activeFile: selectedFile) { showRunConfiguration = false }
        }
        .sheet(item: $nicheSheet) { sheet in
            NicheSheetView(sheet: sheet) { nicheSheet = nil }
        }
        .sheet(isPresented: $showStatistics) {
            TextStatisticsView(text: editorContent, selection: selectedText) { showStatistics = false }
        }
        .sheet(isPresented: $showTableGrid) {
            TableGridSheet(text: editorContent, fileName: selectedFile.map { ($0 as NSString).lastPathComponent } ?? documentTitle,
                           onApply: { postToEditor(.ueReplaceDocument, $0) }, onClose: { showTableGrid = false })
        }
        .sheet(isPresented: $showTemplatePicker) {
            TemplatePickerView(userTemplates: NewFileTemplate.userTemplates(projectRoot: notesRoot), onPick: { template in
                showTemplatePicker = false
                createNewDocument(template: template)
            }, onCancel: { showTemplatePicker = false })
        }
        .alert("“\(documentTitle)” was changed by another app.", isPresented: $showExternalChangeAlert,
               presenting: pendingExternalContent) { content in
            Button("Revert to Saved", role: .destructive) {
                editorContent = content
                markClean()
                pendingExternalContent = nil
                lspBridge.updateFile(content: content)
            }
            Button("Keep My Version", role: .cancel) {
                pendingExternalContent = nil
            }
        } message: { _ in
            Text("You also have unsaved changes. Keep your version, or revert to the version on disk and lose your changes.")
        }
    }

    /// The editor workspace (Document or Project mode). The start screen is the separate Welcome window.
    var windowContent: some View {
        workspaceContent
    }

    /// The editor window: a native split view (navigator sidebar | editor) with an inspector (Preview, AI Chat) and
    /// the system toolbar (HIG Windows, Sidebars, Toolbars). On macOS 26 the sidebar, inspector and toolbar float on
    /// Liquid Glass; the document content stays opaque.
    var workspaceContent: some View {
        withServiceSheets(withPalettes(splitWorkspace))
    }

    /// Open Quickly, Search Symbols, Command Palette and Go to Line float above the content (Liquid Glass).
    func withPalettes<Content: View>(_ content: Content) -> some View {
        content
        .floatingPalette(isPresented: $showCommandPalette) {
            CommandPaletteView(commands: paletteCommands) { showCommandPalette = false }
        }
        .floatingPalette(isPresented: $showTaskPalette) {
            CommandPaletteView(commands: taskPaletteCommands) { showTaskPalette = false }
        }
        .floatingPalette(isPresented: $showBookmarkList) {
            CommandPaletteView(commands: bookmarkPaletteCommands) { showBookmarkList = false }
        }
        .floatingPalette(isPresented: $showQuickOpen) {
            QuickOpenView(files: flattenedProjectFiles(), onSelect: { file in
                let fullPath = URL(fileURLWithPath: currentProjectPath)
                    .appendingPathComponent(file.path)
                    .path
                Task { await loadFileAsync(at: fullPath) }
            }, onClose: { showQuickOpen = false })
        }
        .floatingPalette(isPresented: $showSymbolSearch, width: 600) {
            SymbolSearchView(
                search: { query in await lspBridge.searchWorkspaceSymbols(query) },
                onSelect: { symbol in
                    Task {
                        if symbol.path != selectedFile {
                            await MainActor.run { pendingScrollLine = symbol.line }
                            await loadFileAsync(at: symbol.path)
                        } else {
                            await MainActor.run { scrollEditorToLine(symbol.line) }
                        }
                    }
                },
                onClose: { showSymbolSearch = false }
            )
        }
        .floatingPalette(isPresented: $showGoToLine, width: 360) {
            GoToLineView(lineCount: editorContent.utf16.reduce(1) { $1 == 10 ? $0 + 1 : $0 },
                         currentLine: cursorLine + 1,
                         onGo: { line in scrollEditorToLine(line - 1) },
                         onClose: { showGoToLine = false })
        }
    }

    var splitWorkspace: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            sidebarArea
                .navigationSplitViewColumnWidth(min: HIGMetrics.sidebarMinWidth, ideal: HIGMetrics.sidebarIdealWidth,
                                                max: HIGMetrics.sidebarMaxWidth)
        } detail: {
            detailColumn
                .inspector(isPresented: inspectorVisibility) {
                    inspectorContent
                        .inspectorColumnWidth(min: HIGMetrics.inspectorMinWidth, ideal: CGFloat(previewWidth),
                                              max: HIGMetrics.inspectorMaxWidth)
                }
        }
        .toolbar(id: ToolbarID.toolbar) { editorToolbar }
        .toolbarRole(.editor)
        // Focus mode: only the text (HIG: offer a reliable way back, here the Exit button and ⌥⌘↩).
        .toolbarVisibility(isFocusMode ? .hidden : .automatic, for: .windowToolbar)
        .overlay(alignment: .topTrailing) {
            if isFocusMode {
                Button(action: toggleFocusMode) {
                    Label("Exit Focus Mode", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .buttonStyle(.glass)
                .padding(HIGMetrics.barPadding)
                .help("Exit Focus Mode (⌥⌘↩)")
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: HIGMetrics.floatingPanelRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The sidebar column follows the layout reducer (View ▸ Show Sidebar, the toolbar's sidebar button, dragging
    /// the divider all go through it); Focus mode hides it.
    var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { store.layoutState.leftPanelVisible && !isFocusMode ? .all : .detailOnly },
            set: { visibility in
                let visible = visibility != .detailOnly
                guard !isFocusMode, visible != store.layoutState.leftPanelVisible else { return }
                store.send(.layout(.toggleLeftPanel))
            }
        )
    }

    /// The inspector (Preview / AI Chat) follows the layout reducer, like the sidebar.
    var inspectorVisibility: Binding<Bool> {
        Binding(
            get: { isRightPanelShown },
            set: { visible in
                guard visible != store.layoutState.rightPanelVisible else { return }
                store.send(.layout(.toggleRightPanel))
            }
        )
    }

    /// Opens dropped files (as documents) and folders (as the project).
    func handleDroppedItems(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, url.isFileURL else { return }
                DispatchQueue.main.async { openPath(url.path) }
            }
        }
        return accepted
    }

    /// The window title is the document (HIG Windows: the title names the content; the edited state shows in the
    /// close button, not as a "●" in the title). The project is the subtitle.
    var windowTitle: String {
        guard hasOpenDocument else { return projectName ?? "U-Editor" }
        return documentTitle
    }

    var projectName: String? {
        currentProjectPath.isEmpty || !isProjectOpen ? nil : (currentProjectPath as NSString).lastPathComponent
    }

    /// The saved file behind the window (proxy icon and title menu); nil for untitled documents.
    var windowDocumentURL: URL? {
        guard let selectedFile, !Self.isUntitled(selectedFile) else { return nil }
        return URL(fileURLWithPath: selectedFile)
    }

    /// The right panel is hidden while its Preview tab would duplicate the preview beside the editor (Split /
    /// Preview layout); showing it twice would also compile LaTeX twice.
    var isRightPanelShown: Bool {
        guard store.layoutState.rightPanelVisible, !isFocusMode else { return false }
        return !(rightPanelTab == .preview && hasOpenDocument && currentLayout.showsPreview)
    }

    var isPreviewShown: Bool {
        (hasOpenDocument && currentLayout.showsPreview) || (isRightPanelShown && rightPanelTab == .preview)
    }

    /// Preview button / ⌥⌘P: Document mode switches the document between Source and Split; Project mode toggles
    /// the preview panel.
    func togglePreview() {
        if hasOpenDocument && (!isProjectMode || currentLayout.showsPreview) {
            setLayout(currentLayout.showsPreview ? .source : .split)
        } else {
            showRightPanel(.preview)
        }
    }

    /// Shows the right panel on `tab`, or hides it if it already shows that tab.
    func showRightPanel(_ tab: RightPanelTab) {
        if store.layoutState.rightPanelVisible && rightPanelTab == tab {
            store.send(.layout(.toggleRightPanel))
        } else {
            rightPanelTab = tab
            if !store.layoutState.rightPanelVisible { store.send(.layout(.toggleRightPanel)) }
        }
    }

    /// Tab bar, find bar, the document (or the empty state), the bottom area (Project mode) and the status bar.
    var detailColumn: some View {
        VStack(spacing: 0) {
            editorColumn
                .frame(minWidth: 240, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)

            // Console, terminal and Git belong to Project mode.
            if store.layoutState.bottomPanelVisible && isProjectMode && !isFocusMode {
                ResizeHandle(orientation: .horizontal, size: $bottomPanelHeight, range: 80...700, direction: -1,
                             accessibilityTitle: "Console Height")

                outputPane
                    .frame(height: CGFloat(bottomPanelHeight))
            }

            if showStatusBar && !isFocusMode {
                statusBar
            }
        }
    }

    /// Tab bar, find bar and the editor (or the empty state when nothing is open).
    var editorColumn: some View {
        VStack(spacing: 0) {
            if !tabItems.isEmpty && !isFocusMode {
                tabStrip
            }

            if isFindBarVisible && hasOpenDocument {
                findBar
            }

            if showJumpBar && hasOpenDocument && !isViewerDocument {
                jumpBar
            }

            if let prompt = toolPrompt, hasOpenDocument, !isViewerDocument, !isFocusMode {
                missingToolsBar(for: prompt)
            }

            let conflicts = mergeConflictBlocks
            if !conflicts.isEmpty {
                MergeConflictBar(blocks: conflicts, caret: caretOffset, onResolve: resolveConflict,
                                 onNavigate: { showConflict(next: $0) })
            }

            if isViewerDocument, let path = selectedFile {
                FileViewerView(path: path,
                               onEditAsMarkdown: { editViewerFileAsMarkdown(path) },
                               onOpenAsText: { openViewerFileAsText(path) })
                    .id(path)
            } else if hasOpenDocument {
                documentArea
            } else {
                NoDocumentView(
                    hasProject: projectRoot != nil,
                    onNewFile: { createNewDocument() },
                    onOpenFile: openFileDialog,
                    onOpenFolder: openFolderDialog,
                    onQuickOpen: { if projectRoot != nil { showQuickOpen = true } }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            }
        }
    }

    /// Project mode: file tree, search, outline, issues, TODOs. Document mode: outline, issues, TODOs.
    var sidebarArea: some View {
        Group {
            switch visibleSidebarTab {
            case .files:
                sidebarPane
            case .search:
                SearchPanelView(root: currentProjectPath, focusToken: searchFocusToken,
                                onOpen: { path, line in openFile(path, atLine: line) },
                                dirtyPaths: dirtyFilePaths,
                                onReplaced: { files, count in
                                    consoleOutput.append("✓ Replaced \(count) matches in \(files.count) files")
                                })
            case .outline:
                outlinePane
            case .issues:
                IssuesPanelView(diagnostics: allDiagnostics, buildIssues: buildIssues,
                                onSelect: { line in scrollEditorToLine(line) },
                                onOpen: { path, line in openFile(path, atLine: line) })
            case .tests:
                TestExplorerView(root: currentProjectPath, model: testExplorer)
            case .notes:
                NotesPanelView(index: noteIndex, currentPath: selectedFile, currentText: editorContent,
                               onOpen: { path, line in openFile(path, atLine: line) },
                               onRefresh: refreshNoteIndex)
            case .docker:
                dockerPanel
            case .data:
                dataPanel
            case .dependencies:
                dependencyPanel
            case .todos:
                TodoPanelView(root: isProjectOpen ? currentProjectPath : "", documentText: editorContent,
                              documentPath: selectedFile) { path, line in openFile(path, atLine: line) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            if availableSidebarTabs.count > 1 {
                navigatorPicker
                    .padding(.horizontal, HIGMetrics.controlSpacing)
                    .padding(.bottom, 6)
            }
        }
    }

    /// The navigator selector (as in Xcode): a segmented control of SF Symbols. Issues switches to the filled symbol
    /// and says how many problems there are, so the badge does not depend on color.
    var navigatorPicker: some View {
        Picker("Navigator", selection: Binding(get: { visibleSidebarTab }, set: { sidebarTab = $0 })) {
            ForEach(availableSidebarTabs) { tab in
                Label(tab.rawValue, systemImage: navigatorSymbol(for: tab))
                    .labelStyle(.iconOnly)
                    .help(tab.rawValue)
                    .accessibilityLabel(tab == .issues && !allDiagnostics.isEmpty
                                        ? Text("Issues, ^[\(allDiagnostics.count) problem](inflect: true)")
                                        : Text(tab.rawValue))
                    .tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
    }

    func navigatorSymbol(for tab: SidebarTab) -> String {
        guard tab == .issues, !allDiagnostics.isEmpty else { return tab.icon }
        return allDiagnostics.contains { $0.severity == .error } ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"
    }

    var outlinePane: some View {
        OutlineView(text: editorContent, languageId: editorLanguageId, currentLine: cursorLine) { line in
            scrollEditorToLine(line)
        }
    }

    /// The file tree, or what to do when no folder is open.
    @ViewBuilder var sidebarPane: some View {
        if let root = projectRoot {
            SimpleFileTreeView(
                projectRoot: root,
                expandedPaths: $fileTreeExpanded,
                selectedPath: $fileTreeSelection,
                filter: fileTreeFilter,
                activePath: activeFileRelativePath,
                actions: fileTreeActions,
                diagnosticsByPath: lspBridge.countsByPath,
                rootBasePath: currentProjectPath
            ) {
                Menu {
                    Button("New File…") { newFileFromSidebar() }
                    Button("New Folder…") { newFolderFromSidebar() }
                } label: {
                    Label("New", systemImage: "plus")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .fixedSize()
                .help("New File or Folder")
                IconButton("Refresh", systemImage: "arrow.clockwise") { reloadFileTree() }
                IconButton("Collapse All", systemImage: "rectangle.compress.vertical") { collapseFileTree() }
            }
            .searchable(text: $fileTreeFilter, placement: .sidebar, prompt: "Filter")
        } else if isLoading {
            ProgressView("Loading Project…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("No Folder Open", systemImage: "folder")
            } description: {
                Text("Open a folder to browse its files.")
            } actions: {
                Button("Open Folder…", action: openFolderDialog)
            }
        }
    }

    /// The active document in its layout: source, source + preview side by side, preview only, or the visual
    /// editor. The editor keeps its position in the view tree between Source and Split, so switching does not reset
    /// it (undo, scrolling).
    var documentArea: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if currentLayout == .visual {
                    VisualMarkdownEditor(markdown: $editorContent, isDark: isDarkAppearance,
                                         fontSize: CGFloat(min(max(editorFontSize + 1, 9), 48)))
                        .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                } else if currentLayout != .preview {
                    splitEditors
                        .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                }
                if currentLayout == .split {
                    ResizeHandle(orientation: .vertical, size: $splitPreviewWidth, range: 200...1400, direction: -1,
                                 accessibilityTitle: "Preview Width")
                    previewContent
                        .frame(width: CGFloat(splitPreviewWidth))
                        .frame(maxHeight: .infinity)
                        .background(Color(nsColor: .textBackgroundColor))
                }
                if currentLayout == .preview {
                    previewContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .textBackgroundColor))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The editor, or two panes of the same document (View ▸ Split Editor).
    @ViewBuilder
    var splitEditors: some View {
        switch editorSplit {
        case .none:
            editorView
        case .sideBySide:
            HSplitView {
                editorView.frame(minWidth: 160)
                makeEditor(secondary: true).frame(minWidth: 160)
            }
        case .stacked:
            VSplitView {
                editorView.frame(minHeight: 80)
                makeEditor(secondary: true).frame(minHeight: 80)
            }
        }
    }

    var editorView: some View { makeEditor(secondary: false) }

    /// One editor pane (the split editor shows the document a second time).
    func makeEditor(secondary: Bool) -> some View {
            SyntaxHighlightingEditorView(
                text: $editorContent,
                languageId: editorLanguageId,
                theme: editorTheme,
                options: editorOptions,
                diagnostics: allDiagnostics,
                diffMarkers: diffMarkers,
                breakpoints: breakpointLines[selectedFile ?? ""] ?? [],
                inlineBlame: editorInlineBlame && !secondary ? blameText : "",
                inlayHints: LineAnnotations.merge([codeLensLines, inlayHints, inlineValueLines, notebookInlineLines]),
                errorLens: editorErrorLens,
                bookmarks: bookmarkStore.lines(for: selectedFile),
                noteNames: noteNames,
                conditionalBreakpoints: Set((breakpointOptions[selectedFile ?? ""] ?? [:]).keys),
                executionLine: executionLine,
                lightbulbLine: lightbulbLine,
                runLines: Set(runnableLines.keys),
                semanticSpans: semanticSpans,
                semanticSpansLength: semanticSpansLength,
                semanticRevision: semanticRevision,
                onCursorChange: { newCursor in
                    cursor = newCursor
                    cursorLine = newCursor.line
                },
                onVimStatusChange: { vimStatus = $0 },
                onSelectionChange: { selectedText = $0 },
                onCommandClick: { line, char in
                    if openWikiLink(line: line, character: char) { return }
                    Task { await jumpToDefinition(line: line, character: char) }
                },
                onHover: { line, char in
                    Task { await showHover(line: line, character: char) }
                },
                onRequestCompletion: { line, char, prefix in
                    Task { await requestCompletions(line: line, character: char, prefix: prefix) }
                },
                onRequestSignatureHelp: { line, char in
                    Task {
                        if let text = await lspBridge.requestSignatureHelp(line: line, character: char) {
                            postToEditor(.ueShowSignature, text)
                        }
                    }
                },
                onGutterClick: { line in toggleBreakpoint(line: line + 1) },
                onDiffMarkerClick: { line in Task { await showChangeMenu(line: line) } },
                onLightbulbClick: { _ in Task { await showCodeActions() } },
                onRunClick: { line in runRunnable(atLine: line) },
                onCodeLensClick: { line in runCodeLens(atLine: line) },
                codeLensText: codeLensLines,
                documentPath: selectedFile,
                isSecondary: secondary
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// "Project › folder › file.swift" for the editor header.
    var breadcrumb: String {
        guard let selectedFile else { return documentTitle }
        if !currentProjectPath.isEmpty, selectedFile.hasPrefix(currentProjectPath + "/") {
            let relative = String(selectedFile.dropFirst(currentProjectPath.count + 1))
            let project = (currentProjectPath as NSString).lastPathComponent
            return ([project] + relative.split(separator: "/").map(String.init)).joined(separator: " › ")
        }
        return (selectedFile as NSString).abbreviatingWithTildeInPath
    }

    var statusBar: some View {
        EditorStatusBar(
            cursor: cursor,
            lineCount: editorContent.utf16.reduce(1) { $1 == 10 ? $0 + 1 : $0 },
            characterCount: editorContent.count,
            errors: lspBridge.counts.errors + (lintDiagnostics + packLintDiagnostics).filter { $0.severity == .error }.count,
            warnings: lspBridge.counts.warnings + (lintDiagnostics + packLintDiagnostics).filter { $0.severity == .warning }.count,
            diagnosticMessage: diagnosticAtCursor?.message,
            lspStatus: hasOpenDocument ? lspBridge.status.label : "",
            languageName: FileIcons.languageName(for: editorLanguageId),
            indentation: editorInsertSpaces ? "Spaces: \(editorTabWidth)" : "Tab Size: \(editorTabWidth)",
            fileFormat: activeFileFormat,
            canChangeFormat: selectedFile.map { !Self.isUntitled($0) } ?? false,
            onLineEnding: setLineEnding,
            onConvertEncoding: convertEncoding(to:),
            onReopenWithEncoding: reopen(with:),
            isSaved: isSaved,
            hasDocument: hasOpenDocument,
            blame: blameText,
            blameDetails: blameDetails,
            showsBlameDetails: showsBlameDetails,
            onShowBlameDetails: showBlameDetailsPopover,
            onHideBlameDetails: { showsBlameDetails = false },
            goal: writingGoalText,
            onGoToLine: goToLine,
            onShowProblems: jumpToFirstProblem,
            vim: vimStatus
        )
    }

    /// "350 / 1,000 words (35 %)" for documents with a `goal:` in their front matter.
    var writingGoalText: String? {
        guard TextEditing.DocumentKind.from(languageId: editorLanguageId) == .markdown,
              let goal = WritingGoal.goal(in: editorContent) else { return nil }
        return WritingGoal.progressText(words: WritingGoal.wordCount(editorContent), goal: goal)
    }

    /// Moves the caret to the first error (else warning) of the open file.
    func jumpToFirstProblem() {
        let sorted = allDiagnostics.sorted { lhs, rhs in
            if (lhs.severity == .error) != (rhs.severity == .error) { return lhs.severity == .error }
            return lhs.range.start.line < rhs.range.start.line
        }
        if let first = sorted.first {
            scrollEditorToLine(first.range.start.line)
        }
    }

    /// The inspector: Preview or AI Chat, chosen with a segmented control (it is closed from the toolbar or menu).
    var inspectorContent: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $rightPanelTab) {
                ForEach(RightPanelTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.icon).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, 6)

            Divider()

            switch rightPanelTab {
            case .preview:
                previewContent
            case .chat:
                ChatUIView(
                    store: chatStore,
                    editorState: editorContextSnapshot(),
                    onInsertCode: { code in
                        postToEditor(.ueInsertText, code)
                    }
                )
            }
        }
    }

    /// The rendered document: compiled PDF for LaTeX, HTML for everything else.
    var previewContent: some View {
        VStack(spacing: 0) {
            previewToolbar
            Divider()
            if isLaTeXFile {
                latexPreviewPane
            } else {
                htmlPreview
            }
        }
    }

    var htmlPreview: some View {
        LiveReloadPreview(
            html: renderedPreviewHTML,
            baseURL: documentDirectory,
            file: selectedFile,
            zoom: previewZoomScale,
            scrollSync: previewScrollSync,
            findRequest: previewFindRequest,
            handle: previewHandle,
            onFindResult: { found in previewFindFailed = !found }
        )
    }

    /// The folder of the open file (relative links and images in the preview).
    var documentDirectory: URL? {
        selectedFile.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
    }

    /// Find, Pages, zoom, print and the separate preview window.
    var previewToolbar: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            TextField("Find in Preview", text: $previewFindText, prompt: Text("Find in Preview"))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 200)
                .onSubmit { findInPreview(backwards: NSEvent.modifierFlags.contains(.shift)) }
                .onChange(of: previewFindText) { _ in previewFindFailed = false }
                .overlay(alignment: .trailing) {
                    if previewFindFailed {
                        Image(systemName: "exclamationmark.circle")
                            .foregroundStyle(.red)
                            .padding(.trailing, 6)
                            .accessibilityLabel("Not Found")
                    }
                }

            Spacer(minLength: HIGMetrics.tightSpacing)

            if supportsPages {
                IconToggle("Show as Pages", systemImage: "doc.text", isOn: $previewPages)
            }
            ControlGroup {
                IconButton("Zoom Out", systemImage: "minus.magnifyingglass", shortcut: "⌃⌘-") {
                    previewZoomScale = max(previewZoomScale - 0.1, 0.5)
                }
                Button("\(Int((previewZoomScale * 100).rounded()))%") { previewZoomScale = 1 }
                    .monospacedDigit()
                    .help("Actual Size (⌃⌘0)")
                    .accessibilityLabel("Zoom \(Int((previewZoomScale * 100).rounded())) percent, reset to actual size")
                IconButton("Zoom In", systemImage: "plus.magnifyingglass", shortcut: "⌃⌘=") {
                    previewZoomScale = min(previewZoomScale + 0.1, 3)
                }
            }
            .fixedSize()
            IconButton("Print Preview…", systemImage: "printer") { printPreview() }
            IconButton(detachedPreview == nil ? "Open Preview in New Window" : "Close Preview Window",
                       systemImage: detachedPreview == nil ? "macwindow.on.rectangle" : "macwindow.badge.plus",
                       shortcut: "⌥⇧⌘P") { toggleDetachedPreview() }
        }
        .controlSize(.small)
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 5)
        .background(.bar)
    }

    /// Markdown and LaTeX can be shown as pages.
    var supportsPages: Bool {
        let language = editorLanguageId?.lowercased() ?? ""
        return PreviewRenderer.markdownLanguages.contains(language) || PreviewRenderer.latexLanguages.contains(language)
    }

    func findInPreview(backwards: Bool = false) {
        let text = previewFindText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        previewFindRequest = PreviewFindRequest(text: text, backwards: backwards)
    }

    /// Prints what the preview shows (the system print panel also saves as PDF).
    func printPreview() {
        // Without a visible preview (source layout, code files) the source itself is printed.
        guard isPreviewShown, let webView = previewHandle.webView else {
            postToEditor(.uePrintSource)
            return
        }
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        if let window = webView.window {
            operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operation.run()
        }
    }

    /// The bottom area: Console, Terminal, Git and Debug, chosen with a segmented control.
    var outputPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Picker("Area", selection: $bottomPanelTab) {
                    ForEach(BottomPanelTab.allCases) { tab in
                        Label(tab.rawValue, systemImage: tab.icon).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if bottomPanelTab == .console {
                    IconButton("Clear Console", systemImage: "trash") { consoleOutput.removeAll() }
                        .disabled(consoleOutput.isEmpty)
                }
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, 5)
            .background(.bar)

            Divider()

            // The shells belong to `terminalSessions`, so switching to another tab (or Build and Run showing the
            // console) keeps them and what runs in them alive.
            if bottomPanelTab == .terminal {
                TerminalTabsView(sessions: terminalSessions, workingDirectory: terminalWorkingDirectory)
            } else {
                bottomPanelContent
                    .background(Color(nsColor: .textBackgroundColor))
            }
        }
    }

    /// The bottom panel's tabs other than the terminal.
    @ViewBuilder var bottomPanelContent: some View {
            switch bottomPanelTab {
            case .console:
                consoleView
            case .terminal:
                EmptyView()
            case .repl:
                replEnvironmentPane
            case .notebook:
                notebookPane
            case .results:
                resultsPane
            case .git:
                GitPanelView(repositoryPath: currentProjectPath)
                    .id(currentProjectPath)
            case .debug:
                DebugPanelView(controller: debugController, frames: debugFrames, isPaused: isDebugPaused,
                               pauseCount: debugPauseCount,
                               onStart: startDebugging, onStop: stopDebugging, onStep: debugStep,
                               onSelectFrame: { frame in
                                   if let path = frame.source?.path { openFile(path, atLine: max(0, frame.line - 1)) }
                               })
            }
    }

    var terminalWorkingDirectory: String? {
        terminalDirectory ?? (currentProjectPath.isEmpty ? nil : currentProjectPath)
    }

    var consoleView: some View {
        Group {
            if consoleOutput.isEmpty {
                ContentUnavailableView("No Output", systemImage: "text.alignleft",
                                       description: Text("Build and run output appears here."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(consoleOutput.indices, id: \.self) { index in
                                ConsoleLineView(line: ConsoleLine(consoleOutput[index]),
                                                fontSize: CGFloat(consoleFontSize))
                                    .id("console-\(index)")
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: consoleOutput.count) { _ in
                        guard let lastIndex = consoleOutput.indices.last else { return }
                        proxy.scrollTo("console-\(lastIndex)", anchor: .bottom)
                    }
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    var documentTitle: String {
        if let selectedFile { return URL(fileURLWithPath: selectedFile).lastPathComponent }
        return tabItems.first(where: { $0.id == activeTabId })?.title ?? "Untitled"
    }

    /// The open file relative to the project root (file tree highlight).
    var activeFileRelativePath: String? {
        guard let selectedFile, !currentProjectPath.isEmpty, selectedFile.hasPrefix(currentProjectPath + "/") else { return nil }
        return String(selectedFile.dropFirst(currentProjectPath.count + 1))
    }

    /// First diagnostic on the current cursor line, prioritizing errors.
    var diagnosticAtCursor: Diagnostic? {
        let onLine = allDiagnostics.filter {
            $0.range.start.line <= cursorLine && cursorLine <= $0.range.end.line
        }
        if let err = onLine.first(where: { $0.severity == .error }) {
            return err
        }
        return onLine.first
    }

    var isLaTeXFile: Bool {
        let lang = editorLanguageId?.lowercased() ?? ""
        return lang == "latex" || lang == "tex" || selectedFile?.lowercased().hasSuffix(".tex") == true
    }

    /// Compiled PDF of the current `.tex` file (math, TikZ, images, emoji
    /// via LuaLaTeX); falls back to the compiler log on failure.
    var latexPreviewPane: some View {
        ZStack {
            if let pdf = latexPDFURL {
                LaTeXPreviewView(pdfPath: pdf, selectedPage: 0, onPageCountChanged: nil,
                                 onInverseSearch: { page, x, y in latexInverseSearch(page: page, x: x, y: y) },
                                 syncTarget: latexSyncTarget, syncToken: latexSyncToken)
                    .id(latexRevision)
            }
            if latexPDFURL == nil {
                // Without a TeX installation (or while the first compile runs) the document is shown as converted
                // HTML; the compiler log is one click away.
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Image(systemName: latexCompiling ? "hourglass" : "info.circle")
                        Text(latexCompiling ? "Compiling with LaTeX…" : "Approximate preview (no PDF from LaTeX yet)")
                        Spacer()
                        if !latexLog.isEmpty {
                            Button("Show Log") { showLaTeXLog = true }
                                .buttonStyle(.link)
                                .popover(isPresented: $showLaTeXLog) {
                                    ScrollView {
                                        Text(latexLog)
                                            .font(.callout.monospaced())
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding()
                                    }
                                    .frame(width: 520, height: 360)
                                }
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    Divider()
                    htmlPreview
                }
            }
        }
        .task(id: editorContent) {
            guard isLaTeXFile else { return }
            try? await Task.sleep(nanoseconds: 700_000_000) // debounce typing
            if Task.isCancelled { return }
            latexCompiling = true
            let target = latexCompileTarget()
            do {
                let result = try await LaTeXCompiler.compile(source: target.source, in: target.directory)
                // A newer edit (or another document) started its own compile: this result is stale.
                if Task.isCancelled { return }
                latexTexURL = result.texURL
                latexRootPath = target.rootPath
                collectLaTeXIssues(result, rootPath: target.rootPath, directory: target.directory)
                if let pdf = result.pdfURL {
                    latexPDFURL = pdf
                    latexRevision += 1
                    latexLog = ""
                } else {
                    latexLog = result.log
                }
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                latexLog = error.localizedDescription
            }
            latexCompiling = false
        }
        .onChange(of: selectedFile) { _ in
            // The compiled PDF belongs to the previous document.
            latexPDFURL = nil
            latexLog = ""
        }
    }

    struct InlayHintKey: Equatable {
        var text: String
        var file: String?
        var enabled: Bool
    }

    struct LintKey: Equatable {
        var text: String
        var languageId: String?
        var enabled: Bool
        /// Settings › Editor › Style check (prose only).
        var style = false
    }

    /// Language-server diagnostics plus the structure checks and the language pack's linter.
    var allDiagnostics: [Diagnostic] { lspBridge.diagnostics + lintDiagnostics + packLintDiagnostics }

    /// Everything the preview depends on; a change re-renders it.
    struct PreviewRenderKey: Equatable {
        var text: String
        var languageId: String?
        var options: PreviewRenderer.Options
        var revision: Int
    }

    var previewRenderKey: PreviewRenderKey {
        PreviewRenderKey(text: editorContent, languageId: editorLanguageId, options: previewOptions,
                         revision: previewRevision)
    }

    var previewOptions: PreviewRenderer.Options {
        PreviewRenderer.Options(
            isDark: isDarkAppearance,
            mathEnabled: previewMath,
            codeHighlighting: previewCodeHighlighting,
            fontSize: previewFontSize,
            baseDirectory: documentDirectory,
            calc: calcInPreview ? calcOptions : nil,
            pages: previewPages && supportsPages ? pageLayout : nil,
            fileExtension: selectedFile.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        )
    }

    /// The preview HTML for the current text, rendered now (exports and the detached preview window).
    var previewHTML: String {
        renderedPreviewHTML.isEmpty
            ? PreviewRenderer.document(text: editorContent, languageId: editorLanguageId, options: previewOptions)
            : renderedPreviewHTML
    }

    /// Walk the in-memory project tree and collect every file in a
    /// flat list. The Quick Open sheet ranks/filters this list.
    func flattenedProjectFiles() -> [ProjectFile] {
        guard let root = projectRoot else { return [] }
        var out: [ProjectFile] = []
        var stack: [ProjectNode] = [root]
        while let node = stack.popLast() {
            switch node {
            case .file(let file):
                if !file.isHidden { out.append(file) }
            case .folder(let folder):
                if !folder.isHidden { stack.append(contentsOf: folder.children) }
            }
        }
        return out
    }

    /// Opens the Settings window.
    func showPreferences() {
        openSettings()
    }

    /// Ask the LSP server for completions at `(line, character)` and
    /// post the response back to the text view via the
    /// `.ueShowCompletions` notification. Empty results dismiss any
    /// visible popup.
    func requestCompletions(line: Int, character: Int, prefix: String) async {
        let items = await lspBridge.requestCompletion(line: line, character: character)
        await MainActor.run {
            postToEditor(.ueShowCompletions, items)
        }
    }

    /// Refresh the gutter diff markers for the currently-open file
    /// against HEAD. Called after file open and after save. Silent on
    /// any error (not every file is in a repo).
    func refreshDiffMarkers() async {
        guard let path = selectedFile, !currentProjectPath.isEmpty else {
            await MainActor.run { diffMarkers = [:] }
            return
        }
        let relPath: String = {
            if path.hasPrefix(currentProjectPath + "/") {
                return String(path.dropFirst(currentProjectPath.count + 1))
            }
            return (path as NSString).lastPathComponent
        }()

        let backend = ProcessGitBackend()
        do {
            let isRepo = try await backend.isRepository(at: currentProjectPath)
            guard isRepo else {
                await MainActor.run { diffMarkers = [:] }
                return
            }
            let diff = try await backend.getDiffForFile(
                repositoryPath: currentProjectPath,
                filePath: relPath,
                oldRevision: nil,
                newRevision: nil
            )
            let markers = Self.markers(from: diff)
            await MainActor.run { diffMarkers = markers }
        } catch {
            await MainActor.run { diffMarkers = [:] }
        }
    }

    /// Walk the hunks of a unified diff and emit per-line markers for
    /// the *new* side of the diff (since that's what's visible in the
    /// editor).
    static func markers(from fileDiff: FileDiff) -> [Int: DiffMarker] {
        var out: [Int: DiffMarker] = [:]
        for hunk in fileDiff.hunks {
            var newLine = hunk.newStartLine // 1-based
            // Collect added / removed sequences per hunk so we can
            // classify a remove-then-add pair as "modified".
            var i = 0
            while i < hunk.lines.count {
                let line = hunk.lines[i]
                switch line.type {
                case .context:
                    newLine += 1
                    i += 1
                case .removed:
                    // Look ahead for a following added line → modified.
                    if i + 1 < hunk.lines.count, hunk.lines[i + 1].type == .added {
                        out[newLine - 1] = .modified
                        newLine += 1
                        i += 2
                    } else {
                        // Pure deletion — mark the line above (or first)
                        out[max(newLine - 1, 0) - (newLine > 1 ? 1 : 0)] = .deleted
                        i += 1
                    }
                case .added:
                    out[newLine - 1] = .added
                    newLine += 1
                    i += 1
                case .hunkHeader:
                    i += 1
                }
            }
        }
        return out
    }

    /// Hover → LSP textDocument/hover → show popover. Driven by the
    /// `.ueShowHover` notification so the text view can attach the
    /// popover at the actual hover position.
    func showHover(line: Int, character: Int) async {
        guard let text = await lspBridge.requestHover(line: line, character: character),
              !text.isEmpty else { return }
        await MainActor.run {
            postToEditor(.ueShowHover, text)
        }
    }

    /// Cmd-click → LSP go-to-definition. Opens the target file (if
    /// different from the current one) and scrolls the editor to the
    /// target line.
    func jumpToDefinition(line: Int, character: Int) async {
        guard let target = await lspBridge.requestDefinition(line: line, character: character) else {
            await MainActor.run {
                consoleOutput.append("ℹ️ No definition found at the clicked position")
            }
            return
        }

        await MainActor.run {
            consoleOutput.append("→ \(URL(fileURLWithPath: target.path).lastPathComponent):\(target.line + 1)")
        }

        if target.path != selectedFile {
            // Open the target file, then scroll once it lands.
            await MainActor.run { pendingScrollLine = target.line }
            await loadFileAsync(at: target.path)
        } else {
            await MainActor.run { scrollEditorToLine(target.line) }
        }
    }

    /// Scroll the embedded NSTextView so the given 0-based line is
    /// visible and the caret is positioned at its start.
    func scrollEditorToLine(_ line: Int) {
        postToEditor(.ueScrollToLine, line)
    }

}

#endif
