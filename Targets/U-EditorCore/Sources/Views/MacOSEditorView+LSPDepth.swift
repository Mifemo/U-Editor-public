import SwiftUI
#if os(macOS)
import AppKit

/// Menu and palette commands that go through the language server of the active file.
enum LanguageServerCommand: String {
    case peekDefinition, peekReferences, callHierarchy, typeHierarchy, organizeImports, fixAll, refactor
}

/// What happened when a code action ran.
enum CodeActionOutcome {
    /// Changes were made; `newText` is the open document afterwards when the action edited it.
    case applied(String, newText: String?)
    case unchanged
    /// The server has no such action for this file.
    case unavailable
    case failed(String)
}

/// The language-server features beyond completion and navigation: the light bulb and Show Code Actions, Organize
/// Imports and Fix All (also on save), Peek Definition and References, call and type hierarchy, semantic
/// highlighting, code lens, and the values of a paused program.
extension MacOSEditorView {
    /// What a background task depends on: the text, the file and whether its feature is on.
    struct ServerWorkKey: Equatable {
        var text: String
        var file: String?
        var enabled: Bool
    }

    /// What the light bulb depends on: the caret line, the text size and the problems.
    struct LightbulbKey: Equatable {
        var file: String?
        var line: Int
        var size: Int
        var problems: Int
        var enabled: Bool
    }

    /// What the inline values depend on: the file and the pauses of the debugger.
    struct DebugValuesKey: Equatable {
        var file: String?
        var pauseCount: Int
        var paused: Bool
    }

    /// Adds the language-server tasks and panels to the window content. Split off `body` to keep its modifier chain
    /// small for the type checker.
    func withLSPDepth<Content: View>(_ content: Content) -> some View {
        content
            .onAppear { lspBridge.applyEditHandler = { edit in applyServerEdit(edit) } }
            .task(id: ServerWorkKey(text: editorContent, file: selectedFile, enabled: semanticTokensEnabled)) {
                await refreshSemanticTokens()
            }
            .task(id: ServerWorkKey(text: editorContent, file: selectedFile, enabled: codeLensEnabled)) {
                await refreshCodeLenses()
            }
            .task(id: LightbulbKey(file: selectedFile, line: cursorLine, size: editorContent.utf8.count,
                                   problems: lspBridge.diagnostics.count, enabled: lightbulbEnabled)) {
                await refreshLightbulb()
            }
            .task(id: DebugValuesKey(file: selectedFile, pauseCount: debugPauseCount, paused: isDebugPaused)) {
                await refreshInlineValues()
            }
            .floatingPalette(isPresented: Binding(get: { peekResults != nil }, set: { if !$0 { peekResults = nil } }),
                             width: 720) {
                if let results = peekResults {
                    PeekView(results: results, onOpen: { path, line in openFile(path, atLine: line) },
                             onClose: { peekResults = nil })
                }
            }
            .floatingPalette(isPresented: Binding(get: { hierarchyModel != nil }, set: { if !$0 { hierarchyModel = nil } }),
                             width: 620) {
                if let model = hierarchyModel {
                    HierarchyView(model: model, onOpen: { path, line in openFile(path, atLine: line) },
                                  onClose: { hierarchyModel = nil })
                }
            }
            .floatingPalette(isPresented: Binding(get: { codeActionItems != nil }, set: { if !$0 { codeActionItems = nil } })) {
                if let actions = codeActionItems {
                    CommandPaletteView(commands: codeActionCommands(actions), prompt: "Choose a Code Action") {
                        codeActionItems = nil
                    }
                }
            }
    }

    /// Runs a menu or palette command.
    func runLanguageServerCommand(_ command: LanguageServerCommand) {
        switch command {
        case .peekDefinition: peekDefinition()
        case .peekReferences: peekReferences()
        case .callHierarchy: showHierarchy(.callers)
        case .typeHierarchy: showHierarchy(.supertypes)
        case .organizeImports: organizeImports()
        case .fixAll: fixAllProblems()
        case .refactor: showRefactorings()
        }
    }

