import SwiftUI

#if os(macOS)
import AppKit
import Foundation

/// Editor behaviour and look chosen in Settings > Editor; handed to `SyntaxTextView` on every update.
struct EditorOptions: Equatable {
    var fontName: String = ""
    var fontSize: CGFloat = 14
    /// Line height multiple (1.0 = font default).
    var lineSpacing: CGFloat = 1.2
    var tabWidth: Int = 4
    var insertSpaces = true
    var wordWrap = true
    var showLineNumbers = true
    var highlightCurrentLine = true
    var showInvisibles = false
    var autoIndent = true
    var autoClosePairs = true
    var spellCheck = false
    var completionsEnabled = true
    var snippets = true
    var listContinuation = true
    var smartTypography = false
    /// Tree-sitter + lexer (automatic) or lexer only.
    var syntaxEngine: SyntaxEngine = .automatic
    /// Markdown/LaTeX headings in larger type.
    var scaledHeadings = true
    /// A miniature of the document in place of the vertical scroller.
    var showMinimap = false
    var indentGuides = true
    var rulerColumns: [Int] = []
    /// Last code column of a fixed-form language (COBOL, Fortran 77): the sequence area and everything past it is shaded.
    var fixedFormEnd: Int? = nil
    var showTrailingWhitespace = false
    /// The caret line stays in the middle of the editor.
    var typewriterScrolling = false
    /// "sentence" or "paragraph": the rest of a prose document is faded (Focus mode); "off" otherwise.
    var focusDimming = "off"
    /// The headers of the scopes around the top line stay pinned at the top.
    var stickyScroll = true
    /// Matching brackets share a color per nesting level (code only).
    var bracketPairColors = false
    /// AI suggestions as ghost text while typing (Settings › AI › Inline suggestions).
    var inlineSuggestions = false
    /// Inline results, calc blocks and table formulas (Settings › Editor › Calculations).
    var calc = CalcOptions()
    /// Vim mode (Editor ▸ Vim Mode) and the `.vimrc` subset it starts with.
    var vimMode = false
    var vimRC = ""

    /// One level of indentation as typed by Tab.
    var indentUnit: String { insertSpaces ? String(repeating: " ", count: max(1, tabWidth)) : "\t" }
}

/// Caret position reported to the host: 0-based line and column (UTF-16) plus the selected length in characters.
struct EditorCursor: Equatable {
    var line: Int = 0
    var column: Int = 0
    var selectionLength: Int = 0
    var selectedLineCount: Int = 0
}

/// SwiftUI wrapper around `SyntaxTextView`: syntax highlighting, line numbers, diagnostics, completion and hover.
struct SyntaxHighlightingEditorView: NSViewRepresentable {
    @Binding var text: String
    var languageId: String?
    var theme: Theme
    var options: EditorOptions = EditorOptions()
    var diagnostics: [Diagnostic] = []
    /// Per-line working-tree change markers, keyed by 0-based line.
    /// Drawn as colored bars in the gutter.
    var diffMarkers: [Int: DiffMarker] = [:]
    /// 1-based lines with a breakpoint; drawn as markers in the gutter.
    var breakpoints: Set<Int> = []
    /// Git blame of the caret line, drawn after the line's text ("" for none).
    var inlineBlame: String = ""
    /// Language-server inlay hints (types, parameter names) per 0-based line, drawn after the line's text.
    var inlayHints: [Int: String] = [:]
    /// Error Lens: the message of the most severe problem of each line, drawn after the line's text.
    var errorLens: Bool = false
    /// 0-based bookmarked lines; drawn as ribbons in the gutter.
    var bookmarks: Set<Int> = []
    /// Note names offered after `[[` in Markdown.
    var noteNames: [String] = []
    /// 1-based lines whose breakpoint has a condition, hit count or log message.
    var conditionalBreakpoints: Set<Int> = []
    /// 0-based line where the debugged program is paused.
    var executionLine: Int? = nil
    /// 0-based line that shows the light bulb in the gutter (the language server has quick fixes there).
    var lightbulbLine: Int? = nil
    /// 0-based lines with a ▶ in the gutter (main functions and tests); the line number still toggles breakpoints.
    var runLines: Set<Int> = []
    /// Semantic tokens from the language server. They belong to a text of `semanticSpansLength` UTF-16 units and are
    /// ignored for any other length; `semanticRevision` changes whenever the tokens do.
    var semanticSpans: [HighlightSpan] = []
    var semanticSpansLength = 0
    var semanticRevision = 0
    /// Fired whenever the caret or the selection moves.
    var onCursorChange: ((EditorCursor) -> Void)? = nil
    /// Vim mode: the mode, pending keys and messages for the status bar (nil when Vim mode is off).
    var onVimStatusChange: ((VimStatus?) -> Void)? = nil
    /// Fired with the selected text (empty when nothing is selected) whenever the selection changes.
    var onSelectionChange: ((String) -> Void)? = nil
    /// Fired with the 0-based (line, character) where the user
    /// Command-clicked. Caller normally sends an LSP definition
    /// request from these coordinates.
    var onCommandClick: ((Int, Int) -> Void)? = nil
    /// Fired when the mouse hovers over a position for ~500ms.
    /// Caller typically requests LSP hover info from the position
    /// and then calls back to display it via the editor's
    /// `.ueShowHover` notification.
    var onHover: ((Int, Int) -> Void)? = nil
    /// Fired (debounced ~150ms) when the caret sits inside an
    /// identifier-or-trigger context. Receives `(line, character)` —
    /// caller queries LSP completion and posts the result via the
    /// `.ueShowCompletions` notification.
    var onRequestCompletion: ((Int, Int, String) -> Void)? = nil
    /// Fired with the caret's 0-based (line, character) after typing `(` or `,` in code (signature help).
    var onRequestSignatureHelp: ((Int, Int) -> Void)? = nil
    /// Fired with the 0-based line when the user clicks a line number (toggles a breakpoint).
    var onGutterClick: ((Int) -> Void)? = nil
    /// A click on a change marker (the bar at the gutter's trailing edge), with the 0-based line.
    var onDiffMarkerClick: ((Int) -> Void)? = nil
    /// A click on the light bulb in the gutter, with the 0-based line.
    var onLightbulbClick: ((Int) -> Void)? = nil
    /// A click on the ▶ in the gutter, with the 0-based line.
    var onRunClick: ((Int) -> Void)? = nil
    /// Click on a code lens text after a line (0-based line).
    var onCodeLensClick: ((Int) -> Void)? = nil
    /// Titles of the code lenses per 0-based line, as drawn first in the line's annotation (the click targets).
    var codeLensText: [Int: String] = [:]
    /// The file being edited (nil for untitled documents).
    var documentPath: String? = nil
    /// The second pane of a split editor (commands go to the focused pane, else to the primary one).
    var isSecondary = false

    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    /// Creates the AppKit view once, when SwiftUI first needs it.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = false
        scrollView.scrollerStyle = .legacy

        let textView = SyntaxTextView(frame: .zero)
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.usesFindPanel = true
        // Code must never be "corrected": smart quotes/dashes and auto-replacement break source files.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.delegate = context.coordinator
        textView.languageId = languageId
        textView.updateWritingToolsBehavior()
        textView.documentPath = documentPath
        textView.isSecondaryEditor = isSecondary
        textView.theme = theme
        textView.layoutManager?.delegate = textView.foldingDelegate
        textView.string = text
        textView.onCommandClick = onCommandClick
        textView.onCodeLensClick = onCodeLensClick
        textView.codeLensText = codeLensText
        textView.onHover = onHover
        textView.onRequestCompletion = options.completionsEnabled ? onRequestCompletion : nil
        textView.onRequestSignatureHelp = onRequestSignatureHelp
        textView.onVimStatus = onVimStatusChange
        textView.semanticSpans = semanticSpans
        textView.semanticSpansLength = semanticSpansLength
        textView.semanticRevision = semanticRevision
        context.coordinator.bind(to: textView)

        scrollView.documentView = textView

        // Line-number ruler on the left edge.
        let ruler = LineNumberRulerView(textView: textView)
        ruler.onLineClick = onGutterClick
        ruler.onDiffMarkerClick = onDiffMarkerClick
        ruler.onLightbulbClick = onLightbulbClick
        ruler.lightbulbLine = lightbulbLine
        ruler.runLines = runLines
        ruler.onRunClick = onRunClick
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = options.showLineNumbers
        // Since macOS 14 views do not clip by default; without this the gutter and the text can draw over each other.
        ruler.clipsToBounds = true
        scrollView.contentView.clipsToBounds = true

        textView.apply(options: options)
        textView.applyTheme()
        textView.applyHighlighting()
        Self.updateMinimap(in: scrollView, textView: textView, visible: options.showMinimap, theme: theme)
        ruler.editorTheme = theme
        ruler.updateThickness()
        context.coordinator.remember(languageId: languageId, theme: theme, options: options, diagnostics: diagnostics)

        context.coordinator.startScrollSync(scrollView)

        if !isSecondary {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }

