import Foundation

// Wire-level request/response types used by `LSPEditorBridge` (document sync, definition, code actions,
// workspace symbols, completion, hover) and the helpers that convert them to the app models.

// MARK: - LSP wire types

/// Wire form of `LSPTextDocumentItem` for `didOpen`.
struct TextDocumentItem: Codable {
    let uri: String
    let languageId: String
    let version: Int
    let text: String
}

/// Wire form of a document identifier (uri).
struct TextDocumentIdentifier: Codable {
    let uri: String
}

/// Document uri plus the monotonically increasing version.
struct VersionedTextDocumentIdentifier: Codable {
    let uri: String
    let version: Int
}

/// Full-text change event (no range).
struct TextDocumentContentChangeEvent: Codable {
    let text: String
}

/// `textDocument/didOpen` payload.
struct DidOpenParams: Codable {
    let textDocument: TextDocumentItem
}

/// `textDocument/didChange` payload.
struct DidChangeParams: Codable {
    let textDocument: VersionedTextDocumentIdentifier
    let contentChanges: [TextDocumentContentChangeEvent]
}

/// `textDocument/didClose` payload.
struct DidCloseParams: Codable {
    let textDocument: TextDocumentIdentifier
}

/// `textDocument/didSave` payload.
struct DidSaveParams: Codable {
    let textDocument: TextDocumentIdentifier
    let text: String?
}

/// A zero-based line/character position.
struct Position: Codable, Hashable {
    let line: Int
    let character: Int
}

/// `textDocument/definition` request parameters.
struct DefinitionParams: Codable {
    let textDocument: TextDocumentIdentifier
    let position: Position
}

/// A resolved go-to-definition target — file path + 0-based line.
struct DefinitionTarget: Sendable, Equatable {
    let path: String
    let line: Int
    let character: Int
}

/// The LSP spec allows the server to return any of:
///   - a single `Location`
///   - an array of `Location`
///   - an array of `LocationLink`
///   - null
/// `DefinitionResponse` accepts all four and surfaces the first
/// usable target via `firstTarget`.
struct DefinitionResponse: Decodable {
    let firstTarget: DefinitionTarget?

    /// Decodes an LSP `Location` (uri + range).
    private struct WireLocation: Decodable {
        let uri: String
        let range: WireRange
    }
    /// Decodes an LSP `LocationLink` (targetUri + target range).
    private struct WireLocationLink: Decodable {
        let targetUri: String
        let targetRange: WireRange
        let targetSelectionRange: WireRange?
    }
    /// Decodes an LSP range, tolerating missing fields.
    private struct WireRange: Decodable {
        let start: Position
    }

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            firstTarget = nil
            return
        }
        if let single = try? container.decode(WireLocation.self) {
            firstTarget = Self.makeTarget(uri: single.uri, position: single.range.start)
            return
        }
        if let locations = try? container.decode([WireLocation].self), let first = locations.first {
            firstTarget = Self.makeTarget(uri: first.uri, position: first.range.start)
            return
        }
        if let links = try? container.decode([WireLocationLink].self), let first = links.first {
            let pos = first.targetSelectionRange?.start ?? first.targetRange.start
            firstTarget = Self.makeTarget(uri: first.targetUri, position: pos)
            return
        }
        firstTarget = nil
    }

    /// Builds a `DefinitionTarget` from a file uri and position, or nil for non-file uris.
    private static func makeTarget(uri: String, position: Position) -> DefinitionTarget? {
        guard let path = URL(string: uri)?.path, !path.isEmpty else { return nil }
        return DefinitionTarget(path: path, line: position.line, character: position.character)
    }
}

/// `workspace/symbol` request parameters.
struct WorkspaceSymbolParams: Codable {
    let query: String
}

// MARK: - Code actions

/// Position-pair range used in code-action params. (Separate from the
/// `LSPRange` model already in `LSPModels.swift` to keep the bridge's
/// wire schema self-contained.)
struct LSPRangeShape: Codable, Hashable {
    let start: Position
    let end: Position
}

/// Diagnostic as sent back to the server inside a code-action context.
struct WireDiagnostic: Codable {
    let range: LSPRangeShape
    let severity: Int?
    let message: String
    let source: String?

    init(from diag: Diagnostic) {
        self.range = LSPRangeShape(
            start: Position(line: diag.range.start.line, character: diag.range.start.character),
            end: Position(line: diag.range.end.line, character: diag.range.end.character)
        )
        self.severity = diag.severity.rawValue
        self.message = diag.message
        self.source = diag.source
    }
}