    /// The language-server commands for the command palette (⌥⇧⌘A).
    var languageServerPaletteCommands: [PaletteCommand] {
        [
            PaletteCommand(id: "lsp.codeActions", title: "Show Code Actions", category: "Navigate",
                           shortcut: AppShortcuts.codeActions.display) { Task { await showCodeActions() } },
            PaletteCommand(id: "lsp.peekDefinition", title: AppShortcuts.peekDefinition.title, category: "Navigate",
                           shortcut: AppShortcuts.peekDefinition.display) { peekDefinition() },
            PaletteCommand(id: "lsp.peekReferences", title: AppShortcuts.peekReferences.title, category: "Navigate",
                           shortcut: AppShortcuts.peekReferences.display) { peekReferences() },
            PaletteCommand(id: "lsp.callHierarchy", title: AppShortcuts.callHierarchy.title, category: "Navigate",
                           shortcut: AppShortcuts.callHierarchy.display) { showHierarchy(.callers) },
            PaletteCommand(id: "lsp.typeHierarchy", title: AppShortcuts.typeHierarchy.title, category: "Navigate",
                           shortcut: AppShortcuts.typeHierarchy.display) { showHierarchy(.supertypes) },
            PaletteCommand(id: "lsp.organizeImports", title: AppShortcuts.organizeImports.title, category: "Editor",
                           shortcut: AppShortcuts.organizeImports.display) { organizeImports() },
            PaletteCommand(id: "lsp.fixAll", title: "Fix All Problems", category: "Editor") { fixAllProblems() },
            PaletteCommand(id: "lsp.refactor", title: "Refactor…", category: "Editor") { showRefactorings() },
            PaletteCommand(id: "lsp.bracketColors", title: bracketPairColors ? "Turn Bracket Pair Colors Off" : "Turn Bracket Pair Colors On",
                           category: "View") { bracketPairColors.toggle() },
        ]
    }

    // MARK: Code actions

    /// Navigate ▸ Show Code Actions (⇧⌘A) and a click on the light bulb: lists the actions for the selection, or for
    /// the caret line when nothing is selected. `only` limits the kinds (`["refactor"]` for Refactor…).
    @MainActor
    func showCodeActions(only: [String]? = nil) async {
        let actions: [CodeAction]
        if selectedText.isEmpty {
            actions = await lspBridge.requestCodeActions(line: cursorLine, only: only)
        } else {
            let range = CodeActionList.selectionRange(line: cursor.line, column: cursor.column, selectedText: selectedText)
            actions = await lspBridge.requestCodeActions(selection: range, only: only)
        }
        let usable = actions.filter { $0.disabledReason == nil }
        guard !usable.isEmpty else {
            let what = only == nil ? "code actions" : "refactorings"
            consoleOutput.append("ℹ️ No \(what) available at line \(cursor.line + 1)")
            return
        }
        codeActionItems = usable
    }

    /// Editor ▸ Refactor…: the refactorings of the language server (extract, inline, rewrite) for the selection.
    func showRefactorings() {
        guard requireLanguageServer("Refactor", needsSymbol: false) else { return }
        Task { await showCodeActions(only: ["refactor"]) }
    }

    /// The palette entries for `actions`: quick fixes first, then refactorings and source actions.
    func codeActionCommands(_ actions: [CodeAction]) -> [PaletteCommand] {
        CodeActionList.sorted(actions).map { action in
            PaletteCommand(id: action.id.uuidString, title: action.title, category: Self.categoryTitle(for: action),
                           shortcut: action.isPreferred ? "Preferred" : "") {
                Task { await applyCodeAction(action) }
            }
        }
    }

    private static func categoryTitle(for action: CodeAction) -> String {
        switch CodeActionList.rank(of: action) {
        case 0, 1: return "Quick Fix"
        case 2: return "Refactor"
        case 3: return "Source"
        default: return "Action"
        }
    }

    /// Applies a language-server code action: its edit goes into the open document (undoable, unsaved), other
    /// open tabs and files; its command runs on the server.
    @MainActor
    func applyCodeAction(_ action: CodeAction) async {
        await lspBridge.flushChanges(content: editorContent)
        switch await performCodeAction(action, timeout: nil) {
        case .applied(let summary, _): consoleOutput.append("✓ \(action.title): \(summary)")
        case .unchanged: consoleOutput.append("ℹ️ Code action ‘\(action.title)’ produced no changes")
        case .unavailable: consoleOutput.append("ℹ️ Code action ‘\(action.title)’ is not available")
        case .failed(let message): consoleOutput.append("❌ \(action.title): \(message)")
        }
    }