        return scrollView
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopScrollSync()
    }

    /// Shows the minimap in place of the vertical scroller, or puts the standard scroller back.
    static func updateMinimap(in scrollView: NSScrollView, textView: SyntaxTextView, visible: Bool, theme: Theme) {
        if visible {
            let minimap: MinimapScroller
            if let existing = scrollView.verticalScroller as? MinimapScroller {
                minimap = existing
            } else {
                minimap = MinimapScroller()
                scrollView.scrollerStyle = .legacy
                scrollView.autohidesScrollers = false
                scrollView.verticalScroller = minimap
                minimap.attach(to: textView)
            }
            minimap.backgroundColor = NSColor(theme.backgroundColor)
            minimap.invalidateMiniature()
        } else if scrollView.verticalScroller is MinimapScroller {
            // Toggle to force the scroll view to recreate its own default scroller.
            scrollView.verticalScroller = nil
            scrollView.hasVerticalScroller = false
            scrollView.hasVerticalScroller = true
            scrollView.scrollerStyle = .legacy
            scrollView.autohidesScrollers = false
        }
    }

    /// Pushes new SwiftUI state (bindings, configuration) into the AppKit view. Re-highlights only when something
    /// that affects the colors changed (this runs on every SwiftUI update, e.g. each caret move).
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? SyntaxTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self

        textView.onCommandClick = onCommandClick
        textView.onCodeLensClick = onCodeLensClick
        textView.codeLensText = codeLensText
        textView.onHover = onHover
        textView.onRequestCompletion = options.completionsEnabled ? onRequestCompletion : nil
        textView.onRequestSignatureHelp = onRequestSignatureHelp
        textView.onVimStatus = onVimStatusChange
        textView.editorDiagnostics = diagnostics

        let themeChanged = coordinator.lastThemeId != theme.id
        let optionsChanged = coordinator.lastOptions != options
        let languageChanged = coordinator.lastLanguageId != languageId
        let diagnosticsChanged = coordinator.lastDiagnosticIds != diagnostics.map(\.id)

        textView.languageId = languageId
        textView.documentPath = documentPath
        textView.theme = theme
        if optionsChanged {
            textView.apply(options: options)
            nsView.rulersVisible = options.showLineNumbers
        }
        if themeChanged {
            textView.applyTheme()
        }
        if optionsChanged || themeChanged {
            Self.updateMinimap(in: nsView, textView: textView, visible: options.showMinimap, theme: theme)
        }

        var semanticChanged = false
        if textView.semanticRevision != semanticRevision {
            textView.semanticSpans = semanticSpans
            textView.semanticSpansLength = semanticSpansLength
            textView.semanticRevision = semanticRevision
            semanticChanged = true
        }

        var needsHighlight = themeChanged || optionsChanged || languageChanged || diagnosticsChanged || semanticChanged
        if textView.string != text {
            let selection = textView.selectedRange()
            coordinator.isProgrammaticUpdate = true
            // Folds refer to the old text.
            textView.foldedRanges = []
            textView.string = text
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            coordinator.isProgrammaticUpdate = false
            needsHighlight = true
        }
        if needsHighlight {
            textView.applyHighlighting()
        }
        if languageChanged || optionsChanged || needsHighlight {
            textView.scheduleCalculations(delay: 0)
        }
        coordinator.remember(languageId: languageId, theme: theme, options: options, diagnostics: diagnostics)

        textView.noteNames = noteNames
        if textView.inlineBlame != inlineBlame {
            textView.inlineBlame = inlineBlame
            textView.needsDisplay = true
        }
        if textView.inlayHints != inlayHints {
            textView.inlayHints = inlayHints
            textView.needsDisplay = true
        }
        if textView.errorLens != errorLens {
            textView.errorLens = errorLens
            textView.needsDisplay = true
        }
        if textView.executionLine != executionLine {
            textView.executionLine = executionLine
            textView.needsDisplay = true
        }

        if let ruler = nsView.verticalRulerView as? LineNumberRulerView {
            ruler.editorTheme = theme
            ruler.diffMarkers = diffMarkers
            ruler.breakpoints = breakpoints
            ruler.bookmarks = bookmarks
            ruler.conditionalBreakpoints = conditionalBreakpoints
            ruler.onLineClick = onGutterClick
            ruler.onDiffMarkerClick = onDiffMarkerClick
            ruler.onLightbulbClick = onLightbulbClick
            ruler.lightbulbLine = lightbulbLine
            ruler.runLines = runLines
            ruler.onRunClick = onRunClick
            ruler.updateThickness()
            ruler.needsDisplay = true
        }
    }

    /// Copies text edits back to the binding and reports the cursor position.
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SyntaxHighlightingEditorView
        weak var textView: SyntaxTextView?
        var isProgrammaticUpdate = false
        // What the text view was last configured with (see `updateNSView`).
        var lastThemeId: String?
        var lastOptions: EditorOptions?
        var lastLanguageId: String??
        var lastDiagnosticIds: [UUID] = []
        private var scrollObservers: [NSObjectProtocol] = []
        /// True while the editor scrolls because the preview did (so it does not report that scroll back).
        private var isFollowingPreview = false

        /// Keeps a reference to the owning SwiftUI view so callbacks can update its bindings.
        init(_ parent: SyntaxHighlightingEditorView) {
            self.parent = parent
        }

        deinit { stopScrollSync() }

        /// Editor ↔ preview scroll sync (Settings › Preview › Sync scrolling): reports the scroll position as a
        /// fraction of the document and follows the preview of the same window.
        func startScrollSync(_ scrollView: NSScrollView) {
            stopScrollSync()
            let clipView = scrollView.contentView
            clipView.postsBoundsChangedNotifications = true
            let center = NotificationCenter.default
            scrollObservers.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: clipView,
                                                      queue: .main) { [weak self, weak scrollView] _ in
                guard let self, let scrollView, !self.isFollowingPreview, let window = scrollView.window,
                      UserDefaults.standard.bool(forKey: SettingsKey.previewScrollSync) else { return }
                center.post(name: .ueEditorDidScroll, object: window, userInfo: ["fraction": Coordinator.scrollFraction(of: scrollView)])
            })
            scrollObservers.append(center.addObserver(forName: .uePreviewDidScroll, object: nil,
                                                      queue: .main) { [weak self, weak scrollView] note in
                guard let self, let scrollView, let window = scrollView.window,
                      (note.object as? NSWindow) === window,
                      let fraction = note.userInfo?["fraction"] as? Double else { return }
                let documentHeight = scrollView.documentView?.bounds.height ?? 0
                let visibleHeight = scrollView.contentView.bounds.height
                let y = max(0, documentHeight - visibleHeight) * CGFloat(min(max(fraction, 0), 1))
                self.isFollowingPreview = true
                scrollView.contentView.scroll(to: NSPoint(x: scrollView.contentView.bounds.origin.x, y: y))
                scrollView.reflectScrolledClipView(scrollView.contentView)
                self.isFollowingPreview = false
            })
        }

        func stopScrollSync() {
            for observer in scrollObservers { NotificationCenter.default.removeObserver(observer) }
            scrollObservers.removeAll()
        }

        static func scrollFraction(of scrollView: NSScrollView) -> Double {
            let documentHeight = scrollView.documentView?.bounds.height ?? 0
            let visible = scrollView.contentView.bounds
            let scrollable = documentHeight - visible.height
            guard scrollable > 1 else { return 0 }
            return Double(min(max(visible.origin.y / scrollable, 0), 1))
        }

        /// Remembers the text view so later updates can reach it.
        func bind(to textView: SyntaxTextView) {
            self.textView = textView
        }

        func remember(languageId: String?, theme: Theme, options: EditorOptions, diagnostics: [Diagnostic]) {
            lastLanguageId = .some(languageId)
            lastThemeId = theme.id
            lastOptions = options
            lastDiagnosticIds = diagnostics.map(\.id)
        }

        /// Copies the edited text to the `text` binding (ignored for programmatic updates).
        /// One undo history per document, so Undo after switching tabs never brings back another tab's text.
        private var undoManagers: [String: UndoManager] = [:]

        func undoManager(for view: NSTextView) -> UndoManager? {
            let key = (view as? SyntaxTextView)?.documentPath ?? ""
            if let manager = undoManagers[key] { return manager }
            let manager = UndoManager()
            undoManagers[key] = manager
            return manager
        }

        /// Writing Tools skip front matter, code and math in prose documents.
        func textView(_ textView: NSTextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
            ProtectedRanges.ranges(in: textView.string)
                .map { NSIntersectionRange($0, enclosingRange) }
                .filter { $0.length > 0 }
                .map { NSValue(range: $0) }
        }

        func textDidChange(_ notification: Notification) {
            guard !isProgrammaticUpdate, let textView = notification.object as? SyntaxTextView else { return }
            parent.text = textView.string
            textView.scheduleHighlighting()
            textView.scheduleCalculations()
            if let ruler = textView.enclosingScrollView?.verticalRulerView as? LineNumberRulerView {
                ruler.updateThickness()
                ruler.needsDisplay = true
            }
            reportCursor(textView)
            if textView.onRequestCompletion != nil || textView.options.snippets || !textView.noteNames.isEmpty {
                textView.scheduleCompletionRequest()
            }
            textView.scheduleInlineSuggestion()
        }

        /// Reports the new cursor position and selection to the parent.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? SyntaxTextView else { return }
            reportCursor(textView)
            if let callback = parent.onSelectionChange {
                let range = textView.selectedRange()
                let text = range.length > 0 ? (textView.string as NSString).substring(with: range) : ""
                callback(text)
            }
            textView.updateBracketHighlight()
            if textView.options.typewriterScrolling {
                DispatchQueue.main.async { textView.centerCaretLine() }
            }
            if textView.options.focusDimming != "off" { textView.needsDisplay = true }
            textView.dismissInlineSuggestionIfCaretMoved()
            textView.hideCompletionsIfCaretMoved()
            // Current-line highlight and the highlighted line number follow the caret.
            textView.setNeedsDisplay(textView.visibleRect)
            textView.enclosingScrollView?.verticalRulerView?.needsDisplay = true
        }

        private func reportCursor(_ textView: SyntaxTextView) {
            guard let callback = parent.onCursorChange else { return }
            let nsString = textView.string as NSString
            let selection = textView.selectedRange()
            let location = min(selection.location, nsString.length)
            let line = SyntaxTextView.lineIndex(of: location, in: nsString)
            let lineStart = nsString.lineRange(for: NSRange(location: location, length: 0)).location
            var cursor = EditorCursor(line: line, column: location - lineStart)
            if selection.length > 0, NSMaxRange(selection) <= nsString.length {
                let selected = nsString.substring(with: selection)
                cursor.selectionLength = selected.count
                cursor.selectedLineCount = selected.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
            }
            callback(cursor)
        }
    }
}

/// Working-tree change marker for a single line. Drawn as a 3px
/// colored bar on the inside edge of the line-number gutter.
enum DiffMarker: Equatable, Sendable {
    case added
    case modified
    case deleted
}

/// SwiftUI content for the hover popover. Renders the server's
/// response (often Markdown) in a scrollable monospaced view.
struct HoverPopoverContent: View {
    let text: String

    var body: some View {
        ScrollView {
            // Language servers answer in Markdown (code, emphasis); plain text when it isn't valid Markdown.
            Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                 ?? AttributedString(text))
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
    }
}

/// Left-edge ruler that renders 1-based line numbers next to the editor's NSTextView, plus git change bars and
/// breakpoints. Its width follows the number of digits and the font size, so numbers never run into the text.
final class LineNumberRulerView: NSRulerView {
    weak var textView: SyntaxTextView?
    var editorTheme: Theme = .xcodeLight
    /// Per-line working-tree change markers. Populated by the host
    /// view via `updateNSView` on every diff refresh.
    var diffMarkers: [Int: DiffMarker] = [:]
    /// 1-based breakpoint lines.
    var breakpoints: Set<Int> = []
    /// 0-based bookmarked lines.
    var bookmarks: Set<Int> = []
    /// 1-based breakpoint lines with a condition or log message (drawn in orange with a diamond).
    var conditionalBreakpoints: Set<Int> = []
    /// Called with the 0-based line of a click on a line number.
    var onLineClick: ((Int) -> Void)?
    /// Called with the 0-based line of a click on a change marker.
    var onDiffMarkerClick: ((Int) -> Void)?
    /// 0-based line with the light bulb (quick fixes available) and the click handler for it.
    var lightbulbLine: Int?
    var onLightbulbClick: ((Int) -> Void)?
    /// 0-based lines with a ▶ (the light bulb wins on a shared line) and the click handler for it.
    var runLines: Set<Int> = []
    var onRunClick: ((Int) -> Void)?

