import AppKit

/// Column rulers, indentation guides (code only) and trailing-whitespace shading, drawn behind the text
/// (Settings › Editor › Display).
extension SyntaxTextView {
    func drawGuides(in rect: NSRect) {
        guard let layoutManager, let textContainer else { return }
        let showIndent = options.indentGuides && !isProseMode
        guard showIndent || !options.rulerColumns.isEmpty || options.showTrailingWhitespace || options.fixedFormEnd != nil
        else { return }
        let origin = textContainerOrigin
        let textColor = NSColor(theme.textColor)
        let charWidth = ("0" as NSString).size(withAttributes: [.font: editorFont]).width
        let textStartX = origin.x + textContainer.lineFragmentPadding

        // Fixed-form languages: the sequence area (columns 1-6) and the ignored tail past the code area are shaded.
        if let end = options.fixedFormEnd {
            textColor.withAlphaComponent(0.05).setFill()
            NSRect(x: textStartX, y: rect.minY, width: 6 * charWidth, height: rect.height).intersection(rect).fill()
            let tailX = textStartX + CGFloat(end) * charWidth
            if tailX < rect.maxX {
                NSRect(x: max(tailX, rect.minX), y: rect.minY, width: rect.maxX - max(tailX, rect.minX),
                       height: rect.height).fill()
            }
        }

        // Rulers: full-height lines at fixed columns.
        if !options.rulerColumns.isEmpty {
            textColor.withAlphaComponent(0.12).setFill()
            for column in options.rulerColumns {
                let x = (textStartX + CGFloat(column) * charWidth).rounded(.down) + 0.5
                guard x >= rect.minX - 1, x <= rect.maxX + 1 else { continue }
                NSRect(x: x, y: rect.minY, width: 1, height: rect.height).fill()
            }
        }

        guard showIndent || options.showTrailingWhitespace else { return }
        let ns = string as NSString
        guard ns.length > 0 else { return }
        let visible = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let block = ns.lineRange(for: characters)

        var lineRanges: [NSRange] = []
        var location = block.location
        while location < NSMaxRange(block) {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            lineRanges.append(line)
            location = NSMaxRange(line)
        }
        guard !lineRanges.isEmpty else { return }

        if showIndent {
            let indents = EditorGuides.guideIndents(for: lineRanges.map { ns.substring(with: $0) },
                                                    tabWidth: options.tabWidth)
            let step = max(1, options.tabWidth)
            textColor.withAlphaComponent(0.10).setFill()
            for (index, line) in lineRanges.enumerated() where indents[index] >= step {
                let glyph = layoutManager.glyphIndexForCharacter(at: line.location)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                // With word wrap a long line has several fragments; the guide spans all of them.
                let lineGlyphs = layoutManager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
                let lastFragment = lineGlyphs.length > 0
                    ? layoutManager.lineFragmentRect(forGlyphAt: NSMaxRange(lineGlyphs) - 1, effectiveRange: nil)
                    : fragment
                let top = fragment.minY + origin.y
                let bottom = lastFragment.maxY + origin.y
                // One guide at the start of every indentation level the line is inside.
                var column = 0
                while column < indents[index] {
                    let x = (textStartX + CGFloat(column) * charWidth).rounded(.down) + 0.5
                    NSRect(x: x, y: top, width: 1, height: bottom - top).fill()
                    column += step
                }
            }
        }

        if options.showTrailingWhitespace {
            let caretLine = ns.lineRange(for: NSRange(location: min(selectedRange().location, ns.length), length: 0))
            NSColor.systemRed.withAlphaComponent(0.18).setFill()
            for line in lineRanges where !NSEqualRanges(line, caretLine) {
                guard let trailing = EditorGuides.trailingWhitespace(in: ns.substring(with: line) as NSString) else { continue }
                let range = NSRange(location: line.location + trailing.location, length: trailing.length)
                let trailingGlyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                layoutManager.enumerateEnclosingRects(forGlyphRange: trailingGlyphs,
                                                      withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                      in: textContainer) { box, _ in
                    box.offsetBy(dx: origin.x, dy: origin.y).fill()
                }
            }
        }
    }
}

extension SyntaxTextView {
    /// The caret line's Git blame in small gray text, a few spaces after the line's end.
    func drawInlineBlame() {
        guard !inlineBlame.isEmpty, selectedRange().length == 0, !hasMultipleCursors,
              inlineSuggestion == nil, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        let caret = min(selectedRange().location, ns.length)
        let line = ns.lineRange(for: NSRange(location: caret, length: 0))
        let origin = textContainerOrigin
        guard let (fragment, endX) = lineEnd(of: line, in: ns, layoutManager: layoutManager, textContainer: textContainer)
        else { return }
        var x = endX
        let font = NSFont.systemFont(ofSize: max(9, options.fontSize - 2))
        x += ("    " as NSString).size(withAttributes: [.font: editorFont]).width
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(theme.textColor).withAlphaComponent(0.4),
        ]
        let text = inlineBlame as NSString
        let size = text.size(withAttributes: attributes)
        let y = fragment.minY + (fragment.height - size.height) / 2
        let available = bounds.width - (x + origin.x) - 8
        guard available > 40 else { return }
        text.draw(with: NSRect(x: x + origin.x, y: y + origin.y, width: available, height: size.height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes)
    }
}

