import Foundation
import LanguageKit
#if os(macOS)
import AppKit

/// Snippet and LaTeX package completion, and the tab stops of an inserted snippet.
extension SyntaxTextView {
    /// Prose documents, where completion only starts after a few letters and Return never accepts a suggestion.
    var isProseDocument: Bool {
        let language = languageId?.lowercased() ?? ""
        return documentKind == .markdown || ["text", "plain", "plaintext", "txt", ""].contains(language)
    }

    /// Documents of words (prose, LaTeX, HTML): suggestions start after three letters and Return never accepts one,
    /// so ordinary words ("in", "to", "table") are not replaced by snippets.
    var isWritingDocument: Bool {
        isProseDocument || documentKind == .latex || documentKind == .html
    }

    /// Snippets (and `\usepackage{…}` names) for the caret, plus the range a choice replaces.
    func localCompletions(caret: Int) -> (items: [CompletionItem], range: NSRange)? {
        if let links = wikiLinkCompletions(caret: caret) { return links }
        if let references = latexReferenceCompletions(caret: caret) { return references }
        guard options.snippets else { return nil }
        let text = string
        let language = languageId?.lowercased() ?? ""

        if language == "latex" || language == "tex", let package = SnippetLibrary.packagePrefix(in: text, at: caret) {
            let length = (package as NSString).length
            let items = SnippetLibrary.packageMatches(prefix: package, limit: 40).map { entry in
                CompletionItem(label: entry.name, detail: entry.description, kindLabel: "module", insertText: entry.name)
            }
            guard !items.isEmpty else { return nil }
            return (items, NSRange(location: caret - length, length: length))
        }

        if !isWritingDocument, let postfix = PostfixTemplates.match(in: text, caret: caret) {
            let found = PostfixTemplates.snippets(for: postfix, languageId: languageId)
            if !found.isEmpty {
                var items: [CompletionItem] = []
                for snippet in found {
                    let item = CompletionItem(label: snippet.trigger, detail: snippet.title, kindLabel: "postfix",
                                              insertText: snippet.trigger)
                    snippetCompletions[item.id] = snippet
                    items.append(item)
                }
                return (items, postfix.range)
            }
        }

        let prefix = SnippetLibrary.prefix(in: text, at: caret, languageId: languageId)
        let isCommand = prefix.hasPrefix("\\")
        let bare = isCommand ? String(prefix.dropFirst()) : prefix
        guard !prefix.isEmpty, isCommand || bare.count >= (isWritingDocument ? 3 : 2) else { return nil }
        let needle = bare.lowercased()
        let isLaTeX = documentKind == .latex
        let found = SnippetLibrary.matches(prefix: prefix, languageId: languageId, limit: 30).filter { snippet in
            let trigger = snippet.trigger.lowercased()
            // In LaTeX a plain word only completes environments and words, never \commands.
            if isLaTeX, !isCommand, trigger.hasPrefix("\\") { return false }
            let stripped = trigger.hasPrefix("\\") ? String(trigger.dropFirst()) : trigger
            return stripped.hasPrefix(needle)
        }
        guard !found.isEmpty else { return nil }
        var items: [CompletionItem] = []
        for snippet in found {
            let item = CompletionItem(label: snippet.trigger, detail: snippet.title, kindLabel: "snippet",
                                      insertText: snippet.trigger)
            snippetCompletions[item.id] = snippet
            items.append(item)
        }
        let length = (prefix as NSString).length
        return (items, NSRange(location: caret - length, length: length))
    }

    /// Server completions and snippets in one list (snippets first in prose, last in code).
    func mergedCompletions(_ serverItems: [CompletionItem]) -> [CompletionItem] {
        // texlab's own citation/label items win over the built-in ones.
        let serverLabels = Set(serverItems.map(\.label))
        let local = localCompletionItems.filter { !(["citation", "label"].contains($0.kindLabel) && serverLabels.contains($0.label)) }
        return isWritingDocument ? local + serverItems : serverItems + local
    }

