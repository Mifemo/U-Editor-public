import Foundation
#if os(macOS)
import AppKit

/// Which text a fold hides: a section under a heading (Markdown, LaTeX, HTML) or a block of deeper-indented lines
/// (code). A folded range starts at the newline that ends the visible line and stops before the newline that
/// starts the next visible line, so the folded part collapses into the end of the line that stays visible.
enum FoldingEngine {
    /// Sections of a document: one range per heading, up to the next heading of the same or a higher level.
    static func sectionFolds(in text: String, languageId: String?) -> [NSRange] {
        let ns = text as NSString
        let headings = headingLines(in: text, languageId: languageId)
        var folds: [NSRange] = []
        for (index, heading) in headings.enumerated() {
            let lineRange = ns.lineRange(for: NSRange(location: heading.location, length: 0))
            let lineEnd = contentEnd(of: lineRange, in: ns)
            // The section ends where a heading of the same or a higher level starts.
            var end = ns.length
            for next in headings[(index + 1)...] where next.level <= heading.level {
                end = next.location
                break
            }
            if let fold = foldRange(from: lineEnd, to: end, in: ns) { folds.append(fold) }
        }
        return folds
    }

    /// The deeper-indented block below `line` (0-based) in code, or the section under a heading line.
    static func fold(atLine line: Int, in text: String, languageId: String?) -> NSRange? {
        let ns = text as NSString
        guard let lineRange = range(ofLine: line, in: ns) else { return nil }
        let headings = headingLines(in: text, languageId: languageId)
        if !headings.isEmpty {
            // The section the line belongs to.
            guard let heading = headings.last(where: { $0.location <= lineRange.location }) else { return nil }
            let headingLine = ns.lineRange(for: NSRange(location: heading.location, length: 0))
            var end = ns.length
            for next in headings where next.location > heading.location && next.level <= heading.level {
                end = next.location
                break
            }
            return foldRange(from: contentEnd(of: headingLine, in: ns), to: end, in: ns)
        }
        // Code: the lines below that are indented deeper (blank lines inside the block included).
        let indentation = indentWidth(of: ns.substring(with: lineRange))
        var blockEnd = NSMaxRange(lineRange)
        var cursor = NSMaxRange(lineRange)
        while cursor < ns.length {
            let next = ns.lineRange(for: NSRange(location: cursor, length: 0))
            let content = ns.substring(with: next)
            if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cursor = NSMaxRange(next)
                continue
            }
            if indentWidth(of: content) <= indentation {
                // A closing bracket at the same indentation stays visible but belongs to the block.
                break
            }
            blockEnd = NSMaxRange(next)
            cursor = NSMaxRange(next)
        }
        return foldRange(from: contentEnd(of: lineRange, in: ns), to: blockEnd, in: ns)
    }

    /// From the end of the visible line up to (not including) the newline before `end`.
    static func foldRange(from start: Int, to end: Int, in ns: NSString) -> NSRange? {
        var stop = min(end, ns.length)
        // Keep the newline in front of the next visible line.
        if stop > start, stop > 0, ns.character(at: stop - 1) == 10 { stop -= 1 }
        guard stop > start else { return nil }
        let range = NSRange(location: start, length: stop - start)
        // Nothing to hide but whitespace.
        return ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : range
    }

    struct HeadingLine {
        var location: Int
        var level: Int
    }

    static func headingLines(in text: String, languageId: String?) -> [HeadingLine] {
        let pattern: String
        switch languageId?.lowercased() ?? "" {
        case "markdown", "md", "mdown", "mkd":
            pattern = #"^(#{1,6})[ \t]"#
        case "latex", "tex":
            pattern = #"^\s*\\(part|chapter|section|subsection|subsubsection|paragraph|subparagraph)\*?\{"#
        case "html", "htm":
            pattern = #"^\s*<h([1-6])\b"#
        default:
            return []
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines, .caseInsensitive]) else { return [] }
        let ns = text as NSString
        var result: [HeadingLine] = []
        var inFence = false
        let isMarkdown = pattern.hasPrefix("^(#")
        var lineStart = 0
        while lineStart < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: lineStart, length: 0))
            let line = ns.substring(with: lineRange)
            if isMarkdown && (line.hasPrefix("```") || line.hasPrefix("~~~")) { inFence.toggle() }
            if !inFence, let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) {
                let marker = (line as NSString).substring(with: match.range(at: 1))
                result.append(HeadingLine(location: lineRange.location, level: level(of: marker)))
            }
            lineStart = NSMaxRange(lineRange)
        }
        return result
    }

    static func level(of marker: String) -> Int {
        if marker.hasPrefix("#") { return marker.count }
        if let digit = Int(marker) { return digit }
        switch marker {
        case "part": return 0
        case "chapter": return 1
        case "section": return 2
        case "subsection": return 3
        case "subsubsection": return 4
        case "paragraph": return 5
        default: return 6
        }
    }

    static func range(ofLine line: Int, in ns: NSString) -> NSRange? {
        var start = 0
        var current = 0
        while current < line {
            let newline = ns.range(of: "\n", options: [], range: NSRange(location: start, length: ns.length - start))
            if newline.location == NSNotFound { return nil }
            start = newline.location + 1
            current += 1
        }
        guard start <= ns.length else { return nil }
        return ns.lineRange(for: NSRange(location: start, length: 0))
    }

    /// The end of a line's content (before its newline).
    static func contentEnd(of lineRange: NSRange, in ns: NSString) -> Int {
        var end = NSMaxRange(lineRange)
        if end > lineRange.location, ns.character(at: end - 1) == 10 { end -= 1 }
        return end
    }

    static func indentWidth(of line: String) -> Int {
        var width = 0
        for character in line {
            if character == " " { width += 1 } else if character == "\t" { width += 4 } else { break }
        }
        return width
    }
}

