import Foundation

// Semantic tokens (`textDocument/semanticTokens/full`): the language server's own classification of identifiers
// (type, function, property, …), drawn over the tree-sitter colors.

/// The token types and modifiers a server announces; token `data` refers to them by index.
struct SemanticTokensLegend: Codable, Sendable, Equatable {
    let tokenTypes: [String]
    let tokenModifiers: [String]
}

/// `SemanticTokens | null`: the flat `data` array, five numbers per token
/// (delta line, delta start, length, token type, token modifiers).
struct SemanticTokensResponse: Decodable {
    let data: [Int]

    private struct Wire: Decodable {
        let data: [Int]?
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            data = []
        } else {
            data = (try? container.decode(Wire.self))?.data ?? []
        }
    }
}

/// Turns semantic tokens into `HighlightSpan`s of the editor's token kinds.
enum SemanticTokenMapper {
    /// The standard token types of the specification, in the order the client announces them.
    static let knownTypes: [String] = [
        "namespace", "type", "class", "enum", "interface", "struct", "typeParameter", "parameter", "variable",
        "property", "enumMember", "event", "function", "method", "macro", "keyword", "modifier", "comment",
        "string", "number", "regexp", "operator", "decorator",
    ]

    /// The standard token modifiers of the specification.
    static let knownModifiers: [String] = [
        "declaration", "definition", "readonly", "static", "deprecated", "abstract", "async", "modification",
        "documentation", "defaultLibrary",
    ]

    /// The highlight token for a semantic token type. Nil leaves the tree-sitter color alone (variables and
    /// parameters have no color of their own in the themes).
    static func token(forType name: String) -> HighlightToken? {
        switch name {
        case "namespace", "type", "class", "enum", "interface", "struct", "typeParameter": return .type
        case "property", "event": return .property
        case "enumMember": return .constant
        case "function", "method": return .function
        case "macro": return .preprocessor
        case "keyword", "modifier": return .keyword
        case "comment": return .comment
        case "string": return .string
        case "number": return .number
        case "regexp": return .regex
        case "operator": return .operator
        case "decorator": return .attribute
        default: return nil
        }
    }

    /// The UTF-16 offset where each line of `text` starts (lines end with "\n").
    static func lineStartOffsets(of text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 10 { starts.append(offset) }
        }
        return starts
    }

    /// The spans for `data` in `text`. Tokens of unknown types, outside the text or with a bad length are skipped;
    /// a token never reaches past the end of its line.
    static func spans(data: [Int], legend: SemanticTokensLegend, text: String) -> [HighlightSpan] {
        guard data.count >= 5 else { return [] }
        let lineStarts = lineStartOffsets(of: text)
        let total = text.utf16.count
        var result: [HighlightSpan] = []
        var line = 0
        var column = 0
        var index = 0
        while index + 5 <= data.count {
            let deltaLine = data[index]
            let deltaStart = data[index + 1]
            let length = data[index + 2]
            let typeIndex = data[index + 3]
            index += 5
            guard deltaLine >= 0, deltaStart >= 0 else { continue }
            if deltaLine > 0 {
                line += deltaLine
                column = deltaStart
            } else {
                column += deltaStart
            }
            guard length > 0, line < lineStarts.count, legend.tokenTypes.indices.contains(typeIndex),
                  let highlight = token(forType: legend.tokenTypes[typeIndex]) else { continue }
            let start = lineStarts[line] + column
            let lineEnd = line + 1 < lineStarts.count ? lineStarts[line + 1] - 1 : total
            guard start < lineEnd else { continue }
            let end = min(start + length, lineEnd)
            result.append(HighlightSpan(NSRange(location: start, length: end - start), highlight))
        }
        return result
    }
}