    /// Inserts `snippet` in place of `range`, indents its lines like the current line and selects the first field;
    /// Tab moves through the remaining fields.
    func insertSnippet(_ snippet: Snippet, replacing range: NSRange) {
        let text = string as NSString
        let lineStart = text.lineRange(for: NSRange(location: range.location, length: 0)).location
        let before = text.substring(with: NSRange(location: lineStart, length: range.location - lineStart))
        let indentation = String(before.prefix(while: { $0 == " " || $0 == "\t" }))
        let expanded = snippet.expand(indentation: indentation)
        let offset = { (r: NSRange) in NSRange(location: range.location + r.location, length: r.length) }
        let stops = expanded.placeholders.map(offset)
        var mirrors = expanded.mirrors.map { $0.map(offset) }
        while mirrors.count < stops.count { mirrors.append([]) }
        endSnippetSession()
        let end = NSRange(location: range.location + (expanded.text as NSString).length, length: 0)
        replace(range, with: expanded.text, select: stops.first ?? end)
        activeSnippetField = stops.first
        activeSnippetMirrors = mirrors.first ?? []
        snippetStops = Array(stops.dropFirst())
        snippetStopMirrors = Array(mirrors.dropFirst())
    }

    /// Tab inside a snippet: copies the field's text to its repeats and selects the next field. Returns false when
    /// there is none.
    func jumpToNextSnippetStop() -> Bool {
        guard activeSnippetField != nil || !snippetStops.isEmpty else { return false }
        syncActiveSnippetMirrors()
        guard !snippetStops.isEmpty else {
            endSnippetSession()
            return false
        }
        let next = snippetStops.removeFirst()
        let nextMirrors = snippetStopMirrors.isEmpty ? [] : snippetStopMirrors.removeFirst()
        let length = (string as NSString).length
        guard next.location <= length else {
            endSnippetSession()
            return false
        }
        let range = NSRange(location: next.location, length: min(next.length, length - next.location))
        activeSnippetField = range
        activeSnippetMirrors = nextMirrors
        setSelectedRange(range)
        scrollRangeToVisible(range)
        return true
    }

    /// Esc, a click elsewhere or the last field: fills in the repeats of the active field and forgets the snippet.
    func endSnippetSession() {
        syncActiveSnippetMirrors()
        activeSnippetField = nil
        activeSnippetMirrors = []
        snippetStops = []
        snippetStopMirrors = []
    }

    /// Writes the active field's text into its repeats (`[^note]` … `[^note]:`).
    func syncActiveSnippetMirrors() {
        guard let field = activeSnippetField, !activeSnippetMirrors.isEmpty else { return }
        guard NSMaxRange(field) <= (string as NSString).length else {
            activeSnippetMirrors = []
            return
        }
        let text = (string as NSString).substring(with: field)
        // From the end, so replacing one repeat does not move the ones still to do.
        let mirrors = activeSnippetMirrors.sorted { $0.location > $1.location }
        activeSnippetMirrors = []
        var selection = selectedRange()
        let textLength = (text as NSString).length
        for mirror in mirrors where NSMaxRange(mirror) <= (string as NSString).length {
            guard (string as NSString).substring(with: mirror) != text else { continue }
            replace(mirror, with: text)
            if NSMaxRange(mirror) <= selection.location { selection.location += textLength - mirror.length }
        }
        let length = (string as NSString).length
        setSelectedRange(NSRange(location: min(selection.location, length),
                                 length: min(selection.length, length - min(selection.location, length))))
    }

    /// Moves the snippet's fields and repeats with an edit (see `shiftedSnippetStops`); the active field grows with
    /// typing inside it or at its ends, and ends when an edit crosses its boundary.
    func shiftSnippetSession(edit: NSRange, replacementLength: Int) {
        var stops: [NSRange] = []
        var mirrors: [[NSRange]] = []
        for (index, stop) in snippetStops.enumerated() {
            guard let shifted = Self.shiftedSnippetStops([stop], edit: edit, replacementLength: replacementLength).first else {
                continue
            }
            stops.append(shifted)
            let own = index < snippetStopMirrors.count ? snippetStopMirrors[index] : []
            mirrors.append(Self.shiftedSnippetStops(own, edit: edit, replacementLength: replacementLength))
        }
        snippetStops = stops
        snippetStopMirrors = mirrors
        if let field = activeSnippetField {
            let delta = replacementLength - edit.length
            if edit.location >= field.location && NSMaxRange(edit) <= NSMaxRange(field) {
                activeSnippetField = NSRange(location: field.location, length: max(0, field.length + delta))
            } else if NSMaxRange(edit) <= field.location {
                activeSnippetField = NSRange(location: field.location + delta, length: field.length)
            } else if edit.location < NSMaxRange(field) {
                activeSnippetField = nil
            }
            activeSnippetMirrors = Self.shiftedSnippetStops(activeSnippetMirrors, edit: edit,
                                                            replacementLength: replacementLength)
        }
    }