/// Hides the glyphs of folded text and keeps its newlines from breaking lines.
final class FoldingLayoutDelegate: NSObject, NSLayoutManagerDelegate {
    weak var textView: SyntaxTextView?

    init(textView: SyntaxTextView) {
        self.textView = textView
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes charIndexes: UnsafePointer<Int>, font aFont: NSFont,
                       forGlyphRange glyphRange: NSRange) -> Int {
        guard let textView, !textView.foldedRanges.isEmpty else { return 0 }
        let count = glyphRange.length
        var properties = [NSLayoutManager.GlyphProperty](repeating: [], count: count)
        var changed = false
        for index in 0..<count {
            if textView.isFolded(charIndexes[index]) {
                properties[index] = .null
                changed = true
            } else {
                properties[index] = props[index]
            }
        }
        guard changed else { return 0 }
        layoutManager.setGlyphs(glyphs, properties: properties, characterIndexes: charIndexes, font: aFont,
                                forGlyphRange: glyphRange)
        return count
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
                       forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        if let textView, textView.isFolded(charIndex) { return .zeroAdvancement }
        return action
    }
}

extension SyntaxTextView {
    /// Folds after an edit: folds behind it move, folds the edit touches are dropped (opened).
    static func shiftedFolds(_ folds: [NSRange], edit: NSRange, replacementLength: Int) -> [NSRange] {
        let delta = replacementLength - edit.length
        return folds.compactMap { fold in
            if edit.location >= NSMaxRange(fold) { return fold }
            if NSMaxRange(edit) <= fold.location { return NSRange(location: fold.location + delta, length: fold.length) }
            return nil
        }
    }

