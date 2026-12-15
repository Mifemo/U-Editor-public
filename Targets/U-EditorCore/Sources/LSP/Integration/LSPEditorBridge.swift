import Foundation

/// Connects the editor view to a language server. Owns the
/// `LSPServerManager` for the active project, opens documents,
/// streams text changes (debounced), and republishes diagnostics for
/// the active file to SwiftUI on the main actor.
///
/// Every language with a server entry in `LanguageRegistry` is supported; the server executable is looked up by
/// `ServerConfig` (PATH, common folders, `xcrun` for sourcekit-lsp). A missing server shows "No <language> server".
@MainActor
final class LSPEditorBridge: ObservableObject {

    /// Connection state of the language server for the active file; `label` is the text shown in the status bar.
    enum Status: Equatable, Sendable {
        case idle
        case starting(String)
        case running(String)
        case unavailable(String)
        case error(String)

        var label: String {
            switch self {
            case .idle: return "LSP off"
            case .starting(let lang): return "Starting \(lang) LSP…"
            case .running(let lang): return "\(lang) LSP"
            case .unavailable(let lang): return "No \(lang) server"
            case .error(let msg): return "LSP error: \(msg)"
            }
        }
    }

    @Published private(set) var diagnostics: [Diagnostic] = []
    @Published private(set) var counts = DiagnosticCounts(diagnostics: [])
    /// Counts per file path (not URI) for all files the language
    /// servers have reported on this session. Used by the sidebar to
    /// badge files with errors/warnings.
    @Published private(set) var countsByPath: [String: DiagnosticCounts] = [:]
    @Published private(set) var status: Status = .idle

    // Internal (not private) so the "depth" requests in LSPEditorBridge+Depth.swift can use them.
    var serverManager: LSPServerManager?
    private var diagnosticsManager: DiagnosticsManager?
    /// The diagnostics observer is installed once per project; each language server is listened to separately.
    private var diagnosticsObserverInstalled = false
    private var listeningLanguages: Set<String> = []
    var currentURI: String?
    var currentLanguage: String?
    private var currentVersion: Int = 0
    private var changeDebouncer: Task<Void, Never>?
    private var projectRoot: String?
    /// Languages whose server already got the handler for `workspace/applyEdit`.
    private var requestHandlerLanguages: Set<String> = []

    /// Applies an edit the server asks for with `workspace/applyEdit` (set by the editor window); returns whether it
    /// was applied.
    var applyEditHandler: (@MainActor (WorkspaceEdit) -> Bool)?

    /// Points the bridge at a project folder. Creates a fresh `LSPServerManager`/`DiagnosticsManager` and resets all per-file state; calling it again with the same path is a no-op.
    func setProjectRoot(_ path: String) {
        guard !path.isEmpty, path != projectRoot else { return }
        projectRoot = path
        serverManager = LSPServerManager(rootPath: path)
        if let sm = serverManager {
            diagnosticsManager = DiagnosticsManager(serverManager: sm)
        }
        diagnosticsObserverInstalled = false
        listeningLanguages = []
        requestHandlerLanguages = []
        currentURI = nil
        currentLanguage = nil
        diagnostics = []
        counts = DiagnosticCounts(diagnostics: [])
        countsByPath = [:]
    }

