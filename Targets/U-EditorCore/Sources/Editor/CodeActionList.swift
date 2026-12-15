import Foundation

/// How the editor orders and judges the code actions a language server offers.
enum CodeActionList {
    /// Sort key: preferred quick fixes first, then quick fixes, refactorings, source actions and the rest.
    static func rank(of action: CodeAction) -> Int {
        let kind = action.kind ?? ""
        if kind.hasPrefix("quickfix") || kind.isEmpty { return action.isPreferred ? 0 : 1 }
        if kind.hasPrefix("refactor") { return 2 }
        if kind.hasPrefix("source") { return 3 }
        return 4
    }

    /// The actions ordered by `rank`, keeping the server's order inside each group; usable actions before disabled ones.
    static func sorted(_ actions: [CodeAction]) -> [CodeAction] {
        actions.enumerated().sorted { lhs, rhs in
            let leftDisabled = lhs.element.disabledReason != nil
            let rightDisabled = rhs.element.disabledReason != nil
            if leftDisabled != rightDisabled { return !leftDisabled }
            let leftRank = rank(of: lhs.element)
            let rightRank = rank(of: rhs.element)
            if leftRank != rightRank { return leftRank < rightRank }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    /// The range of a selection that starts at `line`/`column` (0-based, UTF-16) and contains `selectedText`.
    static func selectionRange(line: Int, column: Int, selectedText: String) -> LSPRangeShape {
        let start = Position(line: line, character: column)
        let parts = selectedText.components(separatedBy: "\n")
        guard parts.count > 1 else {
            return LSPRangeShape(start: start, end: Position(line: line, character: column + selectedText.utf16.count))
        }
        let end = Position(line: line + parts.count - 1, character: (parts.last ?? "").utf16.count)
        return LSPRangeShape(start: start, end: end)
    }

    /// True when the light bulb belongs in the gutter: there is a usable quick fix (not just refactorings).
    static func showsLightbulb(_ actions: [CodeAction]) -> Bool {
        actions.contains { $0.disabledReason == nil && $0.isQuickFix }
    }

    /// The first usable action of a `source.*` request (organize imports, fix all), preferring the exact kind.
    static func sourceAction(in actions: [CodeAction], kind: String) -> CodeAction? {
        let usable = actions.filter { $0.disabledReason == nil }
        return usable.first { $0.kind == kind } ?? usable.first { ($0.kind ?? "").hasPrefix(kind) } ?? usable.first
    }
}
