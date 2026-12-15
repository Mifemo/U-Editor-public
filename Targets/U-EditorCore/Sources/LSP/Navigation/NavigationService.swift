import Foundation

// MARK: - Navigation Models

/// A symbol location: file uri and range.
struct LSPSymbolLocation: Sendable {
    let uri: String
    let range: LSPRange
    let containerName: String?
}

/// Hover text and the range it applies to.
struct LSPHoverResponse: Sendable {
    let contents: String
    let range: LSPRange?
}

/// A symbol of one document (name, kind, range, children).
struct LSPDocumentSymbol: Sendable, Identifiable {
    let id: UUID = UUID()
    let name: String
    let kind: LSPSymbolKind
    let range: LSPRange
    let selectionRange: LSPRange
    let detail: String?
    let deprecated: Bool
    let children: [LSPDocumentSymbol]?

    var icon: String {
        kind.icon
    }
}

/// LSP `SymbolKind` numbers (file, class, method, ...).
enum LSPSymbolKind: Int, Sendable {
    case file = 1, module, namespace, package, `class`, method, property, field, constructor, enumeration, interface, function, variable, constant, string, number, boolean, array, object, key, null, enumMember, `struct`, event, `operator`, typeParameter

    var icon: String {
        switch self {
        case .class: return "🔵"
        case .method, .function: return "ƒ"
        case .property, .field, .variable: return "◉"
        case .constant: return "█"
        case .struct: return "▢"
        case .enumeration, .enumMember: return "◈"
        case .interface: return "◇"
        case .namespace, .module, .package: return "📦"
        default: return "◆"
        }
    }
}

/// A symbol found by workspace search.
struct LSPWorkspaceSymbol: Sendable, Identifiable {
    let id: UUID = UUID()
    let name: String
    let kind: LSPSymbolKind
    let location: LSPSymbolLocation
    let containerName: String?
}

/// Result of a rename: edits grouped per file uri.
struct RenameEdit: Sendable {
    let changes: [String: [TextEdit]]
}

/// A single replace edit.
struct TextEdit: Sendable {
    let range: LSPRange
    let newText: String
}

// MARK: - Navigation Service