/// Diagnostics that a code-action request should address.
struct CodeActionContext: Codable {
    let diagnostics: [WireDiagnostic]
    let only: [String]?
}

/// `textDocument/codeAction` request parameters.
struct CodeActionParams: Codable {
    let textDocument: TextDocumentIdentifier
    let range: LSPRangeShape
    let context: CodeActionContext
}

/// Simplified code action for the UI. An action carries an `edit`, a `command` for the server to run, or neither
/// (then `data` lets `codeAction/resolve` fill the edit in later).
struct CodeAction: Sendable, Identifiable, Hashable {
    let id = UUID()
    let title: String
    let kind: String?
    let isPreferred: Bool
    let edit: WorkspaceEdit?
    /// The command to run after the edit (or instead of it) with `workspace/executeCommand`.
    var command: LSPCommand? = nil
    /// The action as the server sent it: `codeAction/resolve` needs it back unchanged.
    var raw: AnyCodable? = nil
    /// Why the action can't run right now (the server marked it `disabled`); nil for a usable action.
    var disabledReason: String? = nil

    static func == (lhs: CodeAction, rhs: CodeAction) -> Bool { lhs.id == rhs.id }
    /// Hashes by identity (`id`), consistent with `==`.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// True when the action can be applied without asking the server to resolve it first.
    var isReady: Bool { edit != nil || command != nil }

    /// Quick fixes and preferred actions (what a light bulb in the gutter stands for), not plain refactorings.
    var isQuickFix: Bool {
        isPreferred || kind == nil || (kind ?? "").hasPrefix("quickfix")
    }
}

/// A WorkspaceEdit minimal enough to apply: per-file lists of
/// TextEdits (range + newText). We ignore documentChanges with
/// versioning since sourcekit-lsp returns plain `changes` for our
/// inputs.
struct WorkspaceEdit: Sendable, Hashable {
    let changes: [String: [CodeActionTextEdit]]
}

/// A single replace edit (range + new text) extracted from a code action.
struct CodeActionTextEdit: Sendable, Hashable {
    let range: LSPRangeShape
    let newText: String
}

/// Decodes a `(Command | CodeAction)[]` response. Actions with an edit, a command or `data` to resolve are kept.
struct CodeActionResponse: Decodable {
    let actions: [CodeAction]

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            actions = []
            return
        }
        let raws = (try? container.decode([AnyCodable].self)) ?? []
        actions = raws.compactMap { CodeAction(raw: $0) }
    }
}

/// `CodeAction | null` (the answer of `codeAction/resolve`).
struct CodeActionResolveResponse: Decodable {
    let action: CodeAction?

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            action = nil
            return
        }
        action = (try? container.decode(AnyCodable.self)).flatMap { CodeAction(raw: $0) }
    }
}

extension CodeAction {
    /// Decodes a code action literal or a bare command; nil when it has neither an edit, a command nor `data`.
    init?(raw: AnyCodable) {
        guard let data = try? JSONEncoder().encode(raw),
              let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return nil }
        var command: LSPCommand?
        switch wire.command {
        case .string(let name)?:
            // A bare `Command`: title, command and arguments sit at the top level.
            command = LSPCommand(title: wire.title, command: name, arguments: wire.arguments)
        case .object?:
            // A code action's own `command` member.
            if let commandData = wire.command.flatMap({ try? JSONEncoder().encode($0) }) {
                command = try? JSONDecoder().decode(LSPCommand.self, from: commandData)
            }
        default:
            break
        }
        let edit = wire.edit?.edit
        guard edit != nil || command != nil || wire.data != nil else { return nil }
        self.init(title: wire.title, kind: wire.kind, isPreferred: wire.isPreferred ?? false, edit: edit,
                  command: command, raw: raw, disabledReason: wire.disabled?.reason)
    }

    /// The fields of a `CodeAction` (or `Command`) that the editor uses.
    private struct Wire: Decodable {
        let title: String
        let kind: String?
        let isPreferred: Bool?
        let edit: WorkspaceEditResponse?
        let command: AnyCodable?
        let arguments: [AnyCodable]?
        let data: AnyCodable?
        let disabled: Disabled?

        struct Disabled: Decodable { let reason: String }
    }
}