    /// Open `path` in the language server. Idempotent on the same
    /// file. If no server can be found for `language`, the bridge
    /// switches to `.unavailable` and silently no-ops thereafter.
    func openFile(path: String, content: String, language: String?) async {
        guard let language, supports(language) else {
            status = .idle
            currentURI = nil
            currentLanguage = nil
            diagnostics = []
            counts = DiagnosticCounts(diagnostics: [])
            return
        }

        if serverManager == nil {
            let parent = (path as NSString).deletingLastPathComponent
            setProjectRoot(parent)
        }

        guard let serverManager = serverManager,
              let diag = diagnosticsManager else { return }

        let uri = URL(fileURLWithPath: path).absoluteString

        // Close previously open file from the server's perspective.
        if let previous = currentURI, previous != uri {
            await sendDidClose(uri: previous)
        }

        currentURI = uri
        currentLanguage = language
        currentVersion = 1
        diagnostics = []
        counts = DiagnosticCounts(diagnostics: [])
        status = .starting(language)

        do {
            let server = try await serverManager.serverForLanguage(language)

            if !diagnosticsObserverInstalled {
                let captureURI: @Sendable (DiagnosticCollection) -> Void = { [weak self] collection in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        // Track per-file counts for the sidebar.
                        if let path = URL(string: collection.fileURI)?.path {
                            if collection.diagnostics.isEmpty {
                                self.countsByPath.removeValue(forKey: path)
                            } else {
                                self.countsByPath[path] = collection.counts
                            }
                        }
                        // Update the foreground editor only for the active file.
                        if collection.fileURI == self.currentURI {
                            self.diagnostics = collection.diagnostics
                            self.counts = collection.counts
                        }
                    }
                }
                await diag.subscribe(captureURI)
                diagnosticsObserverInstalled = true
            }
            if !listeningLanguages.contains(language) {
                try await diag.startListening(for: language)
                listeningLanguages.insert(language)
            }
            if !requestHandlerLanguages.contains(language) {
                requestHandlerLanguages.insert(language)
                await server.setRequestHandler(for: "workspace/applyEdit") { [weak self] params in
                    guard let self else { return .object(["applied": .bool(false)]) }
                    return await self.handleServerEdit(params)
                }
            }

            let params = DidOpenParams(
                textDocument: TextDocumentItem(uri: uri, languageId: language, version: 1, text: content)
            )
            try await server.notify(method: "textDocument/didOpen", params: params)
            status = .running(language)
        } catch let LSPServerError.serverNotFound(name) {
            status = .unavailable(name)
        } catch let LSPServerError.languageNotSupported(lang) {
            status = .unavailable(lang)
        } catch {
            status = .error(error.localizedDescription)
        }
    }

    /// Stream a content change to the language server. Coalesces
    /// rapid edits with a 400ms debounce so we don't flood
    /// sourcekit-lsp on every keystroke.
    func updateFile(content: String) {
        guard let uri = currentURI, let language = currentLanguage else { return }
        changeDebouncer?.cancel()
        changeDebouncer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await self?.sendDidChange(uri: uri, language: language, content: content)
        }
    }

    /// Sends the text to the server now instead of after the typing pause, for a request that must see the latest text
    /// (organize imports, fix all, a refactoring right after an edit).
    func flushChanges(content: String) async {
        changeDebouncer?.cancel()
        guard let uri = currentURI, let language = currentLanguage else { return }
        await sendDidChange(uri: uri, language: language, content: content)
    }

    /// Tell the language server the file was saved on disk. Some
    /// servers (sourcekit-lsp included) run a slower, build-aware
    /// diagnostic pass on didSave that they don't do on didChange.
    func didSave(content: String) async {
        guard let uri = currentURI, let language = currentLanguage else { return }
        guard let serverManager = serverManager else { return }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DidSaveParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                text: content
            )
            try await server.notify(method: "textDocument/didSave", params: params)
        } catch {
            // ignore
        }
    }

    /// Request code actions (quickfixes, refactors) for the line at `line`, optionally only of the given kinds
    /// (`only`, e.g. `["quickfix"]`). Sourcekit-lsp returns fixes scoped to the diagnostics currently active in
    /// the range.
    func requestCodeActions(line: Int, only: [String]? = nil) async -> [CodeAction] {
        // Build a range that covers the whole line so the server
        // catches diagnostics on either end of the position.
        let range = LSPRangeShape(
            start: Position(line: line, character: 0),
            end: Position(line: line + 1, character: 0)
        )
        let lineDiagnostics = diagnostics
            .filter { $0.range.start.line <= line && line <= $0.range.end.line }
            .map { WireDiagnostic(from: $0) }
        return await requestCodeActions(range: range, diagnostics: lineDiagnostics, only: only, timeout: nil)
    }

    /// Code actions for a selected range (refactorings such as Extract Function work on a selection), optionally
    /// only of the given kinds.
    func requestCodeActions(selection range: LSPRangeShape, only: [String]? = nil) async -> [CodeAction] {
        let overlapping = diagnostics
            .filter { diagnostic in
                let start = diagnostic.range.start
                let end = diagnostic.range.end
                let startsBeforeEnd = (start.line, start.character) <= (range.end.line, range.end.character)
                let endsAfterStart = (end.line, end.character) >= (range.start.line, range.start.character)
                return startsBeforeEnd && endsAfterStart
            }
            .map { WireDiagnostic(from: $0) }
        return await requestCodeActions(range: range, diagnostics: overlapping, only: only, timeout: nil)
    }

    /// Code actions of one `source.*` kind (`source.organizeImports`, `source.fixAll`) for the whole document, which
    /// ends at `end`. `timeout` (seconds) keeps a slow server from holding up a save.
    func requestSourceActions(kind: String, end: Position, timeout: UInt64? = nil) async -> [CodeAction] {
        let range = LSPRangeShape(start: Position(line: 0, character: 0), end: end)
        let context = kind == "source.fixAll" ? diagnostics.map { WireDiagnostic(from: $0) } : []
        return await requestCodeActions(range: range, diagnostics: context, only: [kind], timeout: timeout)
    }

    private func requestCodeActions(range: LSPRangeShape, diagnostics: [WireDiagnostic], only: [String]?,
                                    timeout: UInt64?) async -> [CodeAction] {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = CodeActionParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                range: range,
                context: CodeActionContext(diagnostics: diagnostics, only: only)
            )
            let response: CodeActionResponse = try await server.request(
                method: "textDocument/codeAction",
                params: params,
                timeout: timeout
            )
            return response.actions
        } catch {
            return []
        }
    }

    /// Search workspace-level symbols matching `query`. Returns
    /// empty if no LSP server is running or it doesn't support
    /// workspace symbols.
    func searchWorkspaceSymbols(_ query: String) async -> [WorkspaceSymbol] {
        guard let serverManager = serverManager,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = WorkspaceSymbolParams(query: query)
            let response: WorkspaceSymbolResponse = try await server.request(
                method: "workspace/symbol",
                params: params
            )
            return SymbolRanking.sorted(response.symbols, query: query)
        } catch {
            return []
        }
    }

    /// Request completion items at `(line, character)`. Returns at
    /// most `limit` items; the bridge does no client-side filtering —
    /// the UI is expected to filter by current prefix.
    func requestCompletion(line: Int, character: Int, limit: Int = 60) async -> [CompletionItem] {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DefinitionParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                position: Position(line: line, character: character)
            )
            let response: CompletionResponse = try await server.request(
                method: "textDocument/completion",
                params: params
            )
            return Array(response.items.prefix(limit))
        } catch {
            return []
        }
    }

    /// Request hover info for `(line, character)`. Returns the
    /// stitched-together text from the server's response, or nil if
    /// nothing's available.
    func requestHover(line: Int, character: Int) async -> String? {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return nil }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DefinitionParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                position: Position(line: line, character: character)
            )
            let response: HoverResponse = try await server.request(
                method: "textDocument/hover",
                params: params
            )
            return response.text
        } catch {
            return nil
        }
    }

    /// Request the definition for `(line, character)` in the active
    /// file. Returns the first valid target location, or nil if the
    /// server has nothing to offer (or the LSP feature isn't wired
    /// for this language).
    func requestDefinition(line: Int, character: Int) async -> DefinitionTarget? {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return nil }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DefinitionParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                position: Position(line: line, character: character)
            )
            let response: DefinitionResponse = try await server.request(
                method: "textDocument/definition",
                params: params
            )
            return response.firstTarget
        } catch {
            return nil
        }
    }

    /// Every reference to the symbol at `(line, character)` in the active file, including its declaration.
    func requestReferences(line: Int, character: Int) async -> [LocationTarget] {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = ReferenceParams(
                textDocument: TextDocumentIdentifier(uri: uri),
                position: Position(line: line, character: character),
                context: ReferenceParams.Context(includeDeclaration: true)
            )
            let response: LocationsResponse = try await server.request(method: "textDocument/references", params: params)
            return response.locations
        } catch {
            return []
        }
    }

    /// The edits that rename the symbol at `(line, character)` to `newName` across the project (nil if the server
    /// can't rename there). Throws the server's error message, e.g. "not a symbol".
    func requestRename(line: Int, character: Int, newName: String) async throws -> WorkspaceEdit? {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return nil }
        let server = try await serverManager.serverForLanguage(language)
        let params = RenameParams(
            textDocument: TextDocumentIdentifier(uri: uri),
            position: Position(line: line, character: character),
            newName: newName
        )
        let response: WorkspaceEditResponse = try await server.request(method: "textDocument/rename", params: params)
        return response.edit
    }

    /// The symbols of the active file (classes, functions, …) as a tree; empty without a server.
    func requestDocumentSymbols() async -> [SymbolNode] {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            struct Params: Codable { let textDocument: TextDocumentIdentifier }
            let response: DocumentSymbolResponse = try await server.request(
                method: "textDocument/documentSymbol", params: Params(textDocument: TextDocumentIdentifier(uri: uri)))
            return response.symbols
        } catch {
            return []
        }
    }

    /// The signature of the call at `(line, character)` with the active parameter in bold (Markdown), or nil.
    func requestSignatureHelp(line: Int, character: Int) async -> String? {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return nil }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DefinitionParams(textDocument: TextDocumentIdentifier(uri: uri),
                                          position: Position(line: line, character: character))
            let response: SignatureHelpResponse = try await server.request(method: "textDocument/signatureHelp", params: params)
            return response.text
        } catch {
            return nil
        }
    }

    /// Inlay hints (inferred types, parameter names) for lines `startLine…endLine` of the active file.
    func requestInlayHints(startLine: Int, endLine: Int) async -> [InlayHint] {
        guard let serverManager = serverManager,
              let uri = currentURI,
              let language = currentLanguage else { return [] }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = InlayHintParams(textDocument: TextDocumentIdentifier(uri: uri),
                                         range: LSPRangeShape(start: Position(line: max(0, startLine), character: 0),
                                                              end: Position(line: endLine + 1, character: 0)))
            let response: InlayHintResponse = try await server.request(method: "textDocument/inlayHint", params: params)
            return response.hints
        } catch {
            return []
        }
    }

    /// True when a language server is attached to the active file.
    var hasActiveServer: Bool { currentURI != nil && currentLanguage != nil && serverManager != nil }

    /// Sends `didClose` for the active document and clears the current file state.
    func closeCurrentFile() async {
        if let uri = currentURI {
            await sendDidClose(uri: uri)
            currentURI = nil
            currentLanguage = nil
            diagnostics = []
            counts = DiagnosticCounts(diagnostics: [])
        }
    }

    // MARK: - Private

    /// Sends the full new text with an incremented version number (full-document sync).
    private func sendDidChange(uri: String, language: String, content: String) async {
        guard let serverManager = serverManager else { return }
        currentVersion += 1
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DidChangeParams(
                textDocument: VersionedTextDocumentIdentifier(uri: uri, version: currentVersion),
                contentChanges: [TextDocumentContentChangeEvent(text: content)]
            )
            try await server.notify(method: "textDocument/didChange", params: params)
        } catch {
            // Swallow — the user shouldn't see a banner because of a
            // transient LSP glitch.
        }
    }

    /// Notifies the server that the document is closed.
    private func sendDidClose(uri: String) async {
        guard let serverManager = serverManager, let language = currentLanguage else { return }
        do {
            let server = try await serverManager.serverForLanguage(language)
            let params = DidCloseParams(textDocument: TextDocumentIdentifier(uri: uri))
            try await server.notify(method: "textDocument/didClose", params: params)
        } catch {
            // ignore
        }
    }

    /// Languages that have a language server entry in `LanguageRegistry` (Swift, Python, TypeScript, Go, Rust, ...).
    /// Whether the server is actually installed is only known when it is started (`.unavailable` if not).
    private func supports(_ language: String) -> Bool {
        LanguageRegistry.findLanguage(language)?.isSupported ?? false
    }
}
