import Foundation

// MARK: - JSON-RPC Protocol

/// A JSON-RPC request id: the spec allows numbers and strings. Servers use string ids for their own requests
/// (e.g. `workspace/configuration`); the reply must echo the id exactly as received.
enum JSONRPCID: Codable, Hashable, Sendable {
    case int(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .int(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

/// A JSON-RPC 2.0 envelope. It is a request (`id` + `method`), a notification (`method` only) or a response (`id` + `result`/`error`).
/// Note: `id` is decoded as `Int`; servers that use string ids cannot be decoded.
struct JSONRPCMessage: Codable {
    let jsonrpc: String = "2.0"
    let id: JSONRPCID?
    let method: String?
    let params: AnyCodable?
    let result: AnyCodable?
    let error: JSONRPCError?
}

/// The `error` member of a JSON-RPC response (`code`, human readable `message`, optional `data`).
struct JSONRPCError: Codable {
    let code: Int
    let message: String
    let data: AnyCodable?
}

// MARK: - LSP Protocol

/// Parameters of the `initialize` request: process id, workspace root and the client capabilities we advertise.
struct LSPInitializeRequest: Codable {
    let processId: Int?
    let rootPath: String?
    let rootUri: String?
    let initializationOptions: AnyCodable?
    let capabilities: LSPClientCapabilities
    let trace: String?
    let workspaceFolders: [LSPWorkspaceFolder]?
}

/// Everything this client tells the server it can do (workspace, text document, general and window features).
struct LSPClientCapabilities: Codable {
    let workspace: LSPWorkspaceClientCapabilities?
    let textDocument: LSPTextDocumentClientCapabilities?
    let general: LSPGeneralClientCapabilities?
    let window: LSPWindowClientCapabilities?
    let experimental: AnyCodable?

    init() {
        self.workspace = LSPWorkspaceClientCapabilities()
        self.textDocument = LSPTextDocumentClientCapabilities()
        self.general = LSPGeneralClientCapabilities()
        self.window = LSPWindowClientCapabilities()
        self.experimental = nil
    }
}

/// Workspace-level client capabilities (edits, configuration, symbols, commands, folders).
struct LSPWorkspaceClientCapabilities: Codable {
    let applyEdit: Bool = true
    let workspaceEdit: LSPWorkspaceEditCapabilities?
    let didChangeConfiguration: LSPDidChangeConfigurationCapabilities?
    let didChangeWatchedFiles: LSPDidChangeWatchedFilesCapabilities?
    let symbol: LSPWorkspaceSymbolCapabilities?
    let executeCommand: LSPExecuteCommandCapabilities?
    let workspaceFolders: Bool = true
    let configuration: Bool = true

    init() {
        self.workspaceEdit = LSPWorkspaceEditCapabilities()
        self.didChangeConfiguration = LSPDidChangeConfigurationCapabilities()
        self.didChangeWatchedFiles = LSPDidChangeWatchedFilesCapabilities()
        self.symbol = LSPWorkspaceSymbolCapabilities()
        self.executeCommand = LSPExecuteCommandCapabilities()
    }
}

/// Whether the client supports versioned `documentChanges` in workspace edits.
struct LSPWorkspaceEditCapabilities: Codable {
    let documentChanges: Bool = true
}

/// Dynamic registration support for `workspace/didChangeConfiguration`.
struct LSPDidChangeConfigurationCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Dynamic registration support for `workspace/didChangeWatchedFiles`.
struct LSPDidChangeWatchedFilesCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `workspace/symbol`.
struct LSPWorkspaceSymbolCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `workspace/executeCommand`.
struct LSPExecuteCommandCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Per-feature capabilities for text documents (completion, hover, definition, rename, ...).
struct LSPTextDocumentClientCapabilities: Codable {
    let synchronization: LSPSynchronizationCapabilities?
    let completion: LSPCompletionCapabilities?
    let hover: LSPHoverCapabilities?
    let signatureHelp: LSPSignatureHelpCapabilities?
    let definition: LSPDefinitionCapabilities?
    let typeDefinition: LSPTypeDefinitionCapabilities?
    let implementation: LSPImplementationCapabilities?
    let references: LSPReferencesCapabilities?
    let documentHighlight: LSPDocumentHighlightCapabilities?
    let documentSymbol: LSPDocumentSymbolCapabilities?
    let codeAction: LSPCodeActionCapabilities?
    let codeLens: LSPCodeLensCapabilities?
    let formatting: LSPFormattingCapabilities?
    let rangeFormatting: LSPRangeFormattingCapabilities?
    let onTypeFormatting: LSPOnTypeFormattingCapabilities?
    let rename: LSPRenameCapabilities?
    let publishDiagnostics: LSPPublishDiagnosticsCapabilities?
    let foldingRange: LSPFoldingRangeCapabilities?
    let selectionRange: LSPSelectionRangeCapabilities?
    let semanticTokens: LSPSemanticTokensCapabilities?
    let callHierarchy: LSPCallHierarchyCapabilities?
    let typeHierarchy: LSPTypeHierarchyCapabilities?
    let inlayHint: LSPInlayHintCapabilities?

    init() {
        self.synchronization = LSPSynchronizationCapabilities()
        self.completion = LSPCompletionCapabilities()
        self.hover = LSPHoverCapabilities()
        self.signatureHelp = LSPSignatureHelpCapabilities()
        self.definition = LSPDefinitionCapabilities()
        self.typeDefinition = LSPTypeDefinitionCapabilities()
        self.implementation = LSPImplementationCapabilities()
        self.references = LSPReferencesCapabilities()
        self.documentHighlight = LSPDocumentHighlightCapabilities()
        self.documentSymbol = LSPDocumentSymbolCapabilities()
        self.codeAction = LSPCodeActionCapabilities()
        self.codeLens = LSPCodeLensCapabilities()
        self.formatting = LSPFormattingCapabilities()
        self.rangeFormatting = LSPRangeFormattingCapabilities()
        self.onTypeFormatting = LSPOnTypeFormattingCapabilities()
        self.rename = LSPRenameCapabilities()
        self.publishDiagnostics = LSPPublishDiagnosticsCapabilities()
        self.foldingRange = LSPFoldingRangeCapabilities()
        self.selectionRange = LSPSelectionRangeCapabilities()
        self.semanticTokens = LSPSemanticTokensCapabilities()
        self.callHierarchy = LSPCallHierarchyCapabilities()
        self.typeHierarchy = LSPTypeHierarchyCapabilities()
        self.inlayHint = LSPInlayHintCapabilities()
    }
}

/// Document synchronization capabilities (open/change/save/close notifications).
struct LSPSynchronizationCapabilities: Codable {
    let dynamicRegistration: Bool = true
    let didSave: Bool = true
    let willSave: Bool = true
    let willSaveWaitUntil: Bool = true
}

/// Client support for `textDocument/completion`.
struct LSPCompletionCapabilities: Codable {
    let dynamicRegistration: Bool = true
    let completionItem: LSPCompletionItemCapabilities?

    init() {
        self.completionItem = LSPCompletionItemCapabilities()
    }
}

/// Which completion item features (snippets, markup documentation, ...) the client renders.
struct LSPCompletionItemCapabilities: Codable {
    let snippetSupport: Bool = true
    let commitCharactersSupport: Bool = true
    let documentationFormat: [String] = ["markdown", "plaintext"]
}

/// Client support for `textDocument/hover`.
struct LSPHoverCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/signatureHelp`.
struct LSPSignatureHelpCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/definition`.
struct LSPDefinitionCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/typeDefinition`.
struct LSPTypeDefinitionCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/implementation`.
struct LSPImplementationCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/references`.
struct LSPReferencesCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/documentHighlight`.
struct LSPDocumentHighlightCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/documentSymbol`.
struct LSPDocumentSymbolCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/codeAction`: code action literals (with edits), preferred and disabled actions,
/// `data` for `codeAction/resolve` and lazily resolved edits.
struct LSPCodeActionCapabilities: Codable {
    let dynamicRegistration: Bool = true
    let isPreferredSupport: Bool = true
    let disabledSupport: Bool = true
    let dataSupport: Bool = true
    let codeActionLiteralSupport = LSPCodeActionLiteralSupport()
    let resolveSupport = LSPCodeActionResolveSupport()
}

/// The code action kinds the client understands.
struct LSPCodeActionLiteralSupport: Codable {
    let codeActionKind = LSPCodeActionKindSupport()
}

/// The `valueSet` of code action kinds (quick fixes, refactorings, source actions).
struct LSPCodeActionKindSupport: Codable {
    let valueSet: [String] = [
        "", "quickfix", "refactor", "refactor.extract", "refactor.inline", "refactor.rewrite",
        "source", "source.organizeImports", "source.fixAll",
    ]
}

/// Properties of a code action the client asks the server to fill in with `codeAction/resolve`.
struct LSPCodeActionResolveSupport: Codable {
    let properties: [String] = ["edit"]
}

/// Client support for `textDocument/codeLens`.
struct LSPCodeLensCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/formatting`.
struct LSPFormattingCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/rangeFormatting`.
struct LSPRangeFormattingCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/onTypeFormatting`.
struct LSPOnTypeFormattingCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/rename`.
struct LSPRenameCapabilities: Codable {
    let dynamicRegistration: Bool = true
    let prepareSupport: Bool = true
}

/// Client support for `textDocument/publishDiagnostics` (e.g. related information).
struct LSPPublishDiagnosticsCapabilities: Codable {
    let relatedInformation: Bool = true
}

/// Client support for `textDocument/foldingRange`.
struct LSPFoldingRangeCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/selectionRange`.
struct LSPSelectionRangeCapabilities: Codable {
    let dynamicRegistration: Bool = true
}

/// Client support for `textDocument/semanticTokens` (full documents, relative token encoding).
struct LSPSemanticTokensCapabilities: Codable {
    let dynamicRegistration: Bool = false
    let requests = LSPSemanticTokensRequests()
    let tokenTypes: [String] = SemanticTokenMapper.knownTypes
    let tokenModifiers: [String] = SemanticTokenMapper.knownModifiers
    let formats: [String] = ["relative"]
    let overlappingTokenSupport: Bool = false
    let multilineTokenSupport: Bool = false
}

/// The semantic token requests the client sends (`full` only).
struct LSPSemanticTokensRequests: Codable {
    let full: Bool = true
    let range: Bool = false
}

/// Client support for `textDocument/prepareCallHierarchy`.
struct LSPCallHierarchyCapabilities: Codable {
    let dynamicRegistration: Bool = false
}

/// Client support for `textDocument/prepareTypeHierarchy`.
struct LSPTypeHierarchyCapabilities: Codable {
    let dynamicRegistration: Bool = false
}

/// Client support for `textDocument/inlayHint`.
struct LSPInlayHintCapabilities: Codable {
    let dynamicRegistration: Bool = false
}

/// General client capabilities that are not tied to a document or workspace feature.
struct LSPGeneralClientCapabilities: Codable {
    let regularExpressions: LSPRegularExpressionsCapabilities?
    let markdown: LSPMarkdownCapabilities?

    init() {
        self.regularExpressions = LSPRegularExpressionsCapabilities(version: nil)
        self.markdown = LSPMarkdownCapabilities(version: nil)
    }
}

/// The regular expression engine the client uses (name and version).
struct LSPRegularExpressionsCapabilities: Codable {
    let engine: String = "ECMAScript"
    let version: String?
}

/// The Markdown parser the client uses to render `MarkupContent`.
struct LSPMarkdownCapabilities: Codable {
    let parser: String = "marked"
    let version: String?
}

/// Window capabilities such as work-done progress.
struct LSPWindowClientCapabilities: Codable {
    let workDoneProgress: Bool = true
}

/// A workspace folder (`uri` and display `name`).
struct LSPWorkspaceFolder: Codable {
    let uri: String
    let name: String
}

/// Result of `initialize`: the server capabilities and optional server info.
struct LSPInitializeResponse: Codable {
    let capabilities: LSPServerCapabilities
    let serverInfo: LSPServerInfo?
}

/// The features a server announces. Providers are `AnyCodable` because the spec allows `Bool` or an options object.
struct LSPServerCapabilities: Codable {
    let textDocumentSync: AnyCodable?
    let completionProvider: LSPCompletionOptions?
    let hoverProvider: AnyCodable?
    let definitionProvider: AnyCodable?
    let typeDefinitionProvider: AnyCodable?
    let implementationProvider: AnyCodable?
    let referencesProvider: AnyCodable?
    let documentHighlightProvider: AnyCodable?
    let documentSymbolProvider: AnyCodable?
    let codeActionProvider: AnyCodable?
    let renameProvider: AnyCodable?
    let publishDiagnostics: AnyCodable?
    let workspaceSymbolProvider: AnyCodable?
}

/// Server name and version reported during initialization.
struct LSPServerInfo: Codable {
    let name: String
    let version: String?
}

/// Server completion options (trigger characters, resolve support).
struct LSPCompletionOptions: Codable {
    let triggerCharacters: [String]?
    let allCommitCharacters: [String]?
    let resolveProvider: Bool?
}

// MARK: - Diagnostics

/// A compiler/linter message for a range of a document (severity, code, source, message).
struct LSPDiagnostic: Codable, Identifiable, Equatable {
    let id: UUID = UUID()
    let range: LSPRange
    let severity: Int? // 1 = Error, 2 = Warning, 3 = Information, 4 = Hint
    let code: AnyCodable?
    let source: String?
    let message: String
    let tags: [Int]?
    let relatedInformation: [LSPDiagnosticRelatedInformation]?

    /// Coding keys that map Swift property names to the protocol field names.
    enum CodingKeys: String, CodingKey {
        case range, severity, code, source, message, tags, relatedInformation
    }

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.range = try container.decode(LSPRange.self, forKey: .range)
        self.severity = try container.decodeIfPresent(Int.self, forKey: .severity)
        self.code = try container.decodeIfPresent(AnyCodable.self, forKey: .code)
        self.source = try container.decodeIfPresent(String.self, forKey: .source)
        self.message = try container.decode(String.self, forKey: .message)
        self.tags = try container.decodeIfPresent([Int].self, forKey: .tags)
        self.relatedInformation = try container.decodeIfPresent([LSPDiagnosticRelatedInformation].self, forKey: .relatedInformation)
    }

    /// Encodes the value into its serialized form.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(range, forKey: .range)
        try container.encodeIfPresent(severity, forKey: .severity)
        try container.encodeIfPresent(code, forKey: .code)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encode(message, forKey: .message)
        try container.encodeIfPresent(tags, forKey: .tags)
        try container.encodeIfPresent(relatedInformation, forKey: .relatedInformation)
    }

    /// Diagnostics are equal when range, message, severity and source match (the generated `id` is ignored).
    static func == (lhs: LSPDiagnostic, rhs: LSPDiagnostic) -> Bool {
        lhs.id == rhs.id && lhs.message == rhs.message && lhs.range == rhs.range
    }
}

/// A secondary location that gives context for a diagnostic.
struct LSPDiagnosticRelatedInformation: Codable {
    let location: LSPLocation
    let message: String
}

/// Payload of the `textDocument/publishDiagnostics` notification: all diagnostics currently known for one document.
struct LSPPublishDiagnosticsParams: Codable {
    let uri: String
    let diagnostics: [LSPDiagnostic]
    let version: Int?
}

// MARK: - Common Types

/// A zero-based start/end `LSPPosition` pair (end exclusive).
struct LSPRange: Codable, Equatable {
    let start: LSPPosition
    let end: LSPPosition
}

/// A zero-based line and UTF-16 character offset, as defined by the LSP.
struct LSPPosition: Codable, Equatable {
    let line: Int
    let character: Int
}

/// A `uri` plus a `range` inside that document.
struct LSPLocation: Codable {
    let uri: String
    let range: LSPRange
}

/// A richer location with origin selection range, used by definition-style requests.
struct LSPLocationLink: Codable {
    let originSelectionRange: LSPRange?
    let targetUri: String
    let targetRange: LSPRange
    let targetSelectionRange: LSPRange
}

// MARK: - Hover

/// Parameters of `textDocument/hover` (document and position).
struct LSPHoverParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
}

/// Result of `textDocument/hover`: markup contents and an optional range.
struct LSPHover: Codable {
    let contents: LSPMarkupContent
    let range: LSPRange?
}

/// Text with a markup kind (`plaintext` or `markdown`).
struct LSPMarkupContent: Codable {
    let kind: String // "plaintext" or "markdown"
    let value: String
}

// MARK: - Completion

/// Parameters of `textDocument/completion` (position and trigger context).
struct LSPCompletionParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
    let context: LSPCompletionContext?
}

/// Why completion was triggered (invoked, trigger character, incomplete list).
struct LSPCompletionContext: Codable {
    let triggerKind: Int // 1 = Invoked, 2 = TriggerCharacter, 3 = TriggerForIncompleteCompletions
    let triggerCharacter: String?
}

/// Result of completion: items and whether the list is incomplete.
struct LSPCompletionList: Codable {
    let isIncomplete: Bool
    let items: [LSPCompletionItem]
}

/// One completion proposal (label, kind, detail, documentation, insert text, edit).
struct LSPCompletionItem: Codable {
    let label: String
    let kind: Int? // 1 = Text, 2 = Method, 3 = Function, etc.
    let detail: String?
    let documentation: LSPMarkupContent?
    let sortText: String?
    let filterText: String?
    let insertText: String?
    let insertTextFormat: Int? // 1 = PlainText, 2 = Snippet
    let textEdit: LSPTextEdit?
    let additionalTextEdits: [LSPTextEdit]?
    let commitCharacters: [String]?
    let deprecated: Bool?
    let preselect: Bool?
}

/// Replace `range` with `newText`.
struct LSPTextEdit: Codable {
    let range: LSPRange
    let newText: String
}

// MARK: - Definition

/// Parameters of `textDocument/definition`.
struct LSPDefinitionParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
}

// MARK: - References

/// Parameters of `textDocument/references`.
struct LSPReferenceParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
    let context: LSPReferenceContext
}

/// Whether the declaration itself should be included in reference results.
struct LSPReferenceContext: Codable {
    let includeDeclaration: Bool
}

// MARK: - Rename

/// Parameters of `textDocument/rename` (position and new name).
struct LSPRenameParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
    let newName: String
}

/// A set of edits across documents, as returned by rename and code actions.
struct LSPWorkspaceEdit: Codable {
    let changes: [String: [LSPTextEdit]]?
    let documentChanges: [LSPTextDocumentEdit]?
}

/// Edits for one specific (versioned) document.
struct LSPTextDocumentEdit: Codable {
    let textDocument: LSPVersionedTextDocumentIdentifier
    let edits: [LSPTextEdit]
}

/// A document uri together with its version number.
struct LSPVersionedTextDocumentIdentifier: Codable {
    let uri: String
    let version: Int
}

// MARK: - Code Action

/// Parameters of `textDocument/codeAction` (range and diagnostics context).
struct LSPCodeActionParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let range: LSPRange
    let context: LSPCodeActionContext
}

/// Diagnostics that the requested code actions should address.
struct LSPCodeActionContext: Codable {
    let diagnostics: [LSPDiagnostic]
}

/// A quick fix or refactoring: title, kind, edit and/or command.
struct LSPCodeAction: Codable {
    let title: String
    let kind: String?
    let diagnostics: [LSPDiagnostic]?
    let isPreferred: Bool?
    let disabled: LSPCodeActionDisabled?
    let edit: LSPWorkspaceEdit?
    let command: LSPCommand?
}

/// Reason why a code action is currently unavailable.
struct LSPCodeActionDisabled: Codable {
    let reason: String
}

/// A command identifier plus arguments that the server can execute.
struct LSPCommand: Codable {
    let title: String
    let command: String
    let arguments: [AnyCodable]?
}

// MARK: - Document Symbols

/// Parameters of `textDocument/documentSymbol`.
struct LSPDocumentSymbolParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
}

/// A symbol (name, kind, location, container) as returned by symbol requests.
struct LSPSymbolInformation: Codable {
    let name: String
    let kind: Int
    let deprecated: Bool?
    let location: LSPLocation
    let containerName: String?
}

// MARK: - Text Document

/// Identifies a document by uri.
struct LSPTextDocumentIdentifier: Codable {
    let uri: String
}

/// A document plus a position; the base of many requests.
struct LSPTextDocumentPositionParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let position: LSPPosition
}

/// Payload of `textDocument/didOpen`.
struct LSPDidOpenTextDocumentParams: Codable {
    let textDocument: LSPTextDocumentItem
}

/// A full document as sent on open: uri, language id, version and text.
struct LSPTextDocumentItem: Codable {
    let uri: String
    let languageId: String
    let version: Int
    let text: String
}

/// Payload of `textDocument/didChange`.
struct LSPDidChangeTextDocumentParams: Codable {
    let textDocument: LSPVersionedTextDocumentIdentifier
    let contentChanges: [LSPTextDocumentContentChangeEvent]
}

/// One content change: a ranged edit or, without a range, the full new text.
struct LSPTextDocumentContentChangeEvent: Codable {
    let range: LSPRange?
    let rangeLength: Int?
    let text: String
}

/// Payload of `textDocument/didClose`.
struct LSPDidCloseTextDocumentParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
}

/// Whether the server wants the text included in save notifications.
struct LSPSaveOptions: Codable {
    let includeText: Bool?
}

/// Payload of `textDocument/didSave`.
struct LSPDidSaveTextDocumentParams: Codable {
    let textDocument: LSPTextDocumentIdentifier
    let text: String?
}

// MARK: - Workspace Symbols

/// Parameters of `workspace/symbol` (query string).
struct LSPWorkspaceSymbolParams: Codable {
    let query: String
}

// MARK: - AnyCodable Helper

/// A type-erased JSON value used for the open-ended parts of the protocol (params, results, `data`).
/// Decoding order is null, Bool, Int, Double, String, array, object; use `value` to get a Foundation object.
enum AnyCodable: Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([AnyCodable])
    case object([String: AnyCodable])

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([AnyCodable].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: AnyCodable].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cannot decode AnyCodable")
        }
    }

    /// Encodes the value into its serialized form.
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(bool):
            try container.encode(bool)
        case let .int(int):
            try container.encode(int)
        case let .double(double):
            try container.encode(double)
        case let .string(string):
            try container.encode(string)
        case let .array(array):
            try container.encode(array)
        case let .object(object):
            try container.encode(object)
        }
    }

    var value: Any {
        switch self {
        case .null:
            return NSNull()
        case let .bool(bool):
            return bool
        case let .int(int):
            return int
        case let .double(double):
            return double
        case let .string(string):
            return string
        case let .array(array):
            return array.map { $0.value }
        case let .object(object):
            return object.mapValues { $0.value }
        }
    }
}
