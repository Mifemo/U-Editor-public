import SwiftUI
import MarkdownCore
#if os(macOS)
import AppKit

extension Notification.Name {
    /// Object: `EditorCommand.rawValue`. Runs a text command in the editor of the key window (one undo step).
    static let ueEditorCommand = Notification.Name("ueEditorCommand")
    /// Object: the new full text of the document (formatter output); applied as one undoable edit.
    static let ueReplaceDocument = Notification.Name("ueReplaceDocument")
}

/// Text commands of the Format and Edit menus, the context menu and the editor's own shortcuts.
enum EditorCommand: String, CaseIterable {
    case bold, italic, underline, strikethrough, inlineCode, link, highlight, math
    case heading1, heading2, heading3, heading4, heading5, heading6
    case quote, bulletList, numberedList, taskList, codeBlock
    case insertTableOfContents, tidyMarkdown, renumberList
    case joinLines, deleteLines, selectNextOccurrence
    case toggleFold, foldAll, unfoldAll
    case sortLines, sortLinesDescending, reverseLines, uniqueLines, shuffleLines, trimTrailingWhitespace
    case camelCase, snakeCase, kebabCase, titleCase
    case expandSelection, shrinkSelection
    case addCursorAbove, addCursorBelow, selectAllOccurrences
    case insertTable, formatTable, insertTableRow, insertTableColumn, insertFootnote, goToFootnote

    var title: String {
        switch self {
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .underline: return "Underline"
        case .strikethrough: return "Strikethrough"
        case .inlineCode: return "Inline Code"
        case .link: return "Add Link…"
        case .highlight: return "Highlight"
        case .math: return "Math"
        case .heading1: return "Heading 1"
        case .heading2: return "Heading 2"
        case .heading3: return "Heading 3"
        case .heading4: return "Heading 4"
        case .heading5: return "Heading 5"
        case .heading6: return "Heading 6"
        case .quote: return "Quote"
        case .bulletList: return "Bulleted List"
        case .numberedList: return "Numbered List"
        case .taskList: return "Task List"
        case .codeBlock: return "Code Block"
        case .insertTableOfContents: return "Insert Table of Contents"
        case .tidyMarkdown: return "Tidy Markdown"
        case .renumberList: return "Renumber List"
        case .joinLines: return "Join Lines"
        case .deleteLines: return "Delete Line"
        case .selectNextOccurrence: return "Select Next Occurrence"
        case .toggleFold: return "Fold or Unfold Section"
        case .foldAll: return "Fold All"
        case .unfoldAll: return "Unfold All"
        case .sortLines: return "Sort Lines"
        case .sortLinesDescending: return "Sort Lines Descending"
        case .reverseLines: return "Reverse Lines"
        case .uniqueLines: return "Remove Duplicate Lines"
        case .shuffleLines: return "Shuffle Lines"
        case .trimTrailingWhitespace: return "Trim Trailing Whitespace"
        case .camelCase: return "Make camelCase"
        case .snakeCase: return "Make snake_case"
        case .kebabCase: return "Make kebab-case"
        case .titleCase: return "Make Title Case"
        case .expandSelection: return "Expand Selection"
        case .shrinkSelection: return "Shrink Selection"
        case .addCursorAbove: return "Add Cursor Above"
        case .addCursorBelow: return "Add Cursor Below"
        case .selectAllOccurrences: return "Select All Occurrences"
        case .insertTable: return "Insert Table"
        case .formatTable: return "Format Table"
        case .insertTableRow: return "Insert Row"
        case .insertTableColumn: return "Insert Column"
        case .insertFootnote: return "Insert Footnote"
        case .goToFootnote: return "Go to Footnote Definition or Reference"
        }
    }

    /// The formatting this command toggles (nil for the other commands).
    var formattingStyle: TextEditing.FormattingStyle? {
        switch self {
        case .bold: return .bold
        case .italic: return .italic
        case .underline: return .underline
        case .strikethrough: return .strikethrough
        case .inlineCode: return .code
        case .link: return .link
        case .highlight: return .highlight
        case .math: return .math
        case .heading1: return .heading(1)
        case .heading2: return .heading(2)
        case .heading3: return .heading(3)
        case .heading4: return .heading(4)
        case .heading5: return .heading(5)
        case .heading6: return .heading(6)
        case .quote: return .quote
        case .bulletList: return .bulletList
        case .numberedList: return .numberedList
        case .taskList: return .taskList
        case .codeBlock: return .codeBlock
        default: return nil
        }
    }
}

extension SyntaxTextView {
    @objc func handleReplaceDocument(_ note: Notification) {
        guard isTarget(of: note), let text = note.object as? String else { return }
        replaceAll(with: text, caret: selectedRange().location)
    }

    @objc func handleEditorCommand(_ note: Notification) {
        guard isTarget(of: note), let raw = note.object as? String, let command = EditorCommand(rawValue: raw) else { return }
        run(command)
    }