    func isFolded(_ characterIndex: Int) -> Bool {
        // Called for every glyph during layout: binary search over the merged folds.
        var low = 0
        var high = mergedFoldedRanges.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let range = mergedFoldedRanges[middle]
            if characterIndex < range.location {
                high = middle - 1
            } else if characterIndex >= NSMaxRange(range) {
                low = middle + 1
            } else {
                return true
            }
        }
        return false
    }

    /// Sorted, non-overlapping union of `ranges`.
    static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.filter({ $0.length > 0 }).sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSRange(location: last.location,
                                                   length: max(NSMaxRange(last), NSMaxRange(range)) - last.location)
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// Folds the section or block at the caret, or unfolds it when it is folded.
    func toggleFoldAtCaret() {
        let ns = string as NSString
        let caret = min(selectedRange().location, ns.length)
        if let index = foldedRanges.firstIndex(where: { NSLocationInRange(caret, $0) || $0.location == caret }) {
            setFolds(foldedRanges.enumerated().filter { $0.offset != index }.map(\.element))
            return
        }
        let line = SyntaxTextView.lineIndex(of: caret, in: ns)
        guard let fold = FoldingEngine.fold(atLine: line, in: string, languageId: languageId) else {
            NSSound.beep()
            return
        }
        if let existing = foldedRanges.firstIndex(where: { NSEqualRanges($0, fold) }) {
            setFolds(foldedRanges.enumerated().filter { $0.offset != existing }.map(\.element))
        } else {
            // Nested folds inside the new one are absorbed by it.
            let kept = foldedRanges.filter { NSIntersectionRange($0, fold).length == 0 }
            setFolds(kept + [fold])
            setSelectedRange(NSRange(location: fold.location, length: 0))
        }
    }

    func foldAllSections() {
        let sections = FoldingEngine.sectionFolds(in: string, languageId: languageId)
        guard !sections.isEmpty else {
            NSSound.beep()
            return
        }
        // Keep only the outermost folds.
        var outer: [NSRange] = []
        for fold in sections where !outer.contains(where: { NSIntersectionRange($0, fold).length == fold.length }) {
            outer.append(fold)
        }
        setFolds(outer)
    }

    func unfoldAll() {
        setFolds([])
    }

    /// Replaces the folds and lays the text out again.
    func setFolds(_ folds: [NSRange]) {
        let length = (string as NSString).length
        let previous = foldedRanges
        foldedRanges = folds.filter { NSMaxRange($0) <= length }.sorted { $0.location < $1.location }
        guard let layoutManager else { return }
        for range in previous + foldedRanges where NSMaxRange(range) <= length {
            layoutManager.invalidateGlyphs(forCharacterRange: range, changeInLength: 0, actualCharacterRange: nil)
            layoutManager.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
        }
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    /// Draws a "⋯" marker where folded text is hidden (click it to unfold).
    func drawFoldMarkers(in dirtyRect: NSRect) {
        foldHitAreas.removeAll()
        guard !foldedRanges.isEmpty, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        let font = NSFont.systemFont(ofSize: max(9, options.fontSize - 2), weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(theme.textColor).withAlphaComponent(0.7)]
        for fold in foldedRanges where fold.location > 0 && fold.location <= ns.length {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: fold.location - 1, length: 1),
                                                  actualCharacterRange: nil)
            var anchor = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            anchor.origin.x += textContainerOrigin.x
            anchor.origin.y += textContainerOrigin.y
            if ns.character(at: fold.location - 1) == 10 {
                // The visible line is empty: start at its beginning.
                anchor.size.width = 0
            }
            let label = "⋯" as NSString
            let size = label.size(withAttributes: attributes)
            let pill = NSRect(x: anchor.maxX + 6, y: anchor.midY - size.height / 2 - 1,
                              width: size.width + 12, height: size.height + 2)
            guard pill.intersects(dirtyRect) else {
                foldHitAreas.append((pill, fold))
                continue
            }
            NSColor(theme.textColor).withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
            label.draw(at: NSPoint(x: pill.minX + 6, y: pill.minY + 1), withAttributes: attributes)
            foldHitAreas.append((pill, fold))
        }
    }

    /// Clicking a fold marker unfolds that fold.
    func unfoldMarker(at point: NSPoint) -> Bool {
        guard let hit = foldHitAreas.first(where: { $0.rect.contains(point) }) else { return false }
        setFolds(foldedRanges.filter { !NSEqualRanges($0, hit.range) })
        setSelectedRange(NSRange(location: hit.range.location, length: 0))
        return true
    }
}
#endif