    /// Moves the pending snippet fields with an edit of `edit` (replaced by `replacementLength` characters):
    /// fields after the edit shift, a field containing it grows or shrinks, a field the edit overwrites is dropped.
    static func shiftedSnippetStops(_ stops: [NSRange], edit: NSRange, replacementLength: Int) -> [NSRange] {
        let delta = replacementLength - edit.length
        return stops.compactMap { stop in
            if edit.location >= NSMaxRange(stop) && !(edit.length == 0 && edit.location == stop.location) {
                return stop
            }
            if NSMaxRange(edit) <= stop.location {
                return NSRange(location: stop.location + delta, length: stop.length)
            }
            if edit.location >= stop.location && NSMaxRange(edit) <= NSMaxRange(stop) {
                return NSRange(location: stop.location, length: max(0, stop.length + delta))
            }
            return nil
        }
    }
}
#endif

extension SyntaxTextView {
    /// Languages where Tab expands Emmet abbreviations.
    static let emmetLanguages: Set<String> = ["html", "htm", "xhtml", "php", "vue", "svelte", "erb", "handlebars"]

    /// Tab after an Emmet abbreviation in HTML (`ul>li*3`, `.card>h2+p`) inserts the markup; Tab then moves through
    /// its empty attributes and elements.
    func expandEmmetAbbreviation() -> Bool {
        guard options.snippets, Self.emmetLanguages.contains(languageId?.lowercased() ?? ""),
              selectedRange().length == 0, !hasMarkedText(),
              let range = Emmet.abbreviationRange(in: string, caret: selectedRange().location),
              let body = Emmet.expand((string as NSString).substring(with: range), indent: options.indentUnit) else {
            return false
        }
        insertSnippet(Snippet(trigger: "", title: "Emmet", detail: "", body: body), replacing: range)
        return true
    }
}

extension SyntaxTextView {
    /// After `[[` in Markdown: the note names that contain what was typed; choosing one completes the link.
    func wikiLinkCompletions(caret: Int) -> (items: [CompletionItem], range: NSRange)? {
        guard documentKind == .markdown, !noteNames.isEmpty else { return nil }
        let ns = string as NSString
        let line = ns.lineRange(for: NSRange(location: min(caret, ns.length), length: 0))
        let before = ns.substring(with: NSRange(location: line.location, length: caret - line.location))
        guard let open = before.range(of: "[[", options: .backwards) else { return nil }
        let typed = String(before[open.upperBound...])
        guard !typed.contains("]"), !typed.contains("|"), !typed.contains("#") else { return nil }
        let closed = caret + 1 < ns.length && ns.substring(with: NSRange(location: caret, length: 2)) == "]]"
        let query = typed.lowercased()
        let matches = noteNames.filter { query.isEmpty || $0.lowercased().contains(query) }.prefix(40)
        guard !matches.isEmpty else { return nil }
        let items = matches.map { name in
            CompletionItem(label: name, detail: "Note", kindLabel: "file", insertText: closed ? name : name + "]]")
        }
        let length = (typed as NSString).length
        return (Array(items), NSRange(location: caret - length, length: length))
    }

    /// `\cite{…}` keys from the document's `.bib` files and `\ref{…}` labels from the document and its folder's `.tex` files.
    func latexReferenceCompletions(caret: Int) -> (items: [CompletionItem], range: NSRange)? {
        guard documentKind == .latex, let context = LaTeXCitations.context(in: string, caret: caret) else { return nil }
        let query = context.prefix.lowercased()
        var items: [CompletionItem] = []
        switch context.kind {
        case .cite:
            let entries = LaTeXReferenceIndex.shared.entries(text: string, documentPath: documentPath)
            for entry in entries where query.isEmpty || entry.key.lowercased().contains(query) || entry.title.lowercased().contains(query) {
                items.append(CompletionItem(label: entry.key, detail: entry.summary, kindLabel: "citation", insertText: entry.key))
                if items.count >= 60 { break }
            }
        case .ref:
            for label in LaTeXReferenceIndex.shared.labels(text: string, documentPath: documentPath)
            where query.isEmpty || label.lowercased().contains(query) {
                items.append(CompletionItem(label: label, detail: "Label", kindLabel: "label", insertText: label))
                if items.count >= 60 { break }
            }
        }
        guard !items.isEmpty else { return nil }
        let length = (context.prefix as NSString).length
        return (items, NSRange(location: caret - length, length: length))
    }
}
