import Foundation
#if os(macOS)
import AppKit

/// The editor's minimap (Settings › Editor › Show minimap): it replaces the vertical scroller and draws the whole
/// document in miniature with its syntax colors, the visible part as a frame. Click or drag to scroll.
/// The miniature is rendered into a cached image after the text or its colors change.
final class MinimapScroller: NSScroller {
    static let width: CGFloat = 96
    private static let characterWidth: CGFloat = 1.2
    private static let maxLineHeight: CGFloat = 2.5

    weak var textView: NSTextView?
    var backgroundColor: NSColor = .textBackgroundColor
    private var cache: NSImage?
    private var cacheSize: NSSize = .zero
    private var isCacheValid = false
    private var renderWork: DispatchWorkItem?
    private var observer: NSObjectProtocol?
    private var scrollObserver: NSObjectProtocol?

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        width
    }

    override class var isCompatibleWithOverlayScrollers: Bool { false }

    override var isFlipped: Bool { true }

    func attach(to textView: NSTextView) {
        self.textView = textView
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                          object: textView.textStorage, queue: .main) { [weak self] _ in
            self?.invalidateMiniature()
        }
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        if let clipView = textView.enclosingScrollView?.contentView {
            clipView.postsBoundsChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                                     object: clipView, queue: .main) { [weak self] _ in
                self?.needsDisplay = true
            }
        }
        invalidateMiniature()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
    }

    /// Re-renders shortly (typing and highlighting change the text storage often).
    func invalidateMiniature() {
        renderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.isCacheValid = false
            self?.needsDisplay = true
        }
        renderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    // MARK: Geometry

    private var lineCount: Int {
        guard let text = textView?.string as NSString?, text.length > 0 else { return 1 }
        var count = 1
        var index = 0
        while true {
            let range = text.range(of: "\n", options: [], range: NSRange(location: index, length: text.length - index))
            if range.location == NSNotFound { break }
            count += 1
            index = range.location + 1
        }
        return count
    }

    /// Height of one text line in the minimap (smaller for long documents, so the whole text always fits).
    private func lineHeight(lines: Int) -> CGFloat {
        min(Self.maxLineHeight, max(0.001, bounds.height / CGFloat(max(1, lines))))
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        backgroundColor.blended(withFraction: 0.04, of: .gray)?.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        guard let textView else { return }

        let lines = lineCount
        let height = lineHeight(lines: lines)
        if !isCacheValid || cacheSize != bounds.size {
            cache = renderMiniature(lines: lines, lineHeight: height)
            cacheSize = bounds.size
            isCacheValid = true
        }
        cache?.draw(in: NSRect(origin: .zero, size: bounds.size), from: .zero, operation: .sourceOver, fraction: 1,
                    respectFlipped: true, hints: nil)

        // The visible part of the document.
        let contentHeight = CGFloat(lines) * height
        let documentHeight = max(1, textView.bounds.height)
        let visible = textView.visibleRect
        let frameY = visible.minY / documentHeight * contentHeight
        let frameH = min(bounds.height - frameY, max(8, visible.height / documentHeight * contentHeight))
        let frame = NSRect(x: 1, y: frameY, width: bounds.width - 1, height: frameH)
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        frame.fill()
        NSColor.labelColor.withAlphaComponent(0.18).setStroke()
        NSBezierPath(rect: frame.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    /// The text as colored bars: one bar per run of non-space characters, in the run's text color.
    private func renderMiniature(lines: Int, lineHeight: CGFloat) -> NSImage? {
        guard let storage = textView?.textStorage, storage.length > 0, bounds.width > 0, bounds.height > 0 else { return nil }
        // Copied: the image is cached by the scroller, so its drawing block must not capture `self`.
        let size = bounds.size
        let characterWidth = Self.characterWidth
        let image = NSImage(size: size, flipped: true) { [weak storage] _ in
            guard let storage else { return false }
            var lastRow = -1
            let text = storage.string as NSString
            let fallback = NSColor.textColor
            var lineIndex = 0
            var location = 0
            let barHeight = max(0.25, lineHeight * 0.75)
            while location < text.length {
                let lineRange = text.lineRange(for: NSRange(location: location, length: 0))
                let y = CGFloat(lineIndex) * lineHeight
                if y > size.height { break }
                // Long documents: several lines share a pixel row; draw the first of them.
                let row = Int(y.rounded(.down))
                if row == lastRow {
                    lineIndex += 1
                    location = NSMaxRange(lineRange)
                    continue
                }
                lastRow = row
                var column = 0
                var index = lineRange.location
                let end = NSMaxRange(lineRange)
                while index < end {
                    let character = text.character(at: index)
                    if character == 10 || character == 13 { break }
                    if character == 32 || character == 9 {
                        column += character == 9 ? 4 : 1
                        index += 1
                        continue
                    }
                    // A run of visible characters with the same color.
                    var effective = NSRange(location: 0, length: 0)
                    let color = storage.attribute(.foregroundColor, at: index, effectiveRange: &effective) as? NSColor ?? fallback
                    var runEnd = index
                    let limit = min(end, NSMaxRange(effective))
                    while runEnd < limit {
                        let next = text.character(at: runEnd)
                        if next == 32 || next == 9 || next == 10 || next == 13 { break }
                        runEnd += 1
                    }
                    let x = 4 + CGFloat(column) * characterWidth
                    if x < size.width {
                        color.withAlphaComponent(0.55).setFill()
                        NSRect(x: x, y: y, width: CGFloat(runEnd - index) * characterWidth, height: max(barHeight, 0.75)).fill()
                    }
                    column += runEnd - index
                    index = max(runEnd, index + 1)
                }
                lineIndex += 1
                location = end
            }
            return true
        }
        return image
    }

    // MARK: Scrolling

    override func mouseDown(with event: NSEvent) {
        scroll(to: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with event: NSEvent) {
        scroll(to: convert(event.locationInWindow, from: nil))
    }

    /// Centers the editor on the document position under `point`.
    private func scroll(to point: NSPoint) {
        guard let textView, let scrollView = textView.enclosingScrollView else { return }
        let lines = lineCount
        let contentHeight = CGFloat(lines) * lineHeight(lines: lines)
        let fraction = min(max(point.y / max(1, contentHeight), 0), 1)
        let visibleHeight = scrollView.contentView.bounds.height
        let target = fraction * textView.bounds.height - visibleHeight / 2
        let y = min(max(0, target), max(0, textView.bounds.height - visibleHeight))
        scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.origin.x, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        needsDisplay = true
    }
}
#endif