extension SyntaxTextView {
    /// Tints merge-conflict blocks: the current side green, the incoming side blue, the markers gray.
    func drawConflictTints(in rect: NSRect) {
        guard MergeConflicts.hasMarkers(string), let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        func fill(_ range: NSRange, _ color: NSColor) {
            guard range.length > 0 else { return }
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var lineRect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            lineRect.origin.x = 0
            lineRect.size.width = bounds.width
            lineRect = lineRect.offsetBy(dx: 0, dy: origin.y)
            guard lineRect.intersects(rect) else { return }
            color.setFill()
            lineRect.intersection(rect).fill(using: .sourceOver)
        }
        for block in MergeConflicts.blocks(in: string) {
            fill(block.range, NSColor.secondaryLabelColor.withAlphaComponent(0.08))
            fill(block.currentRange, NSColor.systemGreen.withAlphaComponent(0.14))
            fill(block.incomingRange, NSColor.systemBlue.withAlphaComponent(0.14))
        }
    }
}

extension SyntaxTextView {
    /// The line where the debugged program is paused: a green band with an arrow at the leading edge.
    func drawExecutionLine(in rect: NSRect) {
        guard let line = executionLine, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        var location = 0
        var current = 0
        while current < line, location < ns.length {
            location = NSMaxRange(ns.lineRange(for: NSRange(location: location, length: 0)))
            current += 1
        }
        guard current == line, location < ns.length || ns.length == 0 else { return }
        let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
        let glyphs = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
        var band = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        band.origin.x = 0
        band.size.width = bounds.width
        band.origin.y += textContainerOrigin.y
        guard band.intersects(rect) else { return }
        NSColor.systemGreen.withAlphaComponent(0.18).setFill()
        band.intersection(rect).fill(using: .sourceOver)
        NSColor.systemGreen.withAlphaComponent(0.8).setFill()
        NSRect(x: 0, y: band.minY, width: 3, height: band.height).fill()
    }

    /// The last line fragment of `line` (a line range, with or without its newline) and the x after its text, in
    /// text-container coordinates; nil when the line has no fragment.
    func lineEnd(of line: NSRange, in ns: NSString, layoutManager: NSLayoutManager,
                 textContainer: NSTextContainer) -> (fragment: NSRect, x: CGFloat)? {
        var line = line
        if line.length > 0, ns.character(at: NSMaxRange(line) - 1) == 10 { line.length -= 1 }
        if line.length > 0 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return nil }
            let lastGlyph = NSMaxRange(glyphs) - 1
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil)
            let x = layoutManager.boundingRect(forGlyphRange: NSRange(location: lastGlyph, length: 1), in: textContainer).maxX
            return (fragment, x)
        } else if line.location < ns.length {
            let glyph = layoutManager.glyphIndexForCharacter(at: line.location)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            return (fragment, fragment.minX + textContainer.lineFragmentPadding)
        } else {
            let fragment = layoutManager.extraLineFragmentRect
            guard !fragment.isEmpty else { return nil }
            return (fragment, fragment.minX + textContainer.lineFragmentPadding)
        }
    }

    /// The 0-based line whose code lens text (drawn first after the line, see `drawInlayHints`) is under `point`.
    func codeLensLine(at point: NSPoint) -> Int? {
        guard !codeLensText.isEmpty, onCodeLensClick != nil, let layoutManager, let textContainer,
              let (line, _) = position(for: point), let text = codeLensText[line] else { return nil }
        let ns = string as NSString
        guard ns.length > 0 else { return nil }
        var location = 0
        for _ in 0..<line {
            location = NSMaxRange(ns.lineRange(for: NSRange(location: location, length: 0)))
            if location >= ns.length { return nil }
        }
        let range = ns.lineRange(for: NSRange(location: location, length: 0))
        guard let (fragment, x) = lineEnd(of: range, in: ns, layoutManager: layoutManager, textContainer: textContainer)
        else { return nil }
        let origin = textContainerOrigin
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: max(9, options.fontSize - 2))]
        let gap = ("  " as NSString).size(withAttributes: [.font: editorFont]).width
        let start = x + gap + origin.x
        let available = bounds.width - start - 8
        // The lens text is the first part of the merged annotation: its first segment up to "   " ends the target.
        let lens = text.components(separatedBy: "   ").first ?? text
        let width = min((lens as NSString).size(withAttributes: attributes).width, available)
        guard width > 0 else { return nil }
        let rect = NSRect(x: start, y: fragment.minY + origin.y, width: width, height: fragment.height)
        return rect.contains(point) ? line : nil
    }

    /// Draws the language server's inlay hints (inferred types, parameter names) after the text of visible lines,
    /// in a faint pill. The caret line is left to the inline blame when that is shown.
    func drawInlayHints(in dirtyRect: NSRect) {
        guard !inlayHints.isEmpty, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        guard ns.length > 0 else { return }
        let origin = textContainerOrigin
        let visible = visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let caretLine = SyntaxTextView.lineIndex(of: min(selectedRange().location, ns.length), in: ns)
        let font = NSFont.systemFont(ofSize: max(9, options.fontSize - 2))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(theme.textColor).withAlphaComponent(0.5),
        ]
        let gap = ("  " as NSString).size(withAttributes: [.font: editorFont]).width
        var lineNumber = SyntaxTextView.lineIndex(of: min(characters.location, ns.length), in: ns)
        var location = ns.lineRange(for: NSRange(location: min(characters.location, ns.length), length: 0)).location
        let end = min(NSMaxRange(characters), ns.length)
        while location <= end {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            if let text = inlayHints[lineNumber], !(lineNumber == caretLine && !inlineBlame.isEmpty),
               let (fragment, x) = lineEnd(of: line, in: ns, layoutManager: layoutManager, textContainer: textContainer) {
                let label = text as NSString
                let size = label.size(withAttributes: attributes)
                let available = bounds.width - (x + gap + origin.x) - 8
                if available > 30 {
                    let width = min(size.width, available)
                    let rect = NSRect(x: x + gap + origin.x, y: fragment.minY + origin.y + (fragment.height - size.height) / 2,
                                      width: width, height: size.height)
                    if rect.insetBy(dx: -4, dy: -2).intersects(dirtyRect) {
                        NSColor(theme.textColor).withAlphaComponent(0.06).setFill()
                        NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -1), xRadius: 4, yRadius: 4).fill()
                        label.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                   attributes: attributes)
                    }
                }
            }
            let next = NSMaxRange(line)
            if next <= location || next >= ns.length { break }
            location = next
            lineNumber += 1
        }
    }
}

