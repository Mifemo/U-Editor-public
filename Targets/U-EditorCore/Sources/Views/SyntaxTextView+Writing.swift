import AppKit

/// Writing aids drawn by the text view: typewriter scrolling (the caret line stays in the middle) and focus dimming
/// (everything but the current sentence or paragraph is faded, in Focus mode).
extension SyntaxTextView {
    /// With typewriter scrolling the text gets half a window of space above and below, so the first and last lines
    /// can reach the middle too.
    func updateTypewriterInset() {
        guard let clip = enclosingScrollView?.contentView else { return }
        let height: CGFloat = options.typewriterScrolling ? max(10, (clip.bounds.height / 2).rounded() - 20) : 10
        if textContainerInset.height != height {
            textContainerInset = NSSize(width: textContainerInset.width, height: height)
        }
    }

    /// Scrolls so the caret line is in the middle of the editor (typewriter scrolling).
    func centerCaretLine() {
        guard options.typewriterScrolling, let layoutManager, let scrollView = enclosingScrollView else { return }
        let ns = string as NSString
        let location = min(selectedRange().location, ns.length)
        let lineRect: NSRect
        if ns.length == 0 || (location == ns.length && ns.character(at: ns.length - 1) == 10) {
            lineRect = layoutManager.extraLineFragmentRect
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: min(location, ns.length - 1))
            lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        let clip = scrollView.contentView
        let caretY = lineRect.midY + textContainerOrigin.y
        let maxY = max(0, frame.height - clip.bounds.height)
        let target = min(maxY, max(0, caretY - clip.bounds.height / 2))
        guard abs(clip.bounds.origin.y - target) > 0.5 else { return }
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: target))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The text that stays bright in Focus mode, or nil when dimming is off.
    var focusRange: NSRange? {
        guard isProseMode, selectedRange().length == 0 else { return nil }
        switch options.focusDimming {
        case "sentence": return FocusRanges.sentence(at: selectedRange().location, in: string)
        case "paragraph": return FocusRanges.paragraph(at: selectedRange().location, in: string)
        default: return nil
        }
    }

    /// Covers everything outside the focus range with the background color, half transparent.
    func drawFocusDimming(in dirtyRect: NSRect) {
        guard let focus = focusRange, let layoutManager, let textContainer else { return }
        let origin = textContainerOrigin
        let path = NSBezierPath(rect: visibleRect)
        if focus.length > 0 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: focus, actualCharacterRange: nil)
            layoutManager.enumerateEnclosingRects(forGlyphRange: glyphs,
                                                  withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                                  in: textContainer) { rect, _ in
                path.appendRect(rect.offsetBy(dx: origin.x, dy: origin.y))
            }
        }
        path.windingRule = .evenOdd
        NSColor(theme.backgroundColor).withAlphaComponent(0.62).setFill()
        path.fill()
    }
}

/// Sticky scroll: the headers of the scopes around the top line are drawn pinned at the top; clicking one jumps to it.
extension SyntaxTextView {
    /// Redraws the pinned headers when the view scrolls (scrolling moves drawn tiles instead of redrawing them).
    @objc func stickyScrollBoundsChanged(_ note: Notification) {
        guard options.stickyScroll else { return }
        if !lastStickyBand.isEmpty { setNeedsDisplay(lastStickyBand) }
        let lineHeight = layoutManager?.defaultLineHeight(for: editorFont) ?? 16
        setNeedsDisplay(NSRect(x: visibleRect.minX, y: visibleRect.minY, width: visibleRect.width,
                               height: lineHeight * options.lineSpacing * 3 + 8))
    }

    func observeScrollingForStickyHeaders() {
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: clip)
        NotificationCenter.default.addObserver(self, selector: #selector(stickyScrollBoundsChanged(_:)),
                                               name: NSView.boundsDidChangeNotification, object: clip)
    }

    func drawStickyHeaders() {
        stickyHitAreas = []
        lastStickyBand = .zero
        guard options.stickyScroll, let layoutManager, let textContainer, let textStorage else { return }
        let ns = string as NSString
        guard ns.length > 0, ns.length < 2_000_000 else { return }
        let origin = textContainerOrigin
        let top = visibleRect.minY
        guard top > origin.y + 4 else { return }
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: top - origin.y + 2), in: textContainer)
        let firstCharacter = layoutManager.characterIndexForGlyph(at: glyph)
        let firstLine = SyntaxTextView.lineIndex(of: min(firstCharacter, ns.length), in: ns)
        let prefixText = ns.substring(to: NSMaxRange(ns.lineRange(for: NSRange(location: min(firstCharacter, ns.length), length: 0))))
        var lines = prefixText.components(separatedBy: "\n")
        if lines.count > firstLine + 1 { lines = Array(lines.prefix(firstLine + 1)) }
        let headers = StickyScroll.headerLines(in: lines, firstVisible: firstLine, isMarkdown: documentKind == .markdown,
                                               tabWidth: options.tabWidth)
        guard !headers.isEmpty else { return }
        let lineHeight = layoutManager.defaultLineHeight(for: editorFont) * options.lineSpacing
        let band = NSRect(x: visibleRect.minX, y: top, width: visibleRect.width, height: lineHeight * CGFloat(headers.count) + 4)
        NSColor(theme.backgroundColor).setFill()
        band.fill()
        NSColor(theme.textColor).withAlphaComponent(0.04).setFill()
        band.fill()
        NSColor(theme.textColor).withAlphaComponent(0.15).setFill()
        NSRect(x: band.minX, y: band.maxY - 1, width: band.width, height: 1).fill()
        lastStickyBand = band
        // Character offsets of the header lines.
        var lineStarts: [Int] = [0]
        var location = 0
        for line in lines.dropLast() {
            location += (line as NSString).length + 1
            lineStarts.append(location)
        }
        let baseSize = editorFont.pointSize
        for (row, line) in headers.enumerated() where line < lineStarts.count {
            let start = lineStarts[line]
            var range = ns.lineRange(for: NSRange(location: start, length: 0))
            if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == 10 { range.length -= 1 }
            let rect = NSRect(x: origin.x + textContainer.lineFragmentPadding, y: top + 2 + CGFloat(row) * lineHeight,
                              width: max(0, visibleRect.width - origin.x - 16), height: lineHeight)
            // Normalize scaled heading fonts to the base size so the text fits within lineHeight.
            let snippet = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: range))
            snippet.enumerateAttribute(.font, in: NSRange(location: 0, length: snippet.length)) { val, sub, _ in
                guard let f = val as? NSFont, f.pointSize > baseSize else { return }
                snippet.addAttribute(.font, value: NSFont(descriptor: f.fontDescriptor, size: baseSize) ?? editorFont, range: sub)
            }
            snippet.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            stickyHitAreas.append((NSRect(x: band.minX, y: rect.minY, width: band.width, height: lineHeight), line))
        }
    }

    /// A click on a pinned header scrolls to that line; true when handled.
    func handleStickyHeaderClick(at point: NSPoint) -> Bool {
        guard let hit = stickyHitAreas.first(where: { $0.rect.contains(point) }) else { return false }
        scrollAndSelect(line: hit.line)
        return true
    }
}
