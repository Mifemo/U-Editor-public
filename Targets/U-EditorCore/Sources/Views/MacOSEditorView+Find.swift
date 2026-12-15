import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Find bar and search/replace actions (backed by `TextBuffer` from TextEngine).
extension MacOSEditorView {
    /// The editor's find bar (HIG Search fields: a search field with standard controls, options as toggle buttons
    /// with SF Symbols, Previous/Next as one control group and a Done button).
    var findBar: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            TextField("Find", text: $searchTerm, prompt: Text("Find"))
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 140)
                .onSubmit { searchDocument(backwards: NSEvent.modifierFlags.contains(.shift)) }
                .accessibilityLabel("Find")
            TextField("Replace", text: $replaceTerm, prompt: Text("Replace"))
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 120)
                .onSubmit(replaceFirstMatch)
                .accessibilityLabel("Replace With")

            ControlGroup {
                IconToggle("Match Case", systemImage: "textformat", isOn: $findCaseSensitive)
                IconToggle("Whole Words", systemImage: "textformat.abc.dottedunderline", isOn: $findWholeWord)
                IconToggle("Regular Expression", systemImage: "asterisk", isOn: $findRegex)
            }
            .fixedSize()

            if !findStatus.isEmpty {
                let failed = findStatus.hasPrefix("No")
                Label(findStatus, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline)
                    .foregroundStyle(failed ? AnyShapeStyle(Color.red) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                    .lineLimit(1)
                    .fixedSize()
            }

            Spacer(minLength: 0)

            ControlGroup {
                IconButton("Find Previous", systemImage: "chevron.left", shortcut: "⇧⌘G") { searchDocument(backwards: true) }
                IconButton("Find Next", systemImage: "chevron.right", shortcut: "⌘G") { searchDocument() }
            }
            .fixedSize()
            Button("Replace", action: replaceFirstMatch)
            Button("Replace All", action: replaceAllMatches)
            Button("Done") {
                isFindBarVisible = false
                findStatus = ""
            }
            .keyboardShortcut(.cancelAction)
        }
        .controlSize(.small)
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Search options chosen in the find bar.
    var findOptions: FindOptions {
        var options: FindOptions = []
        if findCaseSensitive { options.insert(.caseSensitive) }
        if findWholeWord { options.insert(.wholeWord) }
        if findRegex { options.insert(.regularExpression) }
        return options
    }

    /// UTF-16 range (what `NSTextView` uses) of a Unicode-scalar range in `text`.
    static func utf16Range(of scalarRange: Range<Int>, in text: String) -> NSRange {
        let scalars = text.unicodeScalars
        let start = scalars.index(scalars.startIndex, offsetBy: scalarRange.lowerBound)
        let end = scalars.index(start, offsetBy: scalarRange.count)
        return NSRange(start..<end, in: text)
    }

    /// Selects the next match (starting after the previous one, wrapping around) and reports "Match n of m".
    /// Matching is done by `TextBuffer.findAll`, so case, whole-word and regex options apply.
    /// ⌘G / ⇧⌘G: the next or previous match (shows the find bar when there is nothing to search for yet).
    func findAgain(backwards: Bool) {
        guard !searchTerm.isEmpty else {
            isFindBarVisible = true
            return
        }
        searchDocument(backwards: backwards)
    }

    func searchDocument(backwards: Bool = false) {
        guard !searchTerm.isEmpty else {
            findStatus = ""
            return
        }
        let text = editorContent
        let term = searchTerm
        let options = findOptions
        let from = findCursor

        Task {
            let buffer = TextBuffer(initialContent: text)
            let matches = await buffer.findAll(term, options: options)
            await MainActor.run {
                let found = backwards
                    // The match before the current one (whose end is the cursor), wrapping to the last.
                    ? (matches.last(where: { $0.upperBound < from }) ?? matches.last)
                    : (matches.first(where: { $0.lowerBound >= from }) ?? matches.first)
                guard let match = found else {
                    findStatus = "No matches"
                    return
                }
                let position = (matches.firstIndex(of: match) ?? 0) + 1
                findCursor = match.upperBound
                findStatus = "\(position) of \(matches.count)"
                postToEditor(.ueSelectRange, Self.utf16Range(of: match, in: text))
            }
        }
    }

    /// Replaces the next match (the one `Find Next` would select) with the replacement text.
    func replaceFirstMatch() {
        guard !searchTerm.isEmpty else {
            findStatus = "Enter a search term"
            return
        }
        let text = editorContent
        let term = searchTerm
        let replacement = replaceTerm
        let options = findOptions
        let from = findCursor

        Task {
            let buffer = TextBuffer(initialContent: text)
            let matches = await buffer.findAll(term, options: options)
            guard let match = matches.first(where: { $0.lowerBound >= from }) ?? matches.first else {
                await MainActor.run { findStatus = "No matches" }
                return
            }
            await buffer.replace(range: match, with: replacement)
            let updated = await buffer.content
            await MainActor.run {
                editorContent = updated
                isSaved = false
                findCursor = match.lowerBound + replacement.unicodeScalars.count
                findStatus = "Replaced 1"
            }
        }
    }

    /// Replaces every match in one step (one undo level in the buffer). In regex mode `$1` refers to capture groups.
    func replaceAllMatches() {
        guard !searchTerm.isEmpty else {
            findStatus = "Enter a search term"
            return
        }
        let text = editorContent
        let term = searchTerm
        let replacement = replaceTerm
        let options = findOptions

        Task {
            let buffer = TextBuffer(initialContent: text)
            let count = await buffer.replaceAll(term, with: replacement, options: options)
            guard count > 0 else {
                await MainActor.run { findStatus = "No matches" }
                return
            }
            let updated = await buffer.content
            await MainActor.run {
                editorContent = updated
                isSaved = false
                findCursor = 0
                findStatus = "Replaced \(count)"
            }
        }
    }
}

#endif