    /// Runs `action`: resolves it if the server sent it without an edit, applies the edit, then runs the command.
    @MainActor
    func performCodeAction(_ action: CodeAction, timeout: UInt64?) async -> CodeActionOutcome {
        var action = action
        if !action.isReady { action = await lspBridge.resolveCodeAction(action, timeout: timeout) }
        guard action.isReady else { return .unavailable }
        var summary = WorkspaceEditSummary()
        if let edit = action.edit {
            do {
                summary = try applyWorkspaceEdit(edit)
            } catch {
                return .failed(error.localizedDescription)
            }
        }
        if let command = action.command {
            // The server usually answers a command with edits of its own (`workspace/applyEdit`, see `applyServerEdit`).
            serverEditText = nil
            let accepted = await lspBridge.executeCommand(command, timeout: timeout)
            let serverText = serverEditText
            serverEditText = nil
            if !accepted && action.edit == nil { return .failed("The language server couldn’t run “\(command.title)”.") }
            return .applied("ran “\(command.title)”", newText: serverText ?? summary.activeText)
        }
        guard summary.places > 0 else { return .unchanged }
        return .applied("\(summary.places) changes in \(summary.files) files", newText: summary.activeText)
    }

    // MARK: Organize imports, fix all

    func organizeImports() {
        runSourceActionCommand(kind: "source.organizeImports", title: "Organize Imports")
    }

    func fixAllProblems() {
        runSourceActionCommand(kind: "source.fixAll", title: "Fix All Problems")
    }

    private func runSourceActionCommand(kind: String, title: String) {
        guard requireLanguageServer(title, needsSymbol: false) else { return }
        Task { @MainActor in
            let (outcome, _) = await performSourceAction(kind: kind, text: editorContent, timeout: nil)
            switch outcome {
            case .applied(let summary, _): consoleOutput.append("✓ \(title): \(summary)")
            case .unchanged: consoleOutput.append("ℹ️ \(title): nothing to change")
            case .unavailable:
                Alerts.showError("\(title) isn’t available for this file.",
                                 message: "The language server offers no “\(kind)” action here.",
                                 in: windowReference.window)
            case .failed(let message): consoleOutput.append("❌ \(title): \(message)")
            }
        }
    }

    /// Asks the server for the `source.*` action `kind` for the whole document `text` and runs it. Returns the outcome
    /// and the text of the document afterwards, so a second action can start from it.
    @MainActor
    func performSourceAction(kind: String, text: String, timeout: UInt64?) async -> (CodeActionOutcome, String) {
        await lspBridge.flushChanges(content: text)
        let lines = text.components(separatedBy: "\n")
        let end = Position(line: max(0, lines.count - 1), character: (lines.last ?? "").utf16.count)
        let actions = await lspBridge.requestSourceActions(kind: kind, end: end, timeout: timeout)
        guard let action = CodeActionList.sourceAction(in: actions, kind: kind) else { return (.unavailable, text) }
        let outcome = await performCodeAction(action, timeout: timeout)
        if case .applied(_, let newText?) = outcome { return (outcome, newText) }
        return (outcome, text)
    }