    init(textView: SyntaxTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        reservedThicknessForMarkers = 0
        reservedThicknessForAccessoryView = 0
        ruleThickness = 40
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(textDidChange(_:)),
            name: NSText.didChangeNotification,
            object: textView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(frameDidChange(_:)),
            name: NSView.frameDidChangeNotification,
            object: textView
        )
    }

    required init(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func textDidChange(_ n: Notification) {
        needsDisplay = true
    }

    @objc private func frameDidChange(_ n: Notification) {
        needsDisplay = true
    }

    /// The light bulb symbol (yellow, with a text alternative for VoiceOver in the code action command).
    private static let lightbulbImage: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemYellow]))
        return NSImage(systemSymbolName: "lightbulb.fill", accessibilityDescription: "Code actions available")?
            .withSymbolConfiguration(configuration)
    }()

    /// The run triangle (green; its shape, not the color, marks the line as runnable).
    private static let runImage: NSImage? = {
        let configuration = NSImage.SymbolConfiguration(pointSize: 10, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.systemGreen]))
        return NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Run")?
            .withSymbolConfiguration(configuration)
    }()

    private var gutterFont: NSFont {
        let size = max(9, (textView?.options.fontSize ?? 14) - 2)
        return NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
    }

    /// Resizes the gutter to fit the largest line number (at least three digits).
    func updateThickness() {
        guard let textView else { return }
        var lines = 1
        for unit in textView.string.utf16 where unit == 10 { lines += 1 }
        let digits = max(3, String(lines).count)
        let digitWidth = ("8" as NSString).size(withAttributes: [.font: gutterFont]).width
        let thickness = ceil(digitWidth * CGFloat(digits) + 22)
        if abs(ruleThickness - thickness) > 0.5 {
            ruleThickness = thickness
        }
    }

    /// Toggles a breakpoint when a line number is clicked.
    override func mouseDown(with event: NSEvent) {
        guard let textView, let onLineClick,
              let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else {
            super.mouseDown(with: event)
            return
        }
        let pointInRuler = convert(event.locationInWindow, from: nil)
        let pointInText = textView.convert(pointInRuler, from: self)
        let containerPoint = NSPoint(x: 0, y: pointInText.y - textView.textContainerOrigin.y)
        let nsString = textView.string as NSString
        let line: Int
        if nsString.length == 0 || containerPoint.y >= layoutManager.extraLineFragmentRect.minY && layoutManager.extraLineFragmentRect.height > 0 {
            line = SyntaxTextView.lineIndex(of: nsString.length, in: nsString)
        } else {
            let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
            let charIndex = layoutManager.characterIndexForGlyph(at: glyph)
            line = SyntaxTextView.lineIndex(of: min(charIndex, nsString.length), in: nsString)
        }
        if pointInRuler.x < 18, lightbulbLine == line, let onLightbulbClick {
            onLightbulbClick(line)
            return
        }
        // The ▶ sits in the leading 18 points; the line number (right of it) keeps toggling the breakpoint.
        if pointInRuler.x < 18, runLines.contains(line), lightbulbLine != line, let onRunClick {
            onRunClick(line)
            return
        }
        if pointInRuler.x >= ruleThickness - 8, diffMarkers[line] != nil, let onDiffMarkerClick {
            onDiffMarkerClick(line)
            return
        }
        onLineClick(line)
    }

    /// Draws the line numbers for the visible lines.
    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = textView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer,
              let context = NSGraphicsContext.current else { return }

        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }
        NSBezierPath(rect: bounds).addClip()

        let background = NSColor(editorTheme.backgroundColor)
        let gutterBackground = background.blended(withFraction: 0.04, of: .gray) ?? background
        gutterBackground.setFill()
        bounds.fill()
        // Separator between gutter and text.
        NSColor(editorTheme.textColor).withAlphaComponent(0.12).setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()

        let nsString = textView.string as NSString
        let visibleRect = textView.visibleRect
        // Where the text view's origin lies in this ruler's coordinates (handles scrolling and insets).
        let offsetY = convert(NSPoint.zero, from: textView).y + textView.textContainerOrigin.y

        let caretLocation = min(textView.selectedRange().location, nsString.length)
        let currentLine = SyntaxTextView.lineIndex(of: caretLocation, in: nsString)

        let font = gutterFont
        let normalColor = NSColor(editorTheme.textColor).withAlphaComponent(0.4)
        let currentColor = NSColor(editorTheme.textColor).withAlphaComponent(0.9)

        func drawLine(number: Int, fragment: NSRect) {
            let y = offsetY + fragment.minY
            let lineIndex = number - 1
            if breakpoints.contains(number) {
                let marker = NSRect(x: 2, y: y + 1, width: ruleThickness - 8, height: max(4, fragment.height - 2))
                let conditional = conditionalBreakpoints.contains(number)
                (conditional ? NSColor.systemOrange : NSColor.systemBlue).withAlphaComponent(0.85).setFill()
                NSBezierPath(roundedRect: marker, xRadius: 3, yRadius: 3).fill()
                if conditional {
                    // A diamond as well, so the kind doesn't depend on color alone.
                    let size: CGFloat = 5
                    let center = NSPoint(x: marker.minX + 5, y: marker.midY)
                    let diamond = NSBezierPath()
                    diamond.move(to: NSPoint(x: center.x, y: center.y - size / 2))
                    diamond.line(to: NSPoint(x: center.x + size / 2, y: center.y))
                    diamond.line(to: NSPoint(x: center.x, y: center.y + size / 2))
                    diamond.line(to: NSPoint(x: center.x - size / 2, y: center.y))
                    diamond.close()
                    NSColor.white.setFill()
                    diamond.fill()
                }
            }
            if bookmarks.contains(lineIndex) {
                // A ribbon at the leading edge (shape, not just color).
                let height = min(fragment.height, 14)
                let top = y + (min(fragment.height, 18) - height) / 2
                let ribbon = NSBezierPath()
                ribbon.move(to: NSPoint(x: 1, y: top))
                ribbon.line(to: NSPoint(x: 7, y: top))
                ribbon.line(to: NSPoint(x: 7, y: top + height))
                ribbon.line(to: NSPoint(x: 4, y: top + height - 3))
                ribbon.line(to: NSPoint(x: 1, y: top + height))
                ribbon.close()
                NSColor.systemPurple.withAlphaComponent(0.9).setFill()
                ribbon.fill()
            }
            let isCurrent = lineIndex == currentLine
            let attrs: [NSAttributedString.Key: Any] = [
                .font: isCurrent ? NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .semibold) : font,
                .foregroundColor: breakpoints.contains(number) ? NSColor.white : (isCurrent ? currentColor : normalColor)
            ]
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attrs)
            // Center on the first line of the fragment (a wrapped line spans several fragments).
            let lineHeight = min(fragment.height, layoutManager.defaultLineHeight(for: textView.editorFont) * textView.options.lineSpacing)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y + (lineHeight - size.height) / 2), withAttributes: attrs)

            if runLines.contains(lineIndex), lightbulbLine != lineIndex, let play = LineNumberRulerView.runImage {
                let rect = NSRect(x: 3, y: y + (lineHeight - play.size.height) / 2, width: play.size.width, height: play.size.height)
                play.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            if lightbulbLine == lineIndex, let bulb = LineNumberRulerView.lightbulbImage {
                let rect = NSRect(x: 3, y: y + (lineHeight - bulb.size.height) / 2, width: bulb.size.width, height: bulb.size.height)
                bulb.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }

            if let marker = diffMarkers[lineIndex] {
                let barColor: NSColor
                switch marker {
                case .added: barColor = NSColor.systemGreen.withAlphaComponent(0.85)
                case .modified: barColor = NSColor.systemBlue.withAlphaComponent(0.7)
                case .deleted: barColor = NSColor.systemRed.withAlphaComponent(0.85)
                }
                barColor.setFill()
                let height = marker == .deleted ? 3 : fragment.height
                NSRect(x: ruleThickness - 4, y: marker == .deleted ? y + fragment.height - 2 : y, width: 3, height: height).fill()
            }
        }

        guard nsString.length > 0 else {
            drawLine(number: 1, fragment: layoutManager.extraLineFragmentRect.isEmpty
                     ? NSRect(x: 0, y: 0, width: 1, height: textView.editorFont.boundingRectForFont.height)
                     : layoutManager.extraLineFragmentRect)
            return
        }

        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        var lineNumber = SyntaxTextView.lineIndex(of: charRange.location, in: nsString) + 1
        var lineStart = nsString.lineRange(for: NSRange(location: charRange.location, length: 0)).location
        let end = NSMaxRange(charRange)

        while lineStart < nsString.length, lineStart <= end {
            let lineRange = nsString.lineRange(for: NSRange(location: lineStart, length: 0))
            // Lines hidden by a fold share the fold line's row: no number for them.
            if !textView.isFolded(lineStart) {
                let lineGlyphs = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
                let fragment = layoutManager.lineFragmentRect(forGlyphAt: lineGlyphs.location, effectiveRange: nil)
                drawLine(number: lineNumber, fragment: NSRect(x: 0, y: fragment.minY, width: 1, height: fragment.height))
            }
            lineNumber += 1
            let next = NSMaxRange(lineRange)
            if next <= lineStart { break }
            lineStart = next
        }
        // The empty last line after a trailing newline.
        if lineStart >= nsString.length, nsString.character(at: nsString.length - 1) == 10 {
            let extra = layoutManager.extraLineFragmentRect
            if !extra.isEmpty { drawLine(number: lineNumber, fragment: extra) }
        }
    }
}

