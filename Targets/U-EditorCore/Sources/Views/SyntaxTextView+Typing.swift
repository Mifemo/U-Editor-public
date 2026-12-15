import Foundation
#if os(macOS)
import AppKit

/// List continuation and smart typography (pure logic in `TextEditing`).
extension SyntaxTextView {
    /// Return in a Markdown/LaTeX list, quote or task list: continues it (an empty item ends it) and renumbers the
    /// ordered list. Returns false when the line is not a list item.
    func continueListIfPossible() -> Bool {
        guard options.listContinuation, documentKind == .markdown || documentKind == .latex || isProseDocument else {
            return false
        }
        let selection = selectedRange()
        guard selection.length == 0, let edit = TextEditing.continueList(in: string, caret: selection.location) else {
            return false
        }
        apply(edit)
        if let renumber = TextEditing.renumberOrderedList(in: string, around: selectedRange().location) {
            apply(renumber)
        }
        return true
    }

    /// Typing `"`, `'`, `-` or `.` in prose: curly quotes, en/em dashes and ellipses (not in code spans/blocks).
    func applySmartTypography(_ typed: String, replacementRange: NSRange) -> Bool {
        let selection = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        let length = (string as NSString).length
        guard NSMaxRange(selection) <= length else { return false }
        // The rule looks at the text as it is once the selection has been typed over.
        let remaining = selection.length > 0
            ? (string as NSString).replacingCharacters(in: selection, with: "")
            : string
        guard let edit = TextEditing.smartTypography(for: typed, in: remaining, at: selection.location) else { return false }
        if selection.length > 0 {
            replace(selection, with: "", select: NSRange(location: selection.location, length: 0))
        }
        apply(edit)
        return true
    }
}
#endif