    /// True when ⌘S should run the language server's source actions first (Settings › Editor › When Saving).
    var runsCodeActionsOnSave: Bool {
        guard selectedFile != nil, !isViewerDocument, lspBridge.hasActiveServer else { return false }
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: SettingsKey.fixAllOnSave) || defaults.bool(forKey: SettingsKey.organizeImportsOnSave)
    }

    /// Fix All and Organize Imports (as chosen in Settings), then the normal save. Each request waits at most a few
    /// seconds, so a slow server can't hold up the save.
    func runCodeActionsThenSave() {
        guard let file = selectedFile else { return }
        let tabId = activeTabId
        Task { @MainActor in
            let defaults = UserDefaults.standard
            var text = editorContent
            if defaults.bool(forKey: SettingsKey.fixAllOnSave) {
                text = await runSaveAction(kind: "source.fixAll", title: "Fix All", text: text)
            }
            if defaults.bool(forKey: SettingsKey.organizeImportsOnSave) {
                text = await runSaveAction(kind: "source.organizeImports", title: "Organize Imports", text: text)
            }
            // Let the edited text reach the editor before the save reads it.
            DispatchQueue.main.async {
                if activeTabId == tabId, selectedFile == file {
                    saveCurrentFileNow()
                } else {
                    saveStashedBuffer(forPath: file)
                }
            }
        }
    }

    @MainActor
    private func runSaveAction(kind: String, title: String, text: String) async -> String {
        let (outcome, newText) = await performSourceAction(kind: kind, text: text, timeout: 4)
        switch outcome {
        case .applied(let summary, _): consoleOutput.append("✓ \(title) on save: \(summary)")
        case .failed(let message): consoleOutput.append("⚠️ \(title) on save: \(message)")
        case .unchanged, .unavailable: break
        }
        return newText
    }

    /// A `workspace/applyEdit` request of the server (a command such as organize imports sends its edit this way).
    func applyServerEdit(_ edit: WorkspaceEdit) -> Bool {
        do {
            let summary = try applyWorkspaceEdit(edit)
            if let text = summary.activeText { serverEditText = text }
            consoleOutput.append("✓ Applied \(summary.places) changes in \(summary.files) files from the language server")
            return true
        } catch {
            consoleOutput.append("❌ Couldn’t apply the language server’s edit: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Light bulb

    /// Shows the light bulb on the caret line when the server has quick fixes for it (a moment after the caret
    /// stopped moving).
    @MainActor
    func refreshLightbulb() async {
        guard lightbulbEnabled, selectedFile != nil, !isViewerDocument else {
            if lightbulbLine != nil { lightbulbLine = nil }
            return
        }
        if lightbulbLine != nil, lightbulbLine != cursorLine { lightbulbLine = nil }
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !Task.isCancelled, lspBridge.hasActiveServer else { return }
        let line = cursorLine
        let actions = await lspBridge.requestCodeActions(line: line)
        if Task.isCancelled { return }
        let shown: Int? = CodeActionList.showsLightbulb(actions) ? line : nil
        if lightbulbLine != shown { lightbulbLine = shown }
    }

    // MARK: Peek

    /// Navigate ▸ Peek Definition: the definition(s) of the symbol at the caret in a panel, without leaving the file.
    func peekDefinition() {
        guard requireLanguageServer("Peek Definition") else { return }
        let symbol = symbolAtCaret
        let (line, column) = (cursor.line, cursor.column)
        Task { @MainActor in
            let locations = await lspBridge.requestDefinitionTargets(line: line, character: column)
            guard !locations.isEmpty else {
                Alerts.showError("No definition of “\(symbol)” was found.", in: windowReference.window)
                return
            }
            peekResults = PeekResults(title: "Definition of “\(symbol)”", locations: locations,
                                      activePath: selectedFile, activeText: editorContent)
        }
    }

    /// Navigate ▸ Peek References: the references of the symbol at the caret in a panel.
    func peekReferences() {
        guard requireLanguageServer("Peek References") else { return }
        let symbol = symbolAtCaret
        let (line, column) = (cursor.line, cursor.column)
        Task { @MainActor in
            let locations = await lspBridge.requestReferences(line: line, character: column)
            guard !locations.isEmpty else {
                Alerts.showError("No references to “\(symbol)” were found.", in: windowReference.window)
                return
            }
            peekResults = PeekResults(title: "References to “\(symbol)”", locations: locations,
                                      activePath: selectedFile, activeText: editorContent)
        }
    }

    // MARK: Hierarchies

    /// Navigate ▸ Show Call Hierarchy / Show Type Hierarchy for the symbol at the caret.
    func showHierarchy(_ kind: HierarchyKind) {
        let name = kind.isCallHierarchy ? "Call Hierarchy" : "Type Hierarchy"
        guard requireLanguageServer("Show \(name)") else { return }
        let symbol = symbolAtCaret
        let (line, column) = (cursor.line, cursor.column)
        let bridge = lspBridge
        Task { @MainActor in
            let roots = await bridge.requestHierarchyRoots(kind, line: line, character: column)
            guard !roots.isEmpty else {
                Alerts.showError("There is no \(name.lowercased()) for “\(symbol)”.",
                                 message: "The language server doesn’t provide one for this symbol.",
                                 in: windowReference.window)
                return
            }
            let model = HierarchyModel(title: "\(name) of “\(symbol)”", direction: kind, roots: roots) { direction, item in
                await bridge.requestHierarchyChildren(direction, of: item)
            }
            hierarchyModel = model
            await model.start()
        }
    }

    // MARK: Semantic tokens, code lens, inline values

    /// Semantic highlighting: asks the server for the tokens of the whole file a moment after typing pauses and hands
    /// them to the editor as spans (Settings › Editor).
    @MainActor
    func refreshSemanticTokens() async {
        if semanticSpansFile != selectedFile {
            semanticSpansFile = selectedFile
            clearSemanticTokens()
        }
        guard semanticTokensEnabled, let file = selectedFile, !isViewerDocument else {
            clearSemanticTokens()
            return
        }
        try? await Task.sleep(nanoseconds: 700_000_000)
        // A server that is still starting gets a little longer.
        if !lspBridge.hasActiveServer { try? await Task.sleep(nanoseconds: 2_500_000_000) }
        guard !Task.isCancelled, lspBridge.hasActiveServer else { return }
        let text = editorContent
        guard let tokens = await lspBridge.requestSemanticTokens() else { return }
        guard !Task.isCancelled, editorContent == text, selectedFile == file else { return }
        let spans = await Task.detached(priority: .userInitiated) {
            SemanticTokenMapper.spans(data: tokens.data, legend: tokens.legend, text: text)
        }.value
        guard !Task.isCancelled, editorContent == text else { return }
        semanticSpans = spans
        semanticSpansLength = text.utf16.count
        semanticRevision += 1
    }

    private func clearSemanticTokens() {
        guard !semanticSpans.isEmpty else { return }
        semanticSpans = []
        semanticSpansLength = 0
        semanticRevision += 1
    }

    /// Code lens: the titles of the server's lenses ("3 references") after their lines.
    @MainActor
    func refreshCodeLenses() async {
        if codeLensFile != selectedFile {
            codeLensFile = selectedFile
            if !codeLensLines.isEmpty { codeLensLines = [:] }
            if !codeLensCommands.isEmpty { codeLensCommands = [:] }
        }
        guard codeLensEnabled, selectedFile != nil, !isViewerDocument else {
            if !codeLensLines.isEmpty { codeLensLines = [:] }
            if !codeLensCommands.isEmpty { codeLensCommands = [:] }
            return
        }
        try? await Task.sleep(nanoseconds: 900_000_000)
        if !lspBridge.hasActiveServer { try? await Task.sleep(nanoseconds: 2_500_000_000) }
        guard !Task.isCancelled, lspBridge.hasActiveServer else { return }
        let lenses = await lspBridge.requestCodeLenses()
        if Task.isCancelled { return }
        let summaries = CodeLensSummary.lineSummaries(lenses)
        if summaries != codeLensLines { codeLensLines = summaries }
        codeLensCommands = CodeLensSummary.lineCommands(lenses)
    }

    /// A click on a code lens: runs its command with `workspace/executeCommand`; a pop-up menu when the line has
    /// several. The server usually answers with a `workspace/applyEdit` (see `applyServerEdit`).
    @MainActor
    func runCodeLens(atLine line: Int) {
        guard let commands = codeLensCommands[line], !commands.isEmpty else {
            NSSound.beep()
            return
        }
        if commands.count == 1 {
            runCodeLensCommand(commands[0])
            return
        }
        let menu = NSMenu(title: "Code Lens")
        CodeActionMenuTarget.shared.handlers.removeAll()
        for (index, command) in commands.enumerated() {
            let item = NSMenuItem(title: command.title, action: #selector(CodeActionMenuTarget.invoke(_:)), keyEquivalent: "")
            item.tag = index
            item.target = CodeActionMenuTarget.shared
            CodeActionMenuTarget.shared.handlers[index] = { runCodeLensCommand(command) }
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @MainActor
    private func runCodeLensCommand(_ command: LSPCommand) {
        Task { @MainActor in
            let accepted = await lspBridge.executeCommand(command, timeout: 10)
            if accepted {
                consoleOutput.append("✓ Ran “\(command.title)”")
            } else {
                Alerts.showError("The language server couldn’t run “\(command.title)”.",
                                 message: "The command may need a newer server or a saved file.", in: windowReference.window)
            }
        }
    }

    /// While the program is paused: the values of the frame's variables after the lines that use them
    /// (`count = 3, name = "a"`), for the lines just above the current one.
    @MainActor
    func refreshInlineValues() async {
        guard isDebugPaused, let controller = debugController, let frame = debugFrames.first,
              let path = frame.source?.path, path == selectedFile else {
            if !inlineValueLines.isEmpty { inlineValueLines = [:] }
            return
        }
        let current = max(0, frame.line - 1)
        let sourceLines = editorContent.components(separatedBy: "\n")
        let first = max(0, current - 40)
        let values = (try? await controller.inlineValues(frameId: frame.id, sourceLines: sourceLines,
                                                         lines: first..<(current + 1))) ?? []
        if Task.isCancelled { return }
        var byLine: [Int: String] = [:]
        for value in values { byLine[value.line] = value.text }
        if byLine != inlineValueLines { inlineValueLines = byLine }
    }
}
#endif