extension SyntaxTextView {
    /// The glyph that goes before an Error Lens message, so the severity never depends on color alone.
    static func errorLensGlyph(for severity: DiagnosticSeverity) -> String {
        switch severity {
        case .error: return "✖︎"
        case .warning: return "▲"
        case .information: return "ⓘ"
        case .hint: return "•"
        }
    }

    /// The color of an Error Lens pill.
    static func errorLensColor(for severity: DiagnosticSeverity) -> NSColor {
        switch severity {
        case .error: return .systemRed
        case .warning: return .systemOrange
        case .information: return .systemBlue
        case .hint: return .systemGray
        }
    }

    /// The message to show for a line: the first line of the most severe problem's text, whitespace trimmed.
    static func errorLensText(for diagnostics: [Diagnostic]) -> (severity: DiagnosticSeverity, text: String)? {
        guard let worst = diagnostics.min(by: { $0.severity < $1.severity }) else { return nil }
        let first = worst.message.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? worst.message
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return (worst.severity, errorLensGlyph(for: worst.severity) + " " + trimmed)
    }

    /// Error Lens: after the text of each visible line that has problems, the most severe one's message in a tinted
    /// pill (Settings › Editor › Error Lens). It starts after the line's inlay hint, if there is one.
    func drawErrorLens(in dirtyRect: NSRect) {
        guard errorLens, !editorDiagnostics.isEmpty, let layoutManager, let textContainer else { return }
        let ns = string as NSString
        guard ns.length > 0 else { return }
        var byLine: [Int: [Diagnostic]] = [:]
        for diagnostic in editorDiagnostics { byLine[diagnostic.range.start.line, default: []].append(diagnostic) }
        let origin = textContainerOrigin
        let visible = visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: textContainer)
        let characters = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let font = NSFont.systemFont(ofSize: max(9, options.fontSize - 2))
        let gap = ("  " as NSString).size(withAttributes: [.font: editorFont]).width
        var lineNumber = SyntaxTextView.lineIndex(of: min(characters.location, ns.length), in: ns)
        var location = ns.lineRange(for: NSRange(location: min(characters.location, ns.length), length: 0)).location
        let end = min(NSMaxRange(characters), ns.length)
        while location <= end {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            if let found = byLine[lineNumber], let (severity, text) = SyntaxTextView.errorLensText(for: found),
               let (fragment, lineX) = lineEnd(of: line, in: ns, layoutManager: layoutManager, textContainer: textContainer) {
                var x = lineX + gap
                if let hint = inlayHints[lineNumber] {
                    x += (hint as NSString).size(withAttributes: [.font: font]).width + gap
                }
                let color = SyntaxTextView.errorLensColor(for: severity)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let label = text as NSString
                let size = label.size(withAttributes: attributes)
                let available = bounds.width - (x + origin.x) - 8
                if available > 40 {
                    let rect = NSRect(x: x + origin.x, y: fragment.minY + origin.y + (fragment.height - size.height) / 2,
                                      width: min(size.width, available), height: size.height)
                    if rect.insetBy(dx: -4, dy: -2).intersects(dirtyRect) {
                        color.withAlphaComponent(0.12).setFill()
                        NSBezierPath(roundedRect: rect.insetBy(dx: -4, dy: -1), xRadius: 4, yRadius: 4).fill()
                        label.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                   attributes: attributes)
                    }
                }
            }
            let next = NSMaxRange(line)
            if next <= location || next >= ns.length { break }
            location = next
            lineNumber += 1
        }
    }
}