/// `NSTextView` subclass with debounced regex highlighting, diagnostics underlines, completion popup, hover popover,
/// click handling and code-editing helpers (auto-indent, bracket pairs, comment toggling, line moves).
final class SyntaxTextView: NSTextView {
    var languageId: String? {
        didSet { if languageId != oldValue { updateWritingToolsBehavior() } }
    }
    var theme: Theme = .xcodeLight
    private(set) var options = EditorOptions()
    /// The selections Expand Selection went through, so Shrink Selection can go back.
    var selectionHistory: [NSRange] = []
    /// Git blame of the caret line, drawn after its text (Settings › Editor › Show Git blame…).
    var inlineBlame = ""
    /// Inlay hints per 0-based line (see drawInlayHints).
    var inlayHints: [Int: String] = [:]
    /// Semantic tokens of the language server, drawn over the syntax colors when they match the text length.
    var semanticSpans: [HighlightSpan] = []
    var semanticSpansLength = 0
    var semanticRevision = 0
    /// Error Lens (see drawErrorLens).
    var errorLens = false
    /// Note names for `[[` completion (from the window's note index).
    var noteNames: [String] = []
    /// The open signature-help popover (closed when the call ends or the next one opens).
    var signaturePopover: NSPopover?
    /// Where the pinned sticky-scroll headers are drawn, and their lines.
    var stickyHitAreas: [(rect: NSRect, line: Int)] = []
    /// The band drawn last time (invalidated when the view scrolls).
    var lastStickyBand: NSRect = .zero
    /// 0-based line where the debugger paused (highlighted).
    var executionLine: Int?
    /// Cursors besides the selection (see SyntaxTextView+MultiCursor).
    var extraCursors: [NSRange] = []
    /// True while the cursor code sets the selection itself (so it doesn't end multi-cursor editing).
    var isApplyingCursors = false

    var editorDiagnostics: [Diagnostic] = []

    /// Vim mode (see SyntaxTextView+Vim): the engine of this view, and the callback for the status bar.
    var vim: VimController?
    var onVimStatus: ((VimStatus?) -> Void)?

    /// Invoked when the user Command-clicks a position. Receives
    /// `(line, character)` in 0-based UTF-16 coordinates.
    var onCommandClick: ((Int, Int) -> Void)?
    var onCodeLensClick: ((Int) -> Void)?
    var codeLensText: [Int: String] = [:]
    /// Invoked when the mouse hovers over a position for ~500ms.
    var onHover: ((Int, Int) -> Void)?
    /// Invoked when the caret sits in a completion-eligible spot.
    /// Receives `(line, character, prefix)`.
    var onRequestCompletion: ((Int, Int, String) -> Void)?
    var onRequestSignatureHelp: ((Int, Int) -> Void)?

    /// Owned completion popup. Created lazily on first request.
    private(set) lazy var completionController: CompletionController = CompletionController()
    private var completionTimer: Timer?
    /// NSRange of the current word prefix in the buffer; needed to
    /// replace it on commit.
    private var completionPrefixRange: NSRange?

    private var hoverTimer: Timer?
    private var lastHoverLine: Int = -1
    private var lastHoverCharacter: Int = -1
    private var hoverTrackingArea: NSTrackingArea?
    /// Most recent in-view mouse location. Used by `showHoverPopover`
    /// to anchor the popover to the current hover position.
    private(set) var lastMousePoint: NSPoint = .zero

    private var highlightTimer: Timer?
    /// Bumped by every highlighting request; background results of older requests are dropped.
    private var highlightGeneration = 0
    private var isApplyingHighlights = false

    /// The AI suggestion shown as ghost text at `location` (Tab inserts it, Esc or typing dismisses it).
    var inlineSuggestion: (location: Int, text: String)?
    var inlineSuggestionTimer: Timer?
    var inlineSuggestionTask: Task<Void, Never>?
    /// Bumped by every edit; a suggestion is only shown for the text it was requested for.
    var inlineSuggestionGeneration = 0

    override var acceptsFirstResponder: Bool { true }

    /// The font for the chosen family and size.
    var editorFont: NSFont {
        EditorSettings.editorFont(name: options.fontName, size: options.fontSize)
    }