    /// Markdown, LaTeX, HTML or other (formatting commands only apply to the first three).
    var documentKind: TextEditing.DocumentKind { TextEditing.DocumentKind.from(languageId: languageId) }

    func apply(_ edit: TextEditing.Edit) {
        replace(edit.range, with: edit.replacement, select: edit.selection)
    }

    func run(_ command: EditorCommand) {
        let selection = selectedRange()
        let caret = min(selection.location, (string as NSString).length)
        if let style = command.formattingStyle {
            if let edit = TextEditing.toggle(style, in: string, selection: selection, kind: documentKind) {
                apply(edit)
            } else {
                NSSound.beep()
            }
            return
        }
        switch command {
        case .insertTableOfContents:
            let result = TOCGenerator.insertOrUpdateTOC(in: string, at: caret)
            replaceAll(with: result.newText, caret: result.newCursorPosition)
        case .tidyMarkdown:
            replaceAll(with: MarkdownFormatter().format(string), caret: caret)
        case .renumberList:
            if let edit = TextEditing.renumberOrderedList(in: string, around: caret) { apply(edit) }
        case .joinLines:
            if let edit = TextEditing.joinLines(in: string, selection: selection) { apply(edit) }
        case .deleteLines:
            apply(TextEditing.deleteLines(in: string, selection: selection))
        case .selectNextOccurrence:
            selectNextOccurrence()
        case .toggleFold:
            toggleFoldAtCaret()
        case .foldAll:
            foldAllSections()
        case .unfoldAll:
            unfoldAll()
        case .sortLines: runLineOperation(.sortAscending)
        case .sortLinesDescending: runLineOperation(.sortDescending)
        case .reverseLines: runLineOperation(.reverse)
        case .uniqueLines: runLineOperation(.unique)
        case .shuffleLines: runLineOperation(.shuffle)
        case .trimTrailingWhitespace: runLineOperation(.trimTrailingWhitespace)
        case .camelCase: runCaseConversion(.camel)
        case .snakeCase: runCaseConversion(.snake)
        case .kebabCase: runCaseConversion(.kebab)
        case .titleCase: runCaseConversion(.title)
        case .expandSelection: expandSelection()
        case .shrinkSelection: shrinkSelection()
        case .addCursorAbove: addCursor(.up)
        case .addCursorBelow: addCursor(.down)
        case .selectAllOccurrences: selectAllOccurrences()
        case .insertTable:
            let table = "| Column 1 | Column 2 |\n| -------- | -------- |\n|          |          |\n"
            let lineStart = (string as NSString).lineRange(for: NSRange(location: caret, length: 0)).location
            let prefix = lineStart == caret ? "" : "\n"
            let firstCell = caret + (prefix as NSString).length + 2
            replace(NSRange(location: caret, length: selection.length), with: prefix + table,
                    select: NSRange(location: firstCell, length: 8))
        case .formatTable:
            if let edit = MarkdownTables.formatEdit(at: caret, in: string) { apply(edit) } else { NSSound.beep() }
        case .insertTableRow, .insertTableColumn:
            if let edit = MarkdownTables.insertEdit(at: caret, in: string, column: command == .insertTableColumn) {
                apply(edit)
            } else {
                NSSound.beep()
            }
        case .insertFootnote:
            let result = Footnotes.insertEdit(at: caret, in: string)
            replaceAll(with: result.text, caret: result.caret)
            scrollRangeToVisible(NSRange(location: result.caret, length: 0))
        case .goToFootnote:
            if let target = Footnotes.counterpart(at: caret, in: string) {
                setSelectedRange(NSRange(location: NSMaxRange(target), length: 0))
                scrollRangeToVisible(target)
                showFindIndicator(for: target)
            } else {
                NSSound.beep()
            }
        default:
            break
        }
    }

    private func runLineOperation(_ operation: LineTools.LineOperation) {
        if let edit = LineTools.apply(operation, in: string, selection: selectedRange()) { apply(edit) }
    }

    private func runCaseConversion(_ style: LineTools.CaseStyle) {
        if let edit = LineTools.convert(style, in: string, selection: selectedRange()) {
            apply(edit)
        } else {
            NSSound.beep()
        }
    }

    /// Selects the next larger unit (word, string, brackets, line, paragraph, all); Shrink goes back step by step.
    func expandSelection() {
        let current = selectedRange()
        guard let next = LineTools.expandedSelection(in: string, from: current) else { NSSound.beep(); return }
        // A new chain starts unless the selection is still the last step of the current one.
        if selectionHistory.last.map({ NSEqualRanges($0, current) }) != true { selectionHistory = [current] }
        selectionHistory.append(next)
        setSelectedRange(next)
        scrollRangeToVisible(next)
    }