/// Code navigation on top of the language servers: go to definition, find references, hover, document/workspace symbols and rename.
actor NavigationService {
    private weak var serverManager: LSPServerManager?

    /// Creates a service using `serverManager` to reach the language servers.
    init(serverManager: LSPServerManager? = nil) {
        self.serverManager = serverManager
    }

    // MARK: - Go to Definition

    /// Go to definition of symbol at position
    func definition(
        language: String,
        fileURI: String,
        position: LSPPosition
    ) async throws -> LSPSymbolLocation? {
        guard let server = await getServer(for: language) else { return nil }

        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: fileURI),
            position: position
        )

        let result: AnyCodable = try await server.request(method: "textDocument/definition", params: params)
        return parseDefinitionResult(result)
    }

    // MARK: - Find References

    /// Find all references to symbol at position
    func references(
        language: String,
        fileURI: String,
        position: LSPPosition,
        includeDeclaration: Bool = true
    ) async throws -> [LSPSymbolLocation] {
        guard let server = await getServer(for: language) else { return [] }

        var params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: fileURI),
            position: position
        )

        let result: AnyCodable = try await server.request(method: "textDocument/references", params: params)
        return parseReferencesResult(result)
    }

    // MARK: - Hover Information

    /// Get hover information for symbol at position
    func hover(
        language: String,
        fileURI: String,
        position: LSPPosition
    ) async throws -> LSPHoverResponse? {
        guard let server = await getServer(for: language) else { return nil }

        let params = LSPTextDocumentPositionParams(
            textDocument: LSPTextDocumentIdentifier(uri: fileURI),
            position: position
        )

        let result: AnyCodable = try await server.request(method: "textDocument/hover", params: params)
        return parseHoverResult(result)
    }

    // MARK: - Document Symbols

    /// Get all symbols in document
    func documentSymbols(
        language: String,
        fileURI: String
    ) async throws -> [LSPDocumentSymbol] {
        guard let server = await getServer(for: language) else { return [] }

        let params = LSPDocumentSymbolParams(
            textDocument: LSPTextDocumentIdentifier(uri: fileURI)
        )

        let result: AnyCodable = try await server.request(method: "textDocument/documentSymbol", params: params)
        return parseDocumentSymbols(result)
    }

    // MARK: - Workspace Symbols

    /// Search for symbols in workspace
    func workspaceSymbols(
        language: String,
        query: String
    ) async throws -> [LSPWorkspaceSymbol] {
        guard let server = await getServer(for: language) else { return [] }

        let params = LSPWorkspaceSymbolParams(query: query)
        let result: AnyCodable = try await server.request(method: "workspace/symbol", params: params)

        return parseWorkspaceSymbols(result)
    }

    // MARK: - Rename

    /// Rename symbol at position
    func rename(
        language: String,
        fileURI: String,
        position: LSPPosition,
        newName: String
    ) async throws -> RenameEdit? {
        guard let server = await getServer(for: language) else { return nil }

        let params = LSPRenameParams(
            textDocument: LSPTextDocumentIdentifier(uri: fileURI),
            position: position,
            newName: newName
        )

        let result: AnyCodable = try await server.request(method: "textDocument/rename", params: params)
        return parseRenameResult(result)
    }

    // MARK: - Private

    /// The running server for a language, or nil.
    private func getServer(for language: String) async -> LSPClient? {
        guard let serverManager = serverManager else { return nil }
        return try? await serverManager.serverForLanguage(language)
    }

    /// Parses `Location`, `[Location]` or `[LocationLink]` and returns the first target.
    private func parseDefinitionResult(_ result: AnyCodable) -> LSPSymbolLocation? {
        if let dict = result.value as? [String: Any] {
            return parseLocation(dict)
        } else if let array = result.value as? [[String: Any]], let first = array.first {
            return parseLocation(first)
        }
        return nil
    }

    /// Parses a `[Location]` references result.
    private func parseReferencesResult(_ result: AnyCodable) -> [LSPSymbolLocation] {
        guard let array = result.value as? [[String: Any]] else { return [] }
        return array.compactMap { parseLocation($0) }
    }

    /// Parses hover contents (string, markup or array).
    private func parseHoverResult(_ result: AnyCodable) -> LSPHoverResponse? {
        guard let dict = result.value as? [String: Any] else { return nil }

        var contents = ""
        if let contentsStr = dict["contents"] as? String {
            contents = contentsStr
        } else if let contentsDict = dict["contents"] as? [String: Any] {
            if let value = contentsDict["value"] as? String {
                contents = value
            }
        }

        let rangeDict = dict["range"] as? [String: Any]
        let range = rangeDict.map { parseLSPRange($0) }

        return LSPHoverResponse(contents: contents, range: range)
    }

    /// Parses `DocumentSymbol[]` or `SymbolInformation[]`.
    private func parseDocumentSymbols(_ result: AnyCodable) -> [LSPDocumentSymbol] {
        guard let array = result.value as? [[String: Any]] else { return [] }
        return array.compactMap { parseSymbol($0) }
    }

    /// Parses `workspace/symbol` results.
    private func parseWorkspaceSymbols(_ result: AnyCodable) -> [LSPWorkspaceSymbol] {
        guard let array = result.value as? [[String: Any]] else { return [] }
        return array.compactMap { dict -> LSPWorkspaceSymbol? in
            guard let name = dict["name"] as? String,
                  let kindNum = dict["kind"] as? Int,
                  let kind = LSPSymbolKind(rawValue: kindNum),
                  let locDict = dict["location"] as? [String: Any],
                  let uri = locDict["uri"] as? String else {
                return nil
            }

            let rangeDict = locDict["range"] as? [String: Any]
            let range = rangeDict.map { parseLSPRange($0) } ?? LSPRange(
                start: LSPPosition(line: 0, character: 0),
                end: LSPPosition(line: 0, character: 0)
            )

            let location = LSPSymbolLocation(uri: uri, range: range, containerName: nil)
            return LSPWorkspaceSymbol(name: name, kind: kind, location: location, containerName: dict["containerName"] as? String)
        }
    }

    /// Parses a `WorkspaceEdit` into `RenameEdit`.
    private func parseRenameResult(_ result: AnyCodable) -> RenameEdit? {
        guard let dict = result.value as? [String: Any],
              let changesDict = dict["changes"] as? [String: [[String: Any]]] else {
            return nil
        }

        var allChanges: [String: [TextEdit]] = [:]
        for (uri, edits) in changesDict {
            allChanges[uri] = edits.compactMap { dict -> TextEdit? in
                guard let rangeDict = dict["range"] as? [String: Any],
                      let newText = dict["newText"] as? String else {
                    return nil
                }
                let range = parseLSPRange(rangeDict)
                return TextEdit(range: range, newText: newText)
            }
        }

        return RenameEdit(changes: allChanges)
    }

    /// Parses one location dictionary.
    private func parseLocation(_ dict: [String: Any]) -> LSPSymbolLocation? {
        guard let uri = dict["uri"] as? String,
              let rangeDict = dict["range"] as? [String: Any] else {
            return nil
        }

        let range = parseLSPRange(rangeDict)
        return LSPSymbolLocation(uri: uri, range: range, containerName: nil)
    }

    /// Parses one symbol dictionary.
    private func parseSymbol(_ dict: [String: Any]) -> LSPDocumentSymbol? {
        guard let name = dict["name"] as? String,
              let kindNum = dict["kind"] as? Int,
              let kind = LSPSymbolKind(rawValue: kindNum),
              let rangeDict = dict["range"] as? [String: Any],
              let selRangeDict = dict["selectionRange"] as? [String: Any] else {
            return nil
        }

        let range = parseLSPRange(rangeDict)
        let selectionRange = parseLSPRange(selRangeDict)

        let children = (dict["children"] as? [[String: Any]])?.compactMap { parseSymbol($0) }
        let deprecated = (dict["deprecated"] as? Bool) ?? false

        return LSPDocumentSymbol(
            name: name,
            kind: kind,
            range: range,
            selectionRange: selectionRange,
            detail: dict["detail"] as? String,
            deprecated: deprecated,
            children: children
        )
    }

    /// Parses a range dictionary.
    private func parseLSPRange(_ dict: [String: Any]) -> LSPRange {
        let startDict = dict["start"] as? [String: Any] ?? [:]
        let endDict = dict["end"] as? [String: Any] ?? [:]

        let start = LSPPosition(
            line: (startDict["line"] as? Int) ?? 0,
            character: (startDict["character"] as? Int) ?? 0
        )
        let end = LSPPosition(
            line: (endDict["line"] as? Int) ?? 0,
            character: (endDict["character"] as? Int) ?? 0
        )

        return LSPRange(start: start, end: end)
    }
}