/// Applies an array of LSP TextEdits to a source string. Edits are
/// applied in reverse-position order so earlier offsets stay valid
/// while later ones mutate the buffer.
enum LSPEditApplier {
    /// Applies edits to `source` and returns the result. Edits are applied back to front so earlier offsets stay valid.
    static func apply(edits: [CodeActionTextEdit], to source: String) -> String {
        // Sort edits descending by start position so we can splice
        // back-to-front without invalidating later edits' offsets.
        let sorted = edits.sorted { a, b in
            if a.range.start.line != b.range.start.line {
                return a.range.start.line > b.range.start.line
            }
            return a.range.start.character > b.range.start.character
        }
        var lines = source.components(separatedBy: "\n")
        for edit in sorted {
            let s = edit.range.start
            let e = edit.range.end
            guard s.line >= 0, s.line < lines.count else { continue }

            if s.line == e.line {
                var line = lines[s.line]
                let startIdx = utf16Index(of: s.character, in: line)
                let endIdx = max(startIdx, utf16Index(of: e.character, in: line))
                line.replaceSubrange(startIdx..<endIdx, with: edit.newText)
                lines[s.line] = line
            } else if e.line < lines.count {
                let startLine = lines[s.line]
                let endLine = lines[e.line]
                let startIdx = utf16Index(of: s.character, in: startLine)
                let endIdx = utf16Index(of: e.character, in: endLine)
                let stitched = String(startLine[..<startIdx]) + edit.newText + String(endLine[endIdx...])
                lines.removeSubrange(s.line...e.line)
                let inserted = stitched.components(separatedBy: "\n")
                lines.insert(contentsOf: inserted, at: s.line)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// The index of UTF-16 unit `offset` of `line` (LSP positions count UTF-16 units), clamped to the line.
    private static func utf16Index(of offset: Int, in line: String) -> String.Index {
        let units = line.utf16
        return units.index(units.startIndex, offsetBy: min(max(offset, 0), units.count))
    }
}

/// Resolved workspace symbol with the bits the UI needs to display
/// and navigate to it.
struct WorkspaceSymbol: Sendable, Identifiable, Hashable {
    let id = UUID()
    let name: String
    let containerName: String?
    let kindLabel: String
    let path: String
    let line: Int
    let character: Int

    static func == (lhs: WorkspaceSymbol, rhs: WorkspaceSymbol) -> Bool { lhs.id == rhs.id }
    /// Hashes by identity (`id`), consistent with `==`.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Decodes the LSP workspace/symbol response. Accepts both the
/// classic `SymbolInformation[]` shape and the LSP 3.17+ `WorkspaceSymbol[]`.
struct WorkspaceSymbolResponse: Decodable {
    let symbols: [WorkspaceSymbol]

    private struct WireRange: Decodable {
        let start: Position
    }

    /// Some servers return a `Location`, others (3.17+) return a
    /// thinner `{ uri }`-only `OptionalLocation`. We handle both.
    private struct WireLocation: Decodable {
        let uri: String
        let range: WireRange?
    }

    /// Decodes a workspace symbol response entry.
    private struct WireSymbol: Decodable {
        let name: String
        let containerName: String?
        let kind: Int?
        let location: WireLocation
    }

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            symbols = []
            return
        }
        if let wires = try? container.decode([WireSymbol].self) {
            symbols = wires.compactMap { Self.convert($0) }
            return
        }
        symbols = []
    }

    /// Maps a decoded symbol to the app model, dropping entries without a file location.
    private static func convert(_ wire: WireSymbol) -> WorkspaceSymbol? {
        guard let path = URL(string: wire.location.uri)?.path else { return nil }
        let pos = wire.location.range?.start ?? Position(line: 0, character: 0)
        return WorkspaceSymbol(
            name: wire.name,
            containerName: wire.containerName,
            kindLabel: kindLabel(for: wire.kind),
            path: path,
            line: pos.line,
            character: pos.character
        )
    }

    /// Human readable name for an LSP `SymbolKind` number (e.g. 12 -> "Function").
    private static func kindLabel(for kind: Int?) -> String {
        // SymbolKind from LSP spec.
        switch kind {
        case 1: return "file"
        case 2: return "module"
        case 3: return "namespace"
        case 4: return "package"
        case 5: return "class"
        case 6: return "method"
        case 7: return "property"
        case 8: return "field"
        case 9: return "constructor"
        case 10: return "enum"
        case 11: return "interface"
        case 12: return "function"
        case 13: return "variable"
        case 14: return "constant"
        case 15: return "string"
        case 16: return "number"
        case 17: return "boolean"
        case 18: return "array"
        case 19: return "object"
        case 20: return "key"
        case 21: return "null"
        case 22: return "enum member"
        case 23: return "struct"
        case 24: return "event"
        case 25: return "operator"
        case 26: return "type parameter"
        default: return ""
        }
    }
}

/// A simplified completion item — what the UI needs without the
/// 80% of LSP fields we don't render. `insertText` falls back to
/// `label` when absent.
struct CompletionItem: Sendable, Identifiable, Hashable {
    let id = UUID()
    let label: String
    let detail: String?
    let kindLabel: String
    let insertText: String

    static func == (lhs: CompletionItem, rhs: CompletionItem) -> Bool { lhs.id == rhs.id }
    /// Hashes by identity (`id`), consistent with `==`.
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Decodes either `CompletionItem[]` or `{ items: CompletionItem[] }`.
struct CompletionResponse: Decodable {
    let items: [CompletionItem]

    /// Decodes one completion item.
    private struct WireItem: Decodable {
        let label: String
        let detail: String?
        let kind: Int?
        let insertText: String?
    }
    /// Decodes the `CompletionList` form of a completion response (items + isIncomplete).
    private struct WireList: Decodable {
        let items: [WireItem]
    }

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            items = []
            return
        }
        if let array = try? container.decode([WireItem].self) {
            items = array.map { Self.convert($0) }
            return
        }
        if let list = try? container.decode(WireList.self) {
            items = list.items.map { Self.convert($0) }
            return
        }
        items = []
    }

    /// Maps a decoded completion item to the app model (insert text falls back to the label).
    private static func convert(_ wire: WireItem) -> CompletionItem {
        CompletionItem(
            label: wire.label,
            detail: wire.detail,
            kindLabel: kindLabel(for: wire.kind),
            insertText: wire.insertText ?? wire.label
        )
    }

    /// Translate LSP CompletionItemKind ints to short labels.
    private static func kindLabel(for kind: Int?) -> String {
        switch kind {
        case 1: return "text"
        case 2: return "method"
        case 3: return "function"
        case 4: return "constructor"
        case 5: return "field"
        case 6: return "variable"
        case 7: return "class"
        case 8: return "interface"
        case 9: return "module"
        case 10: return "property"
        case 11: return "unit"
        case 12: return "value"
        case 13: return "enum"
        case 14: return "keyword"
        case 15: return "snippet"
        case 16: return "color"
        case 17: return "file"
        case 18: return "reference"
        case 19: return "folder"
        case 20: return "enumMember"
        case 21: return "constant"
        case 22: return "struct"
        case 23: return "event"
        case 24: return "operator"
        case 25: return "typeParameter"
        default: return ""
        }
    }
}

/// Decodes the various shapes LSP servers use for hover responses.
struct HoverResponse: Decodable {
    let text: String?