    /// Paragraph style with the configured line spacing and tab width.
    var editorParagraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = max(1.0, options.lineSpacing)
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: editorFont]).width
        style.defaultTabInterval = spaceWidth * CGFloat(max(1, options.tabWidth))
        style.tabStops = []
        return style
    }

    /// Base attributes of all text (highlighting colors are added on top).
    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: editorFont, .foregroundColor: NSColor(theme.textColor), .paragraphStyle: editorParagraphStyle]
    }

    /// 0-based line index of the UTF-16 `location`.
    static func lineIndex(of location: Int, in nsString: NSString) -> Int {
        var line = 0
        var idx = 0
        let safe = min(location, nsString.length)
        while idx < safe {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: idx, length: safe - idx))
            if r.location == NSNotFound { break }
            idx = r.location + 1
            line += 1
        }
        return line
    }

    /// Applies the editor options (font, wrapping, invisibles, spell checking, ...).
    func apply(options newOptions: EditorOptions) {
        let wrapChanged = newOptions.wordWrap != options.wordWrap
        let calcChanged = newOptions.calc != options.calc
        options = newOptions
        if !newOptions.inlineSuggestions { dismissInlineSuggestion() }
        isContinuousSpellCheckingEnabled = newOptions.spellCheck
        layoutManager?.showsInvisibleCharacters = newOptions.showInvisibles
        defaultParagraphStyle = editorParagraphStyle
        typingAttributes = baseAttributes
        if wrapChanged || enclosingScrollView != nil {
            applyWrapping(newOptions.wordWrap)
        }
        if calcChanged { scheduleCalculations(delay: 0) }
        updateTypewriterInset()
        applyVimOptions(newOptions)
        needsDisplay = true
    }

    // MARK: - Calculations

    /// Results drawn next to the text (see `CalcAnalyzer`); recomputed shortly after each edit.
    /// The file shown (nil for untitled documents); pasted images are saved next to it.
    var documentPath: String?
    var isSecondaryEditor = false
    /// The bracket pair highlighted around the caret (see `+BracketMatching`).
    var bracketHighlightRanges: [NSRange] = []
    /// Hidden (folded) text and the clickable markers drawn for it (see `+Folding`).
    var foldedRanges: [NSRange] = [] {
        didSet { mergedFoldedRanges = SyntaxTextView.merged(foldedRanges) }
    }
    /// `foldedRanges` merged into sorted, non-overlapping ranges (binary-searched by `isFolded`).
    private(set) var mergedFoldedRanges: [NSRange] = []
    var foldHitAreas: [(rect: NSRect, range: NSRange)] = []
    lazy var foldingDelegate = FoldingLayoutDelegate(textView: self)
    /// Fields of the last inserted snippet still to visit with Tab (see `+Snippets`).
    var snippetStops: [NSRange] = []
    /// Repeats of each remaining field (aligned with `snippetStops`).
    var snippetStopMirrors: [[NSRange]] = []
    /// The field being edited and its repeats (filled in with the field's text when the field is left).
    var activeSnippetField: NSRange?
    var activeSnippetMirrors: [NSRange] = []
    /// Snippets behind the completion items shown (by item id), and the local items of the current request.
    var snippetCompletions: [UUID: Snippet] = [:]
    var localCompletionItems: [CompletionItem] = []
    private(set) var calcAnnotations: [CalcAnnotation] = []
    private var calcTimer: Timer?
    /// Where inline results were drawn, for click-to-insert.
    private var calcHitAreas: [(rect: NSRect, annotation: CalcAnnotation)] = []

    func scheduleCalculations(delay: TimeInterval = 0.15) {
        calcTimer?.invalidate()
        guard options.calc.enabled else {
            if !calcAnnotations.isEmpty {
                calcAnnotations = []
                setNeedsDisplay(visibleRect)
            }
            return
        }
        calcTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.recomputeCalculations()
        }
    }

    func recomputeCalculations() {
        let annotations = options.calc.enabled
            ? CalcAnalyzer.annotations(for: string, languageId: languageId, options: options.calc)
            : []
        guard annotations != calcAnnotations else { return }
        calcAnnotations = annotations
        setNeedsDisplay(visibleRect)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawCalculations(in: dirtyRect)
        drawFoldMarkers(in: dirtyRect)
        drawInlineSuggestion()
        drawExtraCursors()
        drawInlineBlame()
        drawInlayHints(in: dirtyRect)
        drawErrorLens(in: dirtyRect)
        drawFocusDimming(in: dirtyRect)
        drawStickyHeaders()
        drawVimOverlays()
    }

    /// Vim mode draws the caret as a block (normal and visual mode) or an underline (replace mode).
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        if let shape = vimCaretShape(for: rect) {
            super.drawInsertionPoint(in: shape, color: color.withAlphaComponent(0.6), turnedOn: flag)
        } else {
            super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
        }
    }

    override func setNeedsDisplay(_ invalidRect: NSRect, avoidAdditionalLayout flag: Bool) {
        super.setNeedsDisplay(vimInvalidRect(invalidRect), avoidAdditionalLayout: flag)
    }

    /// Draws inline results after their `=` (gray, in a pill; click or Tab inserts them) and the results of calc
    /// block lines, variable definitions and table formulas at the end of their line.
    private func drawCalculations(in dirtyRect: NSRect) {
        calcHitAreas.removeAll()
        guard options.calc.enabled, !calcAnnotations.isEmpty,
              let layoutManager, let textContainer else { return }
        let ns = string as NSString
        let origin = textContainerOrigin
        let font = NSFont.monospacedSystemFont(ofSize: max(9, options.fontSize - 1), weight: .medium)
        let baseColor = NSColor(theme.textColor)
        let accent = NSColor(theme.keywordColor)
        let visible = visibleRect

        /// Rect of the character just before `location` (or of the line start), in view coordinates.
        func anchorRect(before location: Int) -> NSRect? {
            let clamped = min(max(0, location), ns.length)
            if clamped > 0 {
                let previous = clamped - 1
                if ns.character(at: previous) != 10 {
                    let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: previous, length: 1), actualCharacterRange: nil)
                    var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
                    rect.origin.x += origin.x
                    rect.origin.y += origin.y
                    return rect
                }
            }
            if clamped >= ns.length {
                var rect = layoutManager.extraLineFragmentRect
                if rect.isEmpty, ns.length > 0 {
                    let glyph = layoutManager.glyphIndexForCharacter(at: ns.length - 1)
                    rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                }
                rect.size.width = 0
                rect.origin.x += origin.x
                rect.origin.y += origin.y
                return rect
            }
            let glyph = layoutManager.glyphIndexForCharacter(at: clamped)
            var rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            rect.size.width = 0
            rect.origin.x += origin.x
            rect.origin.y += origin.y
            return rect
        }

        func drawLabel(_ text: String, after anchor: NSRect, color: NSColor, pill: NSColor?) -> NSRect {
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let size = (text as NSString).size(withAttributes: attributes)
            let lineHeight = max(anchor.height, size.height)
            let point = NSPoint(x: anchor.maxX + 8, y: anchor.minY + (lineHeight - size.height) / 2)
            let rect = NSRect(x: point.x - 4, y: anchor.minY + 1, width: size.width + 8, height: max(size.height, lineHeight - 2))
            if let pill {
                pill.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            }
            (text as NSString).draw(at: point, withAttributes: attributes)
            return rect
        }

        var lineEndNotes: [Int: [CalcAnnotation]] = [:]
        for annotation in calcAnnotations {
            // Results of lines hidden by a fold would pile up on the fold line.
            if isFolded(annotation.location) { continue }
            if annotation.kind == .inline {
                guard let anchor = anchorRect(before: annotation.location),
                      anchor.maxY >= visible.minY, anchor.minY <= visible.maxY else { continue }
                let rect = drawLabel(annotation.text, after: anchor, color: baseColor.withAlphaComponent(0.75),
                                pill: accent.withAlphaComponent(0.13))
                calcHitAreas.append((rect, annotation))
            } else {
                lineEndNotes[annotation.line, default: []].append(annotation)
            }
        }

        for (_, notes) in lineEndNotes {
            guard let first = notes.first else { continue }
            // End of that line.
            let lineRange = ns.lineRange(for: NSRange(location: min(first.location, max(0, ns.length - 1)), length: 0))
            var lineEnd = NSMaxRange(lineRange)
            if lineEnd > lineRange.location, lineEnd <= ns.length, ns.character(at: lineEnd - 1) == 10 { lineEnd -= 1 }
            guard let anchor = anchorRect(before: lineEnd),
                  anchor.maxY >= visible.minY, anchor.minY <= visible.maxY else { continue }
            let isError = notes.allSatisfy { $0.kind == .error }
            let text = notes.map { note -> String in
                switch note.kind {
                case .table: return "\(note.label ?? "") = \(note.text)"
                case .error: return note.label.map { "\($0) ⚠︎ \(note.text)" } ?? "⚠︎ \(note.text)"
                default: return "→ \(note.text)"
                }
            }.joined(separator: "   ")
            _ = drawLabel(text, after: anchor,
                     color: isError ? NSColor.systemRed.withAlphaComponent(0.8) : accent.withAlphaComponent(0.85),
                     pill: nil)
        }
    }

    /// The inline result whose `=` the caret sits right after (only whitespace in between), if any.
    func inlineCalculationAtCaret() -> CalcAnnotation? {
        let selection = selectedRange()
        guard options.calc.enabled, selection.length == 0 else { return nil }
        let ns = string as NSString
        return calcAnnotations.first { annotation in
            guard annotation.kind == .inline, annotation.location <= selection.location,
                  selection.location <= ns.length else { return false }
            let between = ns.substring(with: NSRange(location: annotation.location, length: selection.location - annotation.location))
            return between.allSatisfy { $0 == " " || $0 == "\t" }
        }
    }

    /// Writes an inline result after its `=` (replacing trailing spaces) as one undoable edit.
    func insertCalculationResult(_ annotation: CalcAnnotation) {
        let ns = string as NSString
        let location = min(annotation.location, ns.length)
        var end = location
        while end < ns.length, ns.character(at: end) == 32 || ns.character(at: end) == 9 { end += 1 }
        let insertion = " " + annotation.text
        replace(NSRange(location: location, length: end - location), with: insertion,
                select: NSRange(location: location + (insertion as NSString).length, length: 0))
        recomputeCalculations()
    }

    /// Switches between soft-wrapping at the view width and one long line with a horizontal scroller.
    private func applyWrapping(_ wrap: Bool) {
        guard let container = textContainer else { return }
        let scrollView = enclosingScrollView
        if wrap {
            isHorizontallyResizable = false
            autoresizingMask = [.width]
            container.widthTracksTextView = true
            container.containerSize = NSSize(width: scrollView?.contentSize.width ?? frame.width,
                                             height: CGFloat.greatestFiniteMagnitude)
            scrollView?.hasHorizontalScroller = false
            if let width = scrollView?.contentSize.width { setFrameSize(NSSize(width: width, height: frame.height)) }
        } else {
            isHorizontallyResizable = true
            autoresizingMask = [.width, .height]
            container.widthTracksTextView = false
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            scrollView?.hasHorizontalScroller = true
        }
    }

    /// Background, caret and selection colors of the current theme.
    func applyTheme() {
        let background = NSColor(theme.backgroundColor)
        backgroundColor = background
        drawsBackground = true
        enclosingScrollView?.backgroundColor = background
        insertionPointColor = NSColor(theme.textColor)
        selectedTextAttributes = [.backgroundColor: NSColor(theme.keywordColor).withAlphaComponent(0.28)]
        typingAttributes = baseAttributes
        needsDisplay = true
    }

    /// Paints the current-line band behind the text.
    private func drawBackgroundAndLineBand(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard options.highlightCurrentLine, selectedRange().length == 0,
              let layoutManager, let textContainer else { return }
        let nsString = string as NSString
        let location = min(selectedRange().location, nsString.length)
        var lineRect: NSRect
        if nsString.length == 0 || (location == nsString.length && nsString.character(at: nsString.length - 1) == 10) {
            lineRect = layoutManager.extraLineFragmentRect
            if lineRect.isEmpty, nsString.length == 0 {
                lineRect = NSRect(x: 0, y: 0, width: 1, height: layoutManager.defaultLineHeight(for: editorFont))
            }
        } else {
            let lineRange = nsString.lineRange(for: NSRange(location: location, length: 0))
            let glyphs = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            lineRect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        }
        guard !lineRect.isEmpty else { return }
        lineRect.origin.x = 0
        lineRect.size.width = bounds.width
        lineRect.origin.y += textContainerOrigin.y
        NSColor(theme.textColor).withAlphaComponent(0.06).setFill()
        lineRect.intersection(rect).fill()
    }

    override func drawBackground(in rect: NSRect) {
        drawBackgroundAndLineBand(in: rect)
        drawExecutionLine(in: rect)
        drawConflictTints(in: rect)
        drawGuides(in: rect)
    }

    /// Pastes as plain text: formatting from other apps must not end up in source files. An image (screenshot,
    /// copied picture) pasted into Markdown, LaTeX or HTML is saved next to the document and linked instead.
    override func paste(_ sender: Any?) {
        if pasteAtCursors() { return }
        if pasteImageIfPossible() { return }
        pasteAsPlainText(sender)
    }

    /// Registers for completion/hover/scroll/editing notifications once the view has a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeScrollingForStickyHeaders()
        if !isSecondaryEditor {
            DispatchQueue.main.async { [weak self] in
                self?.window?.makeFirstResponder(self)
            }
        }
        let center = NotificationCenter.default
        let observed: [(Notification.Name, Selector)] = [
            (.ueSelectRange, #selector(handleSelectRange(_:))),
            (.ueScrollToLine, #selector(handleScrollToLine(_:))),
            (.ueShowHover, #selector(handleShowHover(_:))),
            (.ueShowCompletions, #selector(handleShowCompletions(_:))),
            (.ueInsertText, #selector(handleInsertText(_:))),
            (.uePasteAsMarkdown, #selector(handlePasteAsMarkdown(_:))),
            (.ueShowSignature, #selector(handleShowSignature(_:))),
            (.uePrintSource, #selector(handlePrintSource(_:))),
            (.ueToggleComment, #selector(handleToggleComment(_:))),
            (.ueDuplicateLine, #selector(handleDuplicateLine(_:))),
            (.ueMoveLineUp, #selector(handleMoveLineUp(_:))),
            (.ueMoveLineDown, #selector(handleMoveLineDown(_:))),
            (.ueEditorCommand, #selector(handleEditorCommand(_:))),
            (.ueReplaceDocument, #selector(handleReplaceDocument(_:)))
        ]
        for (name, selector) in observed {
            center.removeObserver(self, name: name, object: nil)
            if window != nil {
                center.addObserver(self, selector: selector, name: name, object: nil)
            }
        }
        if window != nil {
            applyWrapping(options.wordWrap)
        }
        installHoverTrackingArea()
    }

    @objc private func handleShowCompletions(_ note: Notification) {
        guard isTarget(of: note), let items = note.object as? [CompletionItem] else { return }
        displayCompletions(mergedCompletions(items))
    }

    /// After `(` or `,` in code, asks for the signature of the call; `)` closes the popover.
    private func requestSignatureHelpIfNeeded(after inserted: Any) {
        let typed = (inserted as? String) ?? (inserted as? NSAttributedString)?.string ?? ""
        if typed == ")" { signaturePopover?.close() }
        guard typed == "(" || typed == ",", !isProseMode, !hasMultipleCursors, let onRequestSignatureHelp else { return }
        let ns = string as NSString
        let caret = min(selectedRange().location, ns.length)
        let line = SyntaxTextView.lineIndex(of: caret, in: ns)
        let lineStart = ns.lineRange(for: NSRange(location: caret, length: 0)).location
        onRequestSignatureHelp(line, caret - lineStart)
    }

    @objc private func handleShowSignature(_ note: Notification) {
        guard isTarget(of: note), let text = note.object as? String else { return }
        showSignaturePopover(text: text)
    }

    /// The signature popover just above the caret.
    func showSignaturePopover(text: String) {
        guard !text.isEmpty, window != nil else { return }
        signaturePopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: HoverPopoverContent(text: text))
        popover.contentSize = NSSize(width: 420, height: 44)
        let caret = firstRect(forCharacterRange: selectedRange(), actualRange: nil)
        let inWindow = window?.convertFromScreen(caret) ?? caret
        let anchor = convert(inWindow, from: nil).insetBy(dx: -1, dy: 0)
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
        signaturePopover = popover
    }

    @objc private func handleShowHover(_ note: Notification) {
        guard isTarget(of: note), let text = note.object as? String else { return }
        showHoverPopover(text: text)
    }

    /// Keeps the hover tracking area in sync with the view bounds.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        installHoverTrackingArea()
    }

    private func installHoverTrackingArea() {
        if let area = hoverTrackingArea {
            removeTrackingArea(area)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    /// Starts the hover timer; after a short pause the language server is asked for hover text.
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        lastMousePoint = point
        guard let onHover = onHover, let (line, char) = position(for: point) else { return }
        guard line != lastHoverLine || char != lastHoverCharacter else { return }
        lastHoverLine = line
        lastHoverCharacter = char
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            // Re-check the cursor hasn't moved away between the
            // schedule and now.
            guard self.lastHoverLine == line, self.lastHoverCharacter == char else { return }
            onHover(line, char)
        }
    }

    /// Cancels the hover request and hides the popover.
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverTimer?.invalidate()
    }

    // MARK: - Editing helpers

    /// Commands posted as notifications reach every editor; only the one in the key window acts.
    static let targetWindowKey = "ueTargetWindow"

    /// Whether a notification for "the editor" is meant for this text view. Notifications that name a window go to
    /// that window's focused pane (or its primary pane); others to the active editor of the key window.
    func isTarget(of note: Notification) -> Bool {
        guard let window else { return false }
        if let target = note.userInfo?[Self.targetWindowKey] as? NSWindow {
            guard target === window else { return false }
            if let focused = window.firstResponder as? SyntaxTextView { return focused === self }
            return !isSecondaryEditor
        }
        return isActiveEditor
    }

    var isActiveEditor: Bool {
        guard let window, window.isKeyWindow else { return false }
        // With a split editor two text views share the window: the focused one acts; if neither is focused, the
        // primary one does.
        if window.firstResponder is SyntaxTextView { return window.firstResponder === self }
        return !isSecondaryEditor
    }

    /// Replaces `range` with `text` as one undoable edit and selects `selection` afterwards.
    func replace(_ range: NSRange, with text: String, select selection: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        replaceCharacters(in: range, with: text)
        didChangeText()
        if let selection {
            let length = (string as NSString).length
            let location = min(selection.location, length)
            setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        }
        scrollRangeToVisible(selectedRange())
    }

    @objc private func handleInsertText(_ note: Notification) {
        guard isTarget(of: note), let text = note.object as? String else { return }
        let range = selectedRange()
        replace(range, with: text, select: NSRange(location: range.location + (text as NSString).length, length: 0))
        window?.makeFirstResponder(self)
    }

    /// The full lines touched by the selection (including the final newline, if any).
    private var selectedLinesRange: NSRange {
        (string as NSString).lineRange(for: selectedRange())
    }

    /// Line-comment token for the current language, or a block pair for markup languages.
    private var commentTokens: (prefix: String, suffix: String) {
        switch languageId?.lowercased() ?? "" {
        case "python", "shell", "bash", "sh", "zsh", "ruby", "yaml", "yml", "toml", "perl", "r", "makefile",
             "dockerfile", "elixir", "powershell", "cmake", "nim", "julia", "coffeescript", "ini", "conf":
            return ("# ", "")
        case "sql", "lua", "haskell", "ada", "elm":
            return ("-- ", "")
        case "latex", "tex", "matlab", "erlang":
            return ("% ", "")
        case "lisp", "clojure", "scheme", "asm", "assembly":
            return ("; ", "")
        case "vim", "viml":
            return ("\" ", "")
        case "html", "xml", "markdown", "md", "svg", "vue":
            return ("<!-- ", " -->")
        case "css":
            return ("/* ", " */")
        default:
            return ("// ", "")
        }
    }

    @objc private func handleToggleComment(_ note: Notification) {
        guard isActiveEditor else { return }
        toggleComment()
    }

    /// Comments or uncomments the selected lines (all of them are uncommented if every non-blank line is commented).
    func toggleComment() {
        let nsString = string as NSString
        let range = selectedLinesRange
        let block = nsString.substring(with: range)
        var lines = block.components(separatedBy: "\n")
        let endsWithNewline = block.hasSuffix("\n")
        if endsWithNewline { lines.removeLast() }
        let (prefix, suffix) = commentTokens
        let trimmedPrefix = prefix.trimmingCharacters(in: .whitespaces)
        let trimmedSuffix = suffix.trimmingCharacters(in: .whitespaces)
        let contentLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !contentLines.isEmpty else { return }

        let allCommented = contentLines.allSatisfy {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix(trimmedPrefix) && (trimmedSuffix.isEmpty || t.hasSuffix(trimmedSuffix))
        }
        let indent = contentLines.map { $0.prefix(while: { $0 == " " || $0 == "\t" }).count }.min() ?? 0

        let newLines: [String] = lines.map { line in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allCommented {
                let leading = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                var rest = String(line.dropFirst(leading.count))
                rest = rest.hasPrefix(prefix) ? String(rest.dropFirst(prefix.count)) : String(rest.dropFirst(trimmedPrefix.count))
                if !trimmedSuffix.isEmpty {
                    if rest.hasSuffix(suffix) { rest = String(rest.dropLast(suffix.count)) }
                    else if rest.hasSuffix(trimmedSuffix) { rest = String(rest.dropLast(trimmedSuffix.count)) }
                }
                return leading + rest
            }
            let leading = String(line.prefix(indent))
            return leading + prefix + String(line.dropFirst(indent)) + suffix
        }
        var result = newLines.joined(separator: "\n")
        if endsWithNewline { result += "\n" }
        let selectLength = (result as NSString).length - (endsWithNewline ? 1 : 0)
        replace(range, with: result, select: NSRange(location: range.location, length: max(0, selectLength)))
    }

    @objc private func handleDuplicateLine(_ note: Notification) {
        guard isActiveEditor else { return }
        let nsString = string as NSString
        let range = selectedLinesRange
        var block = nsString.substring(with: range)
        let selection = selectedRange()
        if !block.hasSuffix("\n") {
            // Last line of the file: insert a newline in front of the copy.
            block = "\n" + block
            replace(NSRange(location: NSMaxRange(range), length: 0), with: block,
                    select: NSRange(location: selection.location + (block as NSString).length, length: selection.length))
        } else {
            replace(NSRange(location: NSMaxRange(range), length: 0), with: block,
                    select: NSRange(location: selection.location + (block as NSString).length, length: selection.length))
        }
    }

    @objc private func handleMoveLineUp(_ note: Notification) {
        guard isActiveEditor else { return }
        moveSelectedLines(up: true)
    }

    @objc private func handleMoveLineDown(_ note: Notification) {
        guard isActiveEditor else { return }
        moveSelectedLines(up: false)
    }

    /// Swaps the selected lines with the line above or below, keeping the selection on the moved text.
    private func moveSelectedLines(up: Bool) {
        let nsString = string as NSString
        var block = selectedLinesRange
        let selection = selectedRange()
        if up {
            guard block.location > 0 else { return }
            let previous = nsString.lineRange(for: NSRange(location: block.location - 1, length: 0))
            var moving = nsString.substring(with: block)
            var above = nsString.substring(with: previous)
            if !moving.hasSuffix("\n") {
                // Moving the last line (no newline): the newline moves to the line that goes down.
                moving += "\n"
                above = String(above.dropLast())
            }
            let combined = NSRange(location: previous.location, length: NSMaxRange(block) - previous.location)
            replace(combined, with: moving + above,
                    select: NSRange(location: selection.location - previous.length, length: selection.length))
        } else {
            guard NSMaxRange(block) < nsString.length else { return }
            let next = nsString.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
            var moving = nsString.substring(with: block)
            var below = nsString.substring(with: next)
            if !below.hasSuffix("\n") {
                below += "\n"
                moving = String(moving.dropLast())
            }
            block.length = NSMaxRange(next) - block.location
            replace(block, with: below + moving,
                    select: NSRange(location: selection.location + (below as NSString).length, length: selection.length))
        }
    }

    private static let openingPairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`"]
    private static let closingCharacters: Set<Character> = [")", "]", "}", "\"", "'", "`"]

    /// Keeps the fields of an inserted snippet in place while the text changes.
    override func shouldChangeText(in affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard super.shouldChangeText(in: affectedCharRange, replacementString: replacementString) else { return false }
        let length = replacementString.map { ($0 as NSString).length } ?? 0
        if !snippetStops.isEmpty || activeSnippetField != nil {
            shiftSnippetSession(edit: affectedCharRange, replacementLength: length)
        }
        if !foldedRanges.isEmpty {
            let shifted = Self.shiftedFolds(foldedRanges, edit: affectedCharRange, replacementLength: length)
            if shifted.count != foldedRanges.count {
                // An edit touched folded text: that fold opens (laid out again once the edit is done).
                DispatchQueue.main.async { [weak self] in
                    guard let self, let layoutManager = self.layoutManager else { return }
                    let all = NSRange(location: 0, length: (self.string as NSString).length)
                    layoutManager.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
                    layoutManager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
                    self.needsDisplay = true
                }
            }
            foldedRanges = shifted
        }
        return true
    }

    /// ⌘B / ⌘I / ⌘U / ⌘K / ⇧⌘X format Markdown, LaTeX and HTML while the editor has focus.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, let command = formattingCommand(for: event) {
            run(command)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Adds the Format submenu for Markdown, LaTeX and HTML.
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu(title: "Editor")
        for (index, item) in formattingMenuItems().enumerated() {
            menu.insertItem(item, at: index)
        }
        return menu
    }

    /// Auto-closes brackets and quotes, wraps a selection in them, and types over an auto-inserted closer.
    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        defer { requestSignatureHelpIfNeeded(after: insertString) }
        if let typed = (insertString as? String) ?? (insertString as? NSAttributedString)?.string,
           replacementRange.location == NSNotFound, insertAtCursors(typed) {
            return
        }
        if options.smartTypography, isProseDocument, !hasMarkedText(),
           let typed = (insertString as? String) ?? (insertString as? NSAttributedString)?.string,
           typed.count == 1, applySmartTypography(typed, replacementRange: replacementRange) {
            return
        }
        guard options.autoClosePairs, !hasMarkedText(),
              let text = (insertString as? String) ?? (insertString as? NSAttributedString)?.string,
              text.count == 1, let char = text.first else {
            super.insertText(insertString, replacementRange: replacementRange)
            return
        }
        let nsString = string as NSString
        let selection = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        let next: Character? = NSMaxRange(selection) < nsString.length
            ? Character(nsString.substring(with: NSRange(location: NSMaxRange(selection), length: 1))) : nil
        let previous: Character? = selection.location > 0
            ? Character(nsString.substring(with: NSRange(location: selection.location - 1, length: 1))) : nil

        // Type over the closer that was inserted automatically.
        if selection.length == 0, Self.closingCharacters.contains(char), next == char {
            setSelectedRange(NSRange(location: selection.location + 1, length: 0))
            return
        }
        if let closer = Self.openingPairs[char] {
            let isQuote = char == "\"" || char == "'" || char == "`"
            if selection.length > 0 {
                let inner = nsString.substring(with: selection)
                replace(selection, with: String(char) + inner + String(closer),
                        select: NSRange(location: selection.location + 1, length: (inner as NSString).length))
                return
            }
            let nextAllowsPair = next == nil || next!.isWhitespace || ")]},;:".contains(next!)
            let previousAllowsQuote = previous == nil || !(previous!.isLetter || previous!.isNumber || previous! == char)
            let proseQuote = char == "'" && isProseMode
            if nextAllowsPair && (!isQuote || (previousAllowsQuote && !proseQuote)) {
                replace(selection, with: String(char) + String(closer),
                        select: NSRange(location: selection.location + 1, length: 0))
                return
            }
        }
        super.insertText(insertString, replacementRange: replacementRange)
    }

    /// Deletes both halves of an empty bracket pair.
    override func deleteBackward(_ sender: Any?) {
        if deleteAtCursors(forward: false) { return }
        let nsString = string as NSString
        let selection = selectedRange()
        if options.autoClosePairs, selection.length == 0, selection.location > 0, selection.location < nsString.length {
            let before = Character(nsString.substring(with: NSRange(location: selection.location - 1, length: 1)))
            let after = Character(nsString.substring(with: NSRange(location: selection.location, length: 1)))
            if let closer = Self.openingPairs[before], closer == after {
                replace(NSRange(location: selection.location - 1, length: 2), with: "",
                        select: NSRange(location: selection.location - 1, length: 0))
                return
            }
        }
        super.deleteBackward(sender)
    }

    /// Keeps the indentation of the current line (one level more after an opening bracket or `:`); continues
    /// Markdown/LaTeX lists, quotes and task lists.
    override func insertNewline(_ sender: Any?) {
        if newlineAtCursors() { return }
        if continueListIfPossible() { return }
        guard options.autoIndent else {
            super.insertNewline(sender)
            return
        }
        let nsString = string as NSString
        let selection = selectedRange()
        let lineRange = nsString.lineRange(for: NSRange(location: selection.location, length: 0))
        let lineBeforeCaret = nsString.substring(with: NSRange(location: lineRange.location, length: selection.location - lineRange.location))
        let indent = String(lineBeforeCaret.prefix(while: { $0 == " " || $0 == "\t" }))
        let trimmed = lineBeforeCaret.trimmingCharacters(in: .whitespaces)
        let lastChar = trimmed.last
        let next: Character? = NSMaxRange(selection) < nsString.length
            ? Character(nsString.substring(with: NSRange(location: NSMaxRange(selection), length: 1))) : nil

        var extra = ""
        if let lastChar, "{[(".contains(lastChar) || (lastChar == ":" && isColonIndentLanguage) {
            extra = options.indentUnit
        }
        if let lastChar, let next, let closer = Self.openingPairs[lastChar], closer == next, "{[(".contains(lastChar) {
            // Caret between a bracket pair: put the closer on its own line.
            let insertion = "\n" + indent + extra + "\n" + indent
            replace(selection, with: insertion,
                    select: NSRange(location: selection.location + 1 + (indent + extra as NSString).length, length: 0))
            return
        }
        let insertion = "\n" + indent + extra
        replace(selection, with: insertion, select: NSRange(location: selection.location + (insertion as NSString).length, length: 0))
    }

    /// Tab: indents the selected lines (multi-line selection) or inserts spaces up to the next tab stop.
    override func insertTab(_ sender: Any?) {
        if insertAtCursors(options.indentUnit) { return }
        if expandEmmetAbbreviation() { return }
        // Tab in a Markdown table: align it and go to the next cell (a new row after the last one).
        if documentKind == .markdown, selectedRange().length == 0,
           let edit = MarkdownTables.moveEdit(from: selectedRange().location, in: string, forward: true) {
            apply(edit)
            return
        }
        // Tab right after "expr =" inserts the calculated result.
        if let annotation = inlineCalculationAtCaret() {
            insertCalculationResult(annotation)
            return
        }
        let nsString = string as NSString
        let selection = selectedRange()
        if selection.length > 0, nsString.substring(with: selection).contains("\n") {
            shiftSelectedLines(right: true)
            return
        }
        guard options.insertSpaces else {
            super.insertTab(sender)
            return
        }
        let lineStart = nsString.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let column = selection.location - lineStart
        let width = max(1, options.tabWidth)
        let spaces = String(repeating: " ", count: width - (column % width))
        replace(selection, with: spaces, select: NSRange(location: selection.location + spaces.count, length: 0))
    }

    /// Shift-Tab: removes one indentation level from the selected lines.
    override func insertBacktab(_ sender: Any?) {
        if documentKind == .markdown, selectedRange().length == 0,
           let edit = MarkdownTables.moveEdit(from: selectedRange().location, in: string, forward: false) {
            apply(edit)
            return
        }
        shiftSelectedLines(right: false)
    }

    private func shiftSelectedLines(right: Bool) {
        let nsString = string as NSString
        let range = selectedLinesRange
        let block = nsString.substring(with: range)
        var lines = block.components(separatedBy: "\n")
        let endsWithNewline = block.hasSuffix("\n")
        if endsWithNewline { lines.removeLast() }
        let unit = options.indentUnit
        let shifted = lines.map { line -> String in
            if right { return line.isEmpty ? line : unit + line }
            if line.hasPrefix("\t") { return String(line.dropFirst()) }
            let spaces = line.prefix(while: { $0 == " " }).count
            return String(line.dropFirst(min(spaces, max(1, options.tabWidth))))
        }
        var result = shifted.joined(separator: "\n")
        if endsWithNewline { result += "\n" }
        let length = (result as NSString).length - (endsWithNewline ? 1 : 0)
        replace(range, with: result, select: NSRange(location: range.location, length: max(0, length)))
    }

    private var isColonIndentLanguage: Bool {
        ["python", "yaml", "yml", "nim", "coffeescript"].contains(languageId?.lowercased() ?? "")
    }

    /// Prose-like files, where `'` is an apostrophe rather than a quote.
    var isProseMode: Bool {
        ["markdown", "md", "text", "plain", "latex", "tex", ""].contains(languageId?.lowercased() ?? "")
    }

    /// Writing Tools (Apple Intelligence) offer the full inline experience for prose and stay away from code,
    /// where a rewrite would break the source (HIG Writing Tools: opt out for code editors).
    func updateWritingToolsBehavior() {
        writingToolsBehavior = isProseMode ? .complete : .none
        allowedWritingToolsResultOptions = [.plainText]
    }

    // MARK: - Completion

    /// Debounce and decide whether to ask for completions. Triggered
    /// from `textDidChange`.
    func scheduleCompletionRequest() {
        completionTimer?.invalidate()
        completionTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: false) { [weak self] _ in
            self?.requestCompletionsIfEligible()
        }
    }

    private func requestCompletionsIfEligible() {
        let nsString = string as NSString
        let caret = selectedRange().location
        guard caret <= nsString.length else { return }

        // Walk back to find the start of the current word.
        var start = caret
        while start > 0 {
            let prevRange = NSRange(location: start - 1, length: 1)
            let ch = nsString.substring(with: prevRange)
            if ch.unicodeScalars.allSatisfy({ isIdentifierScalar($0) }) {
                start -= 1
            } else {
                break
            }
        }

        let prefix = nsString.substring(with: NSRange(location: start, length: caret - start))

        // Snippets and LaTeX packages are suggested locally (no language server needed).
        snippetCompletions = [:]
        let local = localCompletions(caret: caret)
        localCompletionItems = local?.items ?? []

        // Trigger on:
        //   - a non-empty identifier prefix
        //   - or the character immediately before the caret being "."
        //   - or a matching snippet / package
        var shouldTrigger = !prefix.isEmpty && (onRequestCompletion != nil || local != nil)
        if !shouldTrigger, caret > 0, onRequestCompletion != nil {
            let prev = nsString.substring(with: NSRange(location: caret - 1, length: 1))
            if prev == "." || prev == ":" { shouldTrigger = true }
        }
        if local != nil { shouldTrigger = true }

        guard shouldTrigger else {
            completionController.hide()
            completionPrefixRange = nil
            return
        }

        // A snippet prefix may be longer than the identifier ("\fr" includes the backslash).
        if let local, local.range.length > caret - start {
            completionPrefixRange = local.range
        } else {
            completionPrefixRange = NSRange(location: start, length: caret - start)
        }
        if let local {
            displayCompletions(local.items)
        } else if completionController.isVisible {
            completionController.updatePrefix(prefix)
        }

        guard let onRequestCompletion = onRequestCompletion else { return }
        // Map caret to (line, character).
        var line = 0
        var idx = 0
        while idx < caret {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: idx, length: caret - idx))
            if r.location == NSNotFound { break }
            idx = r.location + 1
            line += 1
        }
        let character = caret - idx
        onRequestCompletion(line, character, prefix)
    }

    /// Called by the host view (via notification) once LSP results
    /// come back. Anchors the popup at the caret position.
    func displayCompletions(_ items: [CompletionItem]) {
        guard !items.isEmpty else {
            completionController.hide()
            return
        }
        // The answer may arrive after the text or the caret changed (deleted, clicked elsewhere).
        if completionPrefixRange != nil && validCompletionRange() == nil {
            completionController.hide()
            completionPrefixRange = nil
            return
        }
        let prefix: String = {
            if let range = validCompletionRange() {
                return (string as NSString).substring(with: range)
            }
            return ""
        }()

        let caretRect = firstRect(forCharacterRange: selectedRange(), actualRange: nil)
        let caretInWindow = window?.convertFromScreen(caretRect) ?? caretRect
        let caretInView = convert(caretInWindow, from: nil)
        let anchor = NSPoint(x: caretInView.origin.x, y: caretInView.origin.y)

        completionController.show(items: items, prefix: prefix, near: anchor, in: self)
    }

    /// The word prefix being completed, if it still ends at the caret of an empty selection inside the text.
    func validCompletionRange() -> NSRange? {
        guard let range = completionPrefixRange else { return nil }
        let selection = selectedRange()
        guard selection.length == 0, NSMaxRange(range) <= (string as NSString).length,
              NSMaxRange(range) == selection.location else { return nil }
        return range
    }

    /// Closes the completion popup when the caret left the word being completed (click, arrow keys).
    func hideCompletionsIfCaretMoved() {
        guard completionController.isVisible, completionPrefixRange != nil, validCompletionRange() == nil else { return }
        completionController.hide()
        completionPrefixRange = nil
    }

    /// Insert the currently-selected completion item, replacing the active prefix range. Returns false (and closes
    /// the popup) when there is nothing valid to insert, so the key does its normal job.
    @discardableResult
    private func commitSelectedCompletion() -> Bool {
        guard let item = completionController.selectedItem else {
            completionController.hide()
            return false
        }
        let range: NSRange
        if completionPrefixRange == nil {
            range = selectedRange()
        } else if let valid = validCompletionRange() {
            range = valid
        } else {
            completionController.hide()
            completionPrefixRange = nil
            return false
        }
        completionController.hide()
        completionPrefixRange = nil
        if let snippet = snippetCompletions[item.id] {
            insertSnippet(snippet, replacing: range)
            return true
        }
        if shouldChangeText(in: range, replacementString: item.insertText) {
            replaceCharacters(in: range, with: item.insertText)
            didChangeText()
        }
        return true
    }

    /// Routes keys to the completion popup while it is visible (arrows, Return/Tab accept, Escape closes); otherwise default handling plus completion triggering.
    override func keyDown(with event: NSEvent) {
        if completionController.isVisible {
            switch event.keyCode {
            case 125: // arrow down
                completionController.moveSelection(by: 1)
                return
            case 126: // arrow up
                completionController.moveSelection(by: -1)
                return
            case 36 where isWritingDocument, 76 where isWritingDocument:
                // Writing prose, LaTeX or HTML: Return starts a new line; Tab accepts a suggestion.
                completionController.hide()
                completionPrefixRange = nil
            case 36, 76, 48: // return, numpad enter, tab
                if commitSelectedCompletion() { return }
            case 53: // esc
                completionController.hide()
                completionPrefixRange = nil
                return
            default:
                break
            }
        }
        if vimHandleKeyDown(event) { return }
        let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
        if event.keyCode == 48, flags.isEmpty, acceptInlineSuggestion() {
            return
        }
        if event.keyCode == 53, inlineSuggestion != nil {
            dismissInlineSuggestion()
            return
        }
        if event.keyCode == 53, flags.isEmpty, collapseCursors() {
            return
        }
        if event.keyCode == 48, flags.isEmpty, jumpToNextSnippetStop() {
            return
        }
        if event.keyCode == 53 { endSnippetSession() }
        super.keyDown(with: event)
    }

    private func isIdentifierScalar(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
    }

    /// Show an NSPopover with the given text anchored to the most
    /// recent hover position. Caller is responsible for ensuring the
    /// text is non-empty.
    func showHoverPopover(text: String) {
        guard !text.isEmpty else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 360, height: 160)

        let host = NSHostingController(rootView: HoverPopoverContent(text: text))
        popover.contentViewController = host

        // Anchor to a 2x2 rect around the mouse point so the popover
        // points to the symbol.
        let anchor = NSRect(
            x: lastMousePoint.x - 1,
            y: lastMousePoint.y - 1,
            width: 2,
            height: 2
        )
        popover.show(relativeTo: anchor, of: self, preferredEdge: .maxY)
    }

    /// Selects the UTF-16 range posted by the find bar and scrolls it into view (clamped to the text length).
    @objc private func handleSelectRange(_ note: Notification) {
        guard isTarget(of: note), let range = note.object as? NSRange else { return }
        let length = (string as NSString).length
        guard range.location <= length else { return }
        let clamped = NSRange(location: range.location, length: min(range.length, length - range.location))
        setSelectedRange(clamped)
        scrollRangeToVisible(clamped)
        showFindIndicator(for: clamped)
    }

    @objc private func handleScrollToLine(_ note: Notification) {
        guard isTarget(of: note), let line = note.object as? Int else { return }
        scrollAndSelect(line: line)
    }

    /// Place the caret at the start of `line` and scroll it into view.
    func scrollAndSelect(line: Int) {
        let nsString = string as NSString
        var idx = 0
        var current = 0
        while current < line {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: idx, length: nsString.length - idx))
            if r.location == NSNotFound { break }
            idx = r.location + 1
            current += 1
        }
        let lineRange = nsString.lineRange(for: NSRange(location: idx, length: 0))
        setSelectedRange(NSRange(location: idx, length: 0))
        scrollRangeToVisible(lineRange)
        window?.makeFirstResponder(self)
    }

    /// Handles clicks on calculation results (insert), Cmd-click (go to definition); otherwise default behaviour.
    override func mouseDown(with event: NSEvent) {
        endSnippetSession()
        let clickPoint = convert(event.locationInWindow, from: nil)
        if handleStickyHeaderClick(at: clickPoint) { return }
        if let hit = calcHitAreas.first(where: { $0.rect.contains(clickPoint) }) {
            insertCalculationResult(hit.annotation)
            return
        }
        if unfoldMarker(at: clickPoint) { return }
        if let line = codeLensLine(at: clickPoint), let onCodeLensClick {
            onCodeLensClick(line)
            return
        }
        // Command-click: send a go-to-definition request rather than
        // performing a normal selection. We compute the click target
        // ourselves because NSTextView resets the selection in super.
        if event.modifierFlags.contains(.command), let onCommandClick = onCommandClick {
            let pointInView = convert(event.locationInWindow, from: nil)
            if let (line, character) = position(for: pointInView) {
                onCommandClick(line, character)
                return
            }
        }
        super.mouseDown(with: event)
        window?.makeFirstResponder(self)
    }

    /// Convert a point in this view's coordinate system to a 0-based
    /// (line, character) pair in the document text.
    func position(for point: NSPoint) -> (Int, Int)? {
        guard let layoutManager = layoutManager,
              let textContainer = textContainer else { return nil }
        let containerPoint = NSPoint(
            x: point.x - textContainerInset.width,
            y: point.y - textContainerInset.height
        )
        let glyph = layoutManager.glyphIndex(for: containerPoint, in: textContainer)
        let charIndex = layoutManager.characterIndexForGlyph(at: glyph)
        let nsString = string as NSString
        let safe = min(charIndex, nsString.length)
        var line = 0
        var idx = 0
        while idx < safe {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: idx, length: safe - idx))
            if r.location == NSNotFound { break }
            idx = r.location + 1
            line += 1
        }
        let character = safe - idx
        return (line, character)
    }

    /// Debounces highlighting by 40 ms so fast typing does not re-highlight on every key.
    func scheduleHighlighting() {
        highlightTimer?.invalidate()
        highlightTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: false) { [weak self] _ in
            self?.applyHighlighting()
        }
    }

    /// Highlights the text with `HighlightEngine` (tree-sitter, lexer, prose rules). Small texts are highlighted
    /// right away; large ones are parsed in the background and colored when the result is still current.
    func applyHighlighting() {
        guard !isApplyingHighlights, textStorage != nil else { return }
        let text = string
        let language = languageId
        let engine = options.syntaxEngine
        highlightGeneration += 1
        let generation = highlightGeneration
        if (text as NSString).length < 80_000 {
            applySpans(HighlightEngine.spans(for: text, languageId: language, engine: engine))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let spans = HighlightEngine.spans(for: text, languageId: language, engine: engine)
            DispatchQueue.main.async {
                guard let self, generation == self.highlightGeneration, self.string == text else { return }
                self.applySpans(spans)
            }
        }
    }

    /// Resets the text to the base style, then applies `spans` and the diagnostic underlines.
    private func applySpans(_ spans: [HighlightSpan]) {
        guard !isApplyingHighlights, let textStorage else { return }
        isApplyingHighlights = true
        defer { isApplyingHighlights = false }
        let fullRange = NSRange(location: 0, length: (string as NSString).length)
        textStorage.beginEditing()
        textStorage.setAttributes(baseAttributes, range: fullRange)
        var style = HighlightStyle(theme: theme, font: editorFont)
        style.scaledHeadings = options.scaledHeadings
        style.apply(spans, to: textStorage)
        if !semanticSpans.isEmpty, semanticSpansLength == fullRange.length {
            style.apply(semanticSpans, to: textStorage)
        }
        applyBracketPairColors(spans: spans, to: textStorage)
        applyRainbowColumns(to: textStorage)
        applyDiagnosticDecorations(to: textStorage, fullRange: fullRange)
        textStorage.endEditing()
        typingAttributes = baseAttributes
    }

    private func applyDiagnosticDecorations(to storage: NSTextStorage, fullRange: NSRange) {
        guard !editorDiagnostics.isEmpty else { return }
        let nsString = string as NSString

        for diag in editorDiagnostics {
            guard let nsRange = diagnosticNSRange(diag.range, in: nsString),
                  NSIntersectionRange(nsRange, fullRange).length > 0 else { continue }

            let color: NSColor = {
                switch diag.severity {
                case .error: return .systemRed
                case .warning: return .systemOrange
                case .information: return .systemBlue
                case .hint: return .systemGray
                }
            }()

            storage.addAttribute(.underlineStyle,
                                 value: (NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue),
                                 range: nsRange)
            storage.addAttribute(.underlineColor, value: color, range: nsRange)
            // Tooltip on hover. NSToolTipAttributeName is poorly
            // documented; fall back to NSAttachmentAttributeName-style
            // accessibility label.
            storage.addAttribute(.toolTip, value: diag.message, range: nsRange)
        }
    }

    private func diagnosticNSRange(_ range: LSPRange, in nsString: NSString) -> NSRange? {
        guard let startIdx = utf16Offset(forLine: range.start.line, character: range.start.character, in: nsString),
              let endIdx = utf16Offset(forLine: range.end.line, character: range.end.character, in: nsString) else {
            return nil
        }
        let lo = min(startIdx, endIdx)
        let hi = max(startIdx, endIdx)
        // Empty diagnostic ranges (single point) are common — widen to
        // the rest of the line so the user can see the marker.
        if lo == hi {
            let lineRange = nsString.lineRange(for: NSRange(location: lo, length: 0))
            return NSRange(location: lo, length: max(1, lineRange.location + lineRange.length - lo - 1))
        }
        return NSRange(location: lo, length: hi - lo)
    }

    /// Convert (line, character) — both 0-based UTF-16 — to a string
    /// offset suitable for NSRange.
    private func utf16Offset(forLine line: Int, character: Int, in nsString: NSString) -> Int? {
        if line < 0 || character < 0 { return nil }
        var current = 0
        var lineNumber = 0
        let length = nsString.length
        while lineNumber < line {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: current, length: length - current))
            if r.location == NSNotFound { return nil }
            current = r.location + 1
            lineNumber += 1
        }
        let lineEnd: Int = {
            let r = nsString.range(of: "\n", options: [], range: NSRange(location: current, length: length - current))
            return r.location == NSNotFound ? length : r.location
        }()
        let offset = min(current + character, lineEnd)
        return offset
    }
}

#endif