    func shrinkSelection() {
        let current = selectedRange()
        guard selectionHistory.count >= 2, let last = selectionHistory.last, NSEqualRanges(last, current) else {
            NSSound.beep()
            return
        }
        selectionHistory.removeLast()
        let previous = selectionHistory.last!
        setSelectedRange(previous)
        scrollRangeToVisible(previous)
        if selectionHistory.count == 1 { selectionHistory.removeAll() }
    }

    /// ⌘D: selects the word at the caret, then adds the next occurrence of the selection (multiple selections).
    func selectNextOccurrence() {
        let ranges = selectedRanges.map(\.rangeValue)
        guard let last = ranges.max(by: { $0.location < $1.location }) else { return }
        guard var next = TextEditing.nextOccurrence(of: last, in: string) else {
            NSSound.beep()
            return
        }
        if last.length == 0 {
            setSelectedRange(next)
            scrollRangeToVisible(next)
            return
        }
        // After wrapping around, skip the occurrences that are already selected.
        var steps = 0
        while ranges.contains(where: { NSEqualRanges($0, next) }) {
            steps += 1
            guard steps <= ranges.count, let following = TextEditing.nextOccurrence(of: next, in: string),
                  !NSEqualRanges(following, next) else {
                NSSound.beep() // every occurrence is selected
                return
            }
            next = following
        }
        setSelectedRanges((ranges + [next]).map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
        scrollRangeToVisible(next)
    }

    /// Replaces only the part of the text that differs (common prefix and suffix are kept), so undo, the caret
    /// and the scroll position stay where they are.
    func replaceAll(with newText: String, caret: Int) {
        let old = string as NSString
        let new = newText as NSString
        guard !old.isEqual(to: newText) else { return }
        var prefix = 0
        let maxPrefix = min(old.length, new.length)
        while prefix < maxPrefix, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < old.length - prefix, suffix < new.length - prefix,
              old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) {
            suffix += 1
        }
        let range = NSRange(location: prefix, length: old.length - prefix - suffix)
        let replacement = new.substring(with: NSRange(location: prefix, length: new.length - prefix - suffix))
        let location = min(max(0, caret), new.length)
        replace(range, with: replacement, select: NSRange(location: location, length: 0))
    }

    // MARK: Context menu

    /// Format items for the context menu of Markdown, LaTeX and HTML documents.
    func formattingMenuItems() -> [NSMenuItem] {
        guard documentKind != .other else { return [] }
        func item(_ command: EditorCommand, _ key: String = "") -> NSMenuItem {
            let menuItem = NSMenuItem(title: command.title, action: #selector(runEditorCommandFromMenu(_:)), keyEquivalent: key)
            menuItem.target = self
            menuItem.representedObject = command.rawValue
            return menuItem
        }
        let format = NSMenu(title: "Format")
        for command in [EditorCommand.bold, .italic, .underline, .strikethrough, .inlineCode, .highlight, .link, .math] {
            format.addItem(item(command))
        }
        format.addItem(.separator())
        let headings = NSMenu(title: "Heading")
        for command in [EditorCommand.heading1, .heading2, .heading3, .heading4, .heading5, .heading6] {
            headings.addItem(item(command))
        }
        let headingItem = NSMenuItem(title: "Heading", action: nil, keyEquivalent: "")
        headingItem.submenu = headings
        format.addItem(headingItem)
        for command in [EditorCommand.quote, .bulletList, .numberedList, .taskList, .codeBlock] {
            format.addItem(item(command))
        }
        if documentKind == .markdown {
            format.addItem(.separator())
            format.addItem(item(.insertTableOfContents))
            format.addItem(item(.renumberList))
            format.addItem(item(.tidyMarkdown))
            format.addItem(.separator())
            let table = NSMenu(title: "Table")
            for command in [EditorCommand.insertTable, .formatTable, .insertTableRow, .insertTableColumn] {
                table.addItem(item(command))
            }
            let tableItem = NSMenuItem(title: "Table", action: nil, keyEquivalent: "")
            tableItem.submenu = table
            format.addItem(tableItem)
            format.addItem(item(.insertFootnote))
            format.addItem(item(.goToFootnote))
        }
        let formatItem = NSMenuItem(title: "Format", action: nil, keyEquivalent: "")
        formatItem.submenu = format
        return [formatItem, .separator()]
    }

    @objc func runEditorCommandFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let command = EditorCommand(rawValue: raw) else { return }
        run(command)
    }

    /// ⌘B / ⌘I / ⌘U / ⌘K format Markdown, LaTeX and HTML while the editor has focus (elsewhere ⌘B keeps toggling
    /// the sidebar).
    func formattingCommand(for event: NSEvent) -> EditorCommand? {
        guard documentKind != .other else { return nil }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        guard let key = event.charactersIgnoringModifiers?.lowercased() else { return nil }
        if flags == .command {
            switch key {
            case "b": return .bold
            case "i": return .italic
            case "u": return .underline
            case "k": return .link
            default: return nil
            }
        }
        if flags == [.command, .shift] && key == "x" { return .strikethrough }
        return nil
    }
}
#endif