    /// Decodes `{kind, value}` markup (hover contents).
    private struct MarkupContent: Decodable { let kind: String?; let value: String }

    /// Decodes the value from its serialized form.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            text = nil
            return
        }
        // Try { contents: <something> }
        if let wrapper = try? container.decode(Wrapper.self) {
            text = wrapper.flattened
            return
        }
        text = nil
    }

    /// Decodes the `contents` field of a hover response, which may be a string, markup or array.
    private struct Wrapper: Decodable {
        let flattened: String?

        /// Maps Swift property names to their serialized (JSON) keys.
        private enum CodingKeys: String, CodingKey { case contents }

        /// Decodes the value from its serialized form.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            // `contents` can be: MarkupContent | MarkedString | MarkedString[]
            // MarkedString itself can be a String or { language, value }.
            if let markup = try? container.decode(MarkupContent.self, forKey: .contents) {
                flattened = markup.value.trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
            if let string = try? container.decode(String.self, forKey: .contents) {
                flattened = string.trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
            if let labeled = try? container.decode(LabeledMarkedString.self, forKey: .contents) {
                flattened = labeled.value.trimmingCharacters(in: .whitespacesAndNewlines)
                return
            }
            if let array = try? container.decode([MarkedStringEntry].self, forKey: .contents) {
                let joined = array.compactMap { $0.text }.joined(separator: "\n\n")
                flattened = joined.isEmpty ? nil : joined
                return
            }
            flattened = nil
        }
    }

    /// Decodes the legacy `{language, value}` marked string.
    private struct LabeledMarkedString: Decodable {
        let language: String?
        let value: String
    }

    /// One element of an array-form hover: plain string or labeled marked string.
    private struct MarkedStringEntry: Decodable {
        let text: String?

        /// Decodes the value from its serialized form.
        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let s = try? single.decode(String.self) {
                text = s
                return
            }
            if let labeled = try? single.decode(LabeledMarkedString.self) {
                text = labeled.value
                return
            }
            text = nil
        }
    }
}

