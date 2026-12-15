import Foundation

// Small wire types shared by the "LSP depth" requests: peek definition, code action resolve and commands,
// call/type hierarchy, code lens and semantic tokens.

// MARK: - AnyCodable access

extension AnyCodable {
    /// The member `key` of an object value (nil for other values and missing keys).
    func member(_ key: String) -> AnyCodable? {
        if case .object(let dictionary) = self { return dictionary[key] }
        return nil
    }

    /// The text of a string value.
    var stringValue: String? {
        if case .string(let text) = self { return text }
        return nil
    }

    /// The number of an integer value (a whole `Double` counts too).
    var intValue: Int? {
        switch self {
        case .int(let number): return number
        case .double(let number): return Int(exactly: number)
        default: return nil
        }
    }

    /// The elements of an array value.
    var arrayValue: [AnyCodable]? {
        if case .array(let items) = self { return items }
        return nil
    }
}

// MARK: - Requests

/// Parameters that only name a document (`textDocument/codeLens`, `textDocument/semanticTokens/full`).
struct DocumentParams: Codable {
    let textDocument: TextDocumentIdentifier
}

/// `workspace/executeCommand` parameters.
struct ExecuteCommandParams: Codable {
    let command: String
    let arguments: [AnyCodable]?
}

/// `callHierarchy/incomingCalls`, `callHierarchy/outgoingCalls`, `typeHierarchy/supertypes` and
/// `typeHierarchy/subtypes` parameters: the item exactly as the server returned it.
struct HierarchyItemParams: Codable {
    let item: AnyCodable
}

// MARK: - Responses

/// `Location | Location[] | LocationLink[] | null` (definition, implementation): every target, not just the first.
struct DefinitionLocationsResponse: Decodable {
    let locations: [LocationTarget]

    private struct WireRange: Decodable { let start: Position; let end: Position }
    private struct WireLocation: Decodable { let uri: String; let range: WireRange }
    private struct WireLink: Decodable {
        let targetUri: String
        let targetRange: WireRange
        let targetSelectionRange: WireRange?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            locations = []
        } else if let list = try? container.decode([WireLocation].self) {
            locations = list.compactMap { Self.target(uri: $0.uri, range: $0.range) }
        } else if let single = try? container.decode(WireLocation.self) {
            locations = Self.target(uri: single.uri, range: single.range).map { [$0] } ?? []
        } else if let links = try? container.decode([WireLink].self) {
            locations = links.compactMap { Self.target(uri: $0.targetUri, range: $0.targetSelectionRange ?? $0.targetRange) }
        } else {
            locations = []
        }
    }

    /// A target for a file uri and range, or nil for other schemes.
    private static func target(uri: String, range: WireRange) -> LocationTarget? {
        guard let path = URL(string: uri)?.path, !path.isEmpty else { return nil }
        let end = range.end.line == range.start.line ? range.end.character : range.start.character
        return LocationTarget(path: path, line: range.start.line, startCharacter: range.start.character,
                              endCharacter: end)
    }
}

/// The `workspace/applyEdit` request a server sends while it runs a command (organize imports, refactorings).
struct ApplyEditParams: Decodable {
    let label: String?
    let edit: WorkspaceEditResponse
}
