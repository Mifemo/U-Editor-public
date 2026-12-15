import Foundation
#if os(macOS)
import AppKit

/// AI inline suggestions (Settings › AI › Inline suggestions): after a short pause at the end of a line the editor asks
/// `InlineSuggestionService` what comes next and shows the answer as gray ghost text. Tab inserts it (one undo step),
/// Esc, typing or moving the caret dismisses it.
extension SyntaxTextView {
    /// Delay after the last keystroke before a suggestion is requested.
    static let inlineSuggestionDelay: TimeInterval = 0.75

    /// Called on every edit: drops the visible suggestion and schedules a new request.
    func scheduleInlineSuggestion() {
        inlineSuggestionGeneration += 1
        dismissInlineSuggestion()
        guard options.inlineSuggestions, isEditable, window?.firstResponder === self else { return }
        let generation = inlineSuggestionGeneration
        inlineSuggestionTimer = Timer.scheduledTimer(withTimeInterval: Self.inlineSuggestionDelay, repeats: false) { [weak self] _ in
            self?.requestInlineSuggestion(generation: generation)
        }
    }

    /// Hides the suggestion and cancels a pending request.
    func dismissInlineSuggestion() {
        inlineSuggestionTimer?.invalidate()
        inlineSuggestionTimer = nil
        inlineSuggestionTask?.cancel()
        inlineSuggestionTask = nil
        if inlineSuggestion != nil {
            inlineSuggestion = nil
            setNeedsDisplay(visibleRect)
        }
    }

    /// Selection changes that leave the suggestion's position dismiss it.
    func dismissInlineSuggestionIfCaretMoved() {
        guard let suggestion = inlineSuggestion else { return }
        let selection = selectedRange()
        if selection.length > 0 || selection.location != suggestion.location {
            dismissInlineSuggestion()
        }
    }

    /// Tab: inserts the visible suggestion. Returns false when there is none at the caret.
    func acceptInlineSuggestion() -> Bool {
        guard let suggestion = inlineSuggestion,
              selectedRange() == NSRange(location: suggestion.location, length: 0),
              suggestion.location <= (string as NSString).length else { return false }
        inlineSuggestion = nil
        let length = (suggestion.text as NSString).length
        replace(NSRange(location: suggestion.location, length: 0), with: suggestion.text,
                select: NSRange(location: suggestion.location + length, length: 0))
        setNeedsDisplay(visibleRect)
        return true
    }

    /// The text before and after the caret to send, or nil when the caret is not at the end of a line with enough
    /// context.
    static func inlineSuggestionContext(in text: NSString, caret: Int) -> (prefix: String, suffix: String)? {
        guard caret >= 0, caret <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        var lineEnd = NSMaxRange(line)
        if lineEnd > line.location, text.character(at: lineEnd - 1) == 10 { lineEnd -= 1 }
        let rest = text.substring(with: NSRange(location: caret, length: max(0, lineEnd - caret)))
        guard rest.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }

        var prefixStart = max(0, caret - InlineSuggestionService.prefixLimit)
        if prefixStart > 0 { prefixStart = NSMaxRange(text.rangeOfComposedCharacterSequence(at: prefixStart - 1)) }
        let prefix = text.substring(with: NSRange(location: prefixStart, length: caret - prefixStart))
        guard prefix.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return nil }

        var suffixEnd = min(text.length, caret + InlineSuggestionService.suffixLimit)
        if suffixEnd < text.length, suffixEnd > caret {
            suffixEnd = text.rangeOfComposedCharacterSequence(at: suffixEnd).location
        }
        let suffix = text.substring(with: NSRange(location: caret, length: max(0, suffixEnd - caret)))
        return (prefix, suffix)
    }

    private func requestInlineSuggestion(generation: Int) {
        inlineSuggestionTimer = nil
        guard generation == inlineSuggestionGeneration, options.inlineSuggestions else { return }
        let selection = selectedRange()
        guard selection.length == 0,
              let context = Self.inlineSuggestionContext(in: string as NSString, caret: selection.location) else { return }
        let caret = selection.location
        let language = languageId
        inlineSuggestionTask?.cancel()
        inlineSuggestionTask = Task { [weak self] in
            let result = try? await InlineSuggestionService.suggestion(prefix: context.prefix, suffix: context.suffix,
                                                                       language: language)
            await MainActor.run {
                guard let self, !Task.isCancelled, generation == self.inlineSuggestionGeneration,
                      let result, self.selectedRange() == NSRange(location: caret, length: 0) else { return }
                self.inlineSuggestion = (caret, result)
                self.setNeedsDisplay(self.visibleRect)
            }
        }
    }

    /// Draws the first line of the suggestion after the caret (plus "+N lines" for longer ones).
    func drawInlineSuggestion() {
        guard let suggestion = inlineSuggestion, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        guard suggestion.location <= ns.length else { return }
        var lines = suggestion.text.components(separatedBy: "\n")
        var firstLine = lines.removeFirst()
        if firstLine.isEmpty, let next = lines.first {
            // The suggestion starts on the next line.
            firstLine = "↵ " + next.trimmingCharacters(in: .whitespaces)
            lines.removeFirst()
        }
        let origin = textContainerOrigin
        let font = editorFont

        // Baseline and x position of the caret.
        let location = suggestion.location
        var x: CGFloat
        var baseline: CGFloat
        if location > 0, ns.character(at: location - 1) != 10 {
            let glyph = layoutManager.glyphIndexForCharacter(at: location - 1)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let box = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
            x = box.maxX
            baseline = lineRect.minY + layoutManager.location(forGlyphAt: glyph).y
        } else {
            let lineRect: NSRect
            if location >= ns.length {
                lineRect = layoutManager.extraLineFragmentRect
            } else {
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: location),
                                                          effectiveRange: nil)
            }
            guard !lineRect.isEmpty else { return }
            x = lineRect.minX + textContainer.lineFragmentPadding
            baseline = lineRect.maxY - (lineRect.height - (font.ascender - font.descender)) / 2 + font.descender
        }
        x += origin.x
        baseline += origin.y

        let color = NSColor(theme.textColor).withAlphaComponent(0.38)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let point = NSPoint(x: x, y: baseline - font.ascender)
        (firstLine as NSString).draw(at: point, withAttributes: attributes)

        if !lines.isEmpty {
            let width = (firstLine as NSString).size(withAttributes: attributes).width
            let hint = "  ⇥ +\(lines.count) line\(lines.count == 1 ? "" : "s")"
            let hintFont = NSFont.systemFont(ofSize: max(9, font.pointSize - 3), weight: .medium)
            (hint as NSString).draw(at: NSPoint(x: x + width, y: baseline - hintFont.ascender),
                                    withAttributes: [.font: hintFont, .foregroundColor: color])
        }
    }
}
#endif