// MARK: - References and rename

/// `textDocument/references` request parameters.
struct ReferenceParams: Codable {
    struct Context: Codable { let includeDeclaration: Bool }
    let textDocument: TextDocumentIdentifier
    let position: Position
    let context: Context
}

/// `textDocument/rename` request parameters.
struct RenameParams: Codable {
    let textDocument: TextDocumentIdentifier
    let position: Position
    let newName: String
}

/// A location in a file (references): path, 0-based line and the UTF-16 range on that line.
struct LocationTarget: Sendable, Hashable {
    let path: String
    let line: Int
    let startCharacter: Int
    let endCharacter: Int
}

/// `Location[] | null` (references).
struct LocationsResponse: Decodable {
    let locations: [LocationTarget]

    private struct WireRange: Decodable { let start: Position; let end: Position }
    private struct WireLocation: Decodable { let uri: String; let range: WireRange }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard !container.decodeNil(), let wires = try? container.decode([WireLocation].self) else {
            locations = []
            return
        }
        locations = wires.compactMap { wire in
            guard let path = URL(string: wire.uri)?.path, !path.isEmpty else { return nil }
            let end = wire.range.end.line == wire.range.start.line ? wire.range.end.character : wire.range.start.character
            return LocationTarget(path: path, line: wire.range.start.line, startCharacter: wire.range.start.character,
                                  endCharacter: end)
        }
    }
}

/// `WorkspaceEdit | null` (rename): both the `changes` and the `documentChanges` forms; file create/rename/delete
/// operations in `documentChanges` are skipped.
struct WorkspaceEditResponse: Decodable {
    let edit: WorkspaceEdit?

    private struct WireEdit: Decodable { let range: LSPRangeShape; let newText: String }
    private struct WireDocument: Decodable { let uri: String }
    private struct WireDocumentEdit: Decodable { let textDocument: WireDocument; let edits: [WireEdit] }
    /// Decodes a `documentChanges` entry, or nothing for file operations.
    private struct LossyDocumentEdit: Decodable {
        let value: WireDocumentEdit?
        init(from decoder: Decoder) throws { value = try? WireDocumentEdit(from: decoder) }
    }
    private struct Wire: Decodable {
        let changes: [String: [WireEdit]]?
        let documentChanges: [LossyDocumentEdit]?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard !container.decodeNil(), let wire = try? container.decode(Wire.self) else {
            edit = nil
            return
        }
        var changes: [String: [CodeActionTextEdit]] = [:]
        for (uri, edits) in wire.changes ?? [:] {
            changes[uri, default: []] += edits.map { CodeActionTextEdit(range: $0.range, newText: $0.newText) }
        }
        for entry in wire.documentChanges ?? [] {
            guard let documentEdit = entry.value else { continue }
            changes[documentEdit.textDocument.uri, default: []] +=
                documentEdit.edits.map { CodeActionTextEdit(range: $0.range, newText: $0.newText) }
        }
        edit = changes.isEmpty ? nil : WorkspaceEdit(changes: changes)
    }
}

// MARK: - Document symbols

/// `DocumentSymbol[] | SymbolInformation[] | null`, as a symbol tree.
struct DocumentSymbolResponse: Decodable {
    let symbols: [SymbolNode]

    private struct WireRange: Decodable { let start: Position; let end: Position }
    private struct WireSymbol: Decodable {
        let name: String
        let kind: Int
        let range: WireRange
        let selectionRange: WireRange
        let children: [WireSymbol]?
    }
    private struct WireLocation: Decodable { let range: WireRange }
    private struct WireInformation: Decodable {
        let name: String
        let kind: Int
        let location: WireLocation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            symbols = []
        } else if let tree = try? container.decode([WireSymbol].self) {
            symbols = tree.map(Self.node)
        } else if let flat = try? container.decode([WireInformation].self) {
            symbols = SymbolTree.nested(flat.map {
                SymbolNode(name: $0.name, kind: SymbolNode.Kind(rawValue: $0.kind) ?? .object,
                           startLine: $0.location.range.start.line, endLine: $0.location.range.end.line,
                           selectionLine: $0.location.range.start.line)
            })
        } else {
            symbols = []
        }
    }

    private static func node(_ wire: WireSymbol) -> SymbolNode {
        SymbolNode(name: wire.name, kind: SymbolNode.Kind(rawValue: wire.kind) ?? .object,
                   startLine: wire.range.start.line, endLine: wire.range.end.line,
                   selectionLine: wire.selectionRange.start.line, children: (wire.children ?? []).map(node))
    }
}

// MARK: - Signature help

/// `SignatureHelp | null`: the active signature as text, with the active parameter in bold (Markdown).
struct SignatureHelpResponse: Decodable {
    let text: String?

    private enum ParameterLabel: Decodable {
        case text(String), offsets(Int, Int)
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) { self = .text(text); return }
            let pair = try container.decode([Int].self)
            guard pair.count == 2 else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "label") }
            self = .offsets(pair[0], pair[1])
        }
    }
    private struct WireParameter: Decodable { let label: ParameterLabel }
    private struct WireSignature: Decodable {
        let label: String
        let parameters: [WireParameter]?
        let activeParameter: Int?
    }
    private struct Wire: Decodable {
        let signatures: [WireSignature]
        let activeSignature: Int?
        let activeParameter: Int?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard !container.decodeNil(), let wire = try? container.decode(Wire.self), !wire.signatures.isEmpty else {
            text = nil
            return
        }
        let signature = wire.signatures[min(max(wire.activeSignature ?? 0, 0), wire.signatures.count - 1)]
        text = Self.render(label: signature.label, parameters: signature.parameters?.map(\.label) ?? [],
                           active: signature.activeParameter ?? wire.activeParameter)
    }

    /// `label` with the active parameter wrapped in `**`.
    private static func render(label: String, parameters: [ParameterLabel], active: Int?) -> String {
        guard let active, active >= 0, active < parameters.count else { return label }
        let ns = label as NSString
        let range: NSRange
        switch parameters[active] {
        case .offsets(let start, let end):
            guard start >= 0, end <= ns.length, start < end else { return label }
            range = NSRange(location: start, length: end - start)
        case .text(let text):
            range = ns.range(of: text)
            guard range.location != NSNotFound else { return label }
        }
        return ns.replacingCharacters(in: range, with: "**" + ns.substring(with: range) + "**")
    }
}

// MARK: - Inlay hints

/// A type or parameter-name hint the language server wants shown inside the code (`textDocument/inlayHint`).
struct InlayHint: Equatable, Sendable {
    let line: Int
    let character: Int
    let label: String
    /// Draw a space before / after the label.
    let paddingLeft: Bool
    let paddingRight: Bool

    /// The hints of each line as one text drawn after the line (in column order), keyed by 0-based line.
    static func lineSummaries(_ hints: [InlayHint], limit: Int = 120) -> [Int: String] {
        var result: [Int: String] = [:]
        for (line, lineHints) in Dictionary(grouping: hints, by: \.line) {
            let labels = lineHints.sorted { $0.character < $1.character }
                .map { $0.label.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !labels.isEmpty else { continue }
            var text = labels.joined(separator: "  ")
            if text.count > limit { text = String(text.prefix(limit - 1)) + "…" }
            result[line] = text
        }
        return result
    }
}

/// `textDocument/inlayHint` parameters: the document and the range to annotate.
struct InlayHintParams: Codable {
    let textDocument: TextDocumentIdentifier
    let range: LSPRangeShape
}

/// `InlayHint[] | null`; labels may be a string or a list of parts.
struct InlayHintResponse: Decodable {
    let hints: [InlayHint]

    private enum Label: Decodable {
        case text(String), parts([Part])
        struct Part: Decodable { let value: String }
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) { self = .text(text) }
            else { self = .parts(try container.decode([Part].self)) }
        }
        var text: String {
            switch self {
            case .text(let text): return text
            case .parts(let parts): return parts.map(\.value).joined()
            }
        }
    }
    private struct Wire: Decodable {
        let position: Position
        let label: Label
        let paddingLeft: Bool?
        let paddingRight: Bool?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard !container.decodeNil(), let wires = try? container.decode([Wire].self) else {
            hints = []
            return
        }
        hints = wires.map {
            InlayHint(line: $0.position.line, character: $0.position.character, label: $0.label.text,
                      paddingLeft: $0.paddingLeft ?? false, paddingRight: $0.paddingRight ?? false)
        }
    }
}
