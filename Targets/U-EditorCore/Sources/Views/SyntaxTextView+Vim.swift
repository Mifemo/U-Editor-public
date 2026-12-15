import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// What the status bar shows while Vim mode is on.
struct VimStatus: Equatable {
    var mode: VimMode = .normal
    /// The keys of an unfinished command ("2d").
    var pending = ""
    /// The register a macro is recorded into.
    var recording: Character?
    /// What is typed on the command line (":set nu", "/text"), nil outside the command line.
    var commandLine: String?
    /// The last message or error of the engine.
    var message = ""
    var isError = false

    /// "NORMAL", "INSERT", "VISUAL" ... (the mode shown in the status bar).
    var modeText: String { mode.label }

    /// Everything after the mode: recording state, pending keys, command line or message.
    var detailText: String {
        var parts: [String] = []
        if let recording { parts.append("recording @\(recording)") }
        if let commandLine {
            parts.append(commandLine)
        } else if !pending.isEmpty {
            parts.append(pending)
        } else if !message.isEmpty {
            parts.append(message)
        }
        return parts.joined(separator: "  ")
    }
}

/// Turns key events into the key tokens of the Vim engine (`VimKeys`).
enum VimKeyMapper {
    /// The token for a key press, or nil when the key is not Vim's: shortcuts with ⌘, modified arrows and function
    /// keys, dead keys. `characters` are the typed characters, `charactersIgnoringModifiers` the key without ⌃ and ⌥.
    static func token(keyCode: UInt16, characters: String, charactersIgnoringModifiers: String,
                      modifiers: NSEvent.ModifierFlags) -> String? {
        let flags = modifiers.intersection([.command, .control, .option, .shift])
        if flags.contains(.command) { return nil }
        let plain = flags.isEmpty || flags == [.shift]
        switch keyCode {
        case 53: return flags.isEmpty ? "<Esc>" : nil
        case 36, 76: return plain ? "<CR>" : nil
        case 51: return plain ? "<BS>" : nil
        case 117: return plain ? "<Del>" : nil
        case 48:
            if flags.isEmpty { return "<Tab>" }
            return flags == [.shift] ? "<S-Tab>" : nil
        case 123: return flags.isEmpty ? "<Left>" : nil
        case 124: return flags.isEmpty ? "<Right>" : nil
        case 125: return flags.isEmpty ? "<Down>" : nil
        case 126: return flags.isEmpty ? "<Up>" : nil
        case 115: return flags.isEmpty ? "<Home>" : nil
        case 119: return flags.isEmpty ? "<End>" : nil
        case 116: return flags.isEmpty ? "<PageUp>" : nil
        case 121: return flags.isEmpty ? "<PageDown>" : nil
        default: break
        }
        if flags.contains(.control) {
            guard !flags.contains(.option), let first = charactersIgnoringModifiers.lowercased().first, first.isASCII else { return nil }
            if first == "[" { return "<Esc>" }
            return first.isLetter ? "<C-\(first)>" : nil
        }
        guard characters.count == 1, let scalar = characters.unicodeScalars.first else { return nil }
        // Control characters and the private-use scalars AppKit uses for function and arrow keys.
        if scalar.value < 0x20 || scalar.value == 0x7F || (0xF700...0xF8FF).contains(scalar.value) { return nil }
        return characters
    }
}

extension VimKeyMapper {
    /// Keys whose meaning depends on which lines are visible (H, M, L and the scrolling commands).
    static func needsViewport(_ token: String) -> Bool {
        ["H", "M", "L", "<C-d>", "<C-u>", "<C-f>", "<C-b>", "<C-e>", "<C-y>", "<PageDown>", "<PageUp>"].contains(token)
    }
}

/// The engine of one text view with the state around it.
final class VimController {
    let buffer: VimLineBuffer
    let engine: VimEngine
    /// The `.vimrc` text this controller was set up with.
    let rc: String
    /// The text the buffer holds (equal to the text view's string after every key).
    var text = ""
    /// The characters of the text view changed behind the engine's back.
    var textIsStale = true
    /// True while the engine's edits are applied to the text view.
    var isApplying = false
    /// The selection the controller set (a different one means the mouse or a command moved it).
    var lastSelection: NSRange?
    var observer: NSObjectProtocol?
    var hintTimer: Timer?
    var mappingTimer: Timer?
    var hintPopover: NSPopover?
    var status = VimStatus()
    var message = ""
    var messageIsError = false

    init(rc: String) {
        let buffer = VimLineBuffer()
        self.buffer = buffer
        self.engine = VimEngine(buffer: buffer)
        self.rc = rc
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        hintTimer?.invalidate()
        mappingTimer?.invalidate()
    }
}

extension SyntaxTextView {
    // MARK: Switching Vim mode on and off

    /// Called with every options change: starts, restarts (new `.vimrc`) or stops Vim mode.
    func applyVimOptions(_ newOptions: EditorOptions) {
        if newOptions.vimMode {
            if vim == nil || vim?.rc != newOptions.vimRC { enableVim(rc: newOptions.vimRC) }
        } else if vim != nil {
            disableVim()
        }
    }

    private func enableVim(rc: String) {
        disableVim()
        let controller = VimController(rc: rc)
        let engine = controller.engine
        engine.clipboardRead = { NSPasteboard.general.string(forType: .string) }
        engine.clipboardWrite = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        engine.options.tabStop = max(1, options.tabWidth)
        engine.options.shiftWidth = max(1, options.tabWidth)
        engine.options.expandTab = options.insertSpaces
        engine.options.autoIndent = options.autoIndent
        let problems = rc.isEmpty ? [] : engine.loadVimrc(rc)
        if !problems.isEmpty {
            controller.message = "\(problems.count) line\(problems.count == 1 ? "" : "s") of .vimrc ignored"
            controller.messageIsError = true
        }
        if let storage = textStorage {
            controller.observer = NotificationCenter.default.addObserver(
                forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
            ) { [weak controller] note in
                guard let controller, !controller.isApplying,
                      let edited = note.object as? NSTextStorage, edited.editedMask.contains(.editedCharacters) else { return }
                controller.textIsStale = true
            }
        }
        vim = controller
        vimSync(controller)
        // This runs while SwiftUI updates the view: the status goes out on the next turn of the run loop.
        vimPublishStatus(controller, deferred: true)
        updateInsertionPointStateAndRestartTimer(true)
        needsDisplay = true
    }

    private func disableVim() {
        guard let controller = vim else { return }
        controller.hintPopover?.close()
        controller.hintTimer?.invalidate()
        controller.mappingTimer?.invalidate()
        vim = nil
        updateInsertionPointStateAndRestartTimer(true)
        needsDisplay = true
        // Leave a caret, not a Vim selection (on the next turn of the run loop: this runs during a SwiftUI update).
        DispatchQueue.main.async { [weak self] in
            guard let self, self.vim == nil else { return }
            self.setSelectedRange(NSRange(location: self.selectedRange().location, length: 0))
            self.onVimStatus?(nil)
        }
    }

    // MARK: Keys

    /// Routes a key press to the engine. Returns true when the engine used it.
    func vimHandleKeyDown(_ event: NSEvent) -> Bool {
        guard let controller = vim, !hasMarkedText() else { return false }
        guard let token = VimKeyMapper.token(keyCode: event.keyCode, characters: event.characters ?? "",
                                             charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                                             modifiers: event.modifierFlags) else { return false }
        let engine = controller.engine
        // Esc in normal mode with nothing pending belongs to the app (closes the find bar and so on).
        let escapeForApp = token == "<Esc>" && engine.mode == .normal && engine.pendingKeys.isEmpty && !engine.hasPendingMapping
        if token == "<Esc>" { dismissInlineSuggestion() }
        vimSync(controller, viewport: VimKeyMapper.needsViewport(token))
        let output = engine.handle(key: token)
        guard output.handled else { return false }
        vimApply(output, controller)
        return !escapeForApp
    }

    /// Brings the engine up to date with the text view: text changes made elsewhere, the caret, the visible lines.
    private func vimSync(_ controller: VimController, viewport: Bool = false) {
        let engine = controller.engine
        if controller.textIsStale {
            let current = string
            controller.buffer.setText(current)
            controller.text = current
            controller.textIsStale = false
            engine.textChangedExternally()
            controller.lastSelection = nil
        }
        let range = selectedRange()
        if range != controller.lastSelection {
            let text = controller.text
            if range.length == 0 || engine.mode.isInsertLike {
                if engine.mode.isVisual { engine.resetToNormal() }
                engine.moveCursor(to: VimTextMap.position(ofUTF16Offset: range.location, in: text))
            } else {
                let anchor = VimTextMap.position(ofUTF16Offset: range.location, in: text)
                let head = VimTextMap.position(ofUTF16Offset: max(range.location, range.location + range.length - 1), in: text)
                engine.select(anchor: anchor, cursor: head)
            }
        }
        // The visible lines matter for H, M, L and the scrolling commands only.
        if viewport, let layoutManager, let textContainer {
            let visible = visibleRect
            let origin = textContainerOrigin
            let point = NSPoint(x: 0, y: max(0, visible.minY - origin.y))
            let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyph)
            engine.topLine = VimTextMap.position(ofUTF16Offset: characterIndex, in: controller.text).line
            let lineHeight = max(1, layoutManager.defaultLineHeight(for: editorFont))
            engine.visibleLines = max(1, Int(visible.height / lineHeight))
        }
    }

    // MARK: Applying the engine's changes

    private func vimApply(_ output: VimOutput, _ controller: VimController) {
        let engine = controller.engine
        controller.isApplying = true
        if !output.edits.isEmpty {
            let newText = controller.buffer.text
            if let edit = VimTextMap.replacement(from: controller.text, to: newText) {
                replace(edit.range, with: edit.text)
            }
            controller.text = newText
        }
        controller.isApplying = false
        vimShowSelection(controller)
        controller.message = ""
        controller.messageIsError = false
        for effect in output.effects {
            switch effect {
            case .save:
                NotificationCenter.default.post(name: .ueSaveFile, object: nil)
            case .close:
                NotificationCenter.default.post(name: .ueCloseTab, object: nil)
            case .saveAndClose:
                NotificationCenter.default.post(name: .ueSaveFile, object: nil)
                NotificationCenter.default.post(name: .ueCloseTab, object: nil)
            case .message(let text):
                controller.message = text
            case .error(let text):
                controller.message = text
                controller.messageIsError = true
            case .scroll(let scroll):
                vimScroll(scroll)
            case .option(let name, let value):
                vimHostOption(name, value)
            case .clipboard:
                break
            }
        }
        vimPublishStatus(controller)
        vimUpdateHints(controller)
        vimUpdateMappingTimer(controller)
        if engine.mode == .jump || !output.effects.isEmpty { needsDisplay = true }
    }

    /// Puts the engine's caret or visual selection into the text view.
    private func vimShowSelection(_ controller: VimController) {
        let engine = controller.engine
        let text = controller.text
        let length = text.utf16.count
        func offset(_ line: Int, _ column: Int) -> Int {
            VimTextMap.utf16Offset(of: VimPosition(line: line, column: column), in: text)
        }
        var ranges: [NSRange] = []
        var active = offset(engine.cursor.line, engine.cursor.column)
        if let selection = engine.selection {
            switch selection.kind {
            case .characters:
                let start = offset(selection.start.line, selection.start.column)
                var end = offset(selection.end.line, selection.end.column + 1)
                if selection.end.column >= controller.buffer.lineLength(at: selection.end.line) { end = min(length, end + 1) }
                ranges = [NSRange(location: start, length: max(0, end - start))]
            case .lines:
                let start = offset(selection.start.line, 0)
                let lastLine = selection.end.line
                let end = min(length, offset(lastLine, controller.buffer.lineLength(at: lastLine)) + 1)
                ranges = [NSRange(location: start, length: max(0, end - start))]
            case .block:
                for line in selection.start.line...max(selection.start.line, selection.end.line) {
                    let lineLength = controller.buffer.lineLength(at: line)
                    let from = min(selection.left, lineLength)
                    let to = selection.toEnd ? lineLength : min(selection.right, lineLength)
                    if to > from { ranges.append(NSRange(location: offset(line, from), length: offset(line, to) - offset(line, from))) }
                }
            }
        }
        if ranges.isEmpty { ranges = [NSRange(location: active, length: 0)] }
        active = min(active, length)
        if ranges.count == 1 {
            setSelectedRange(ranges[0])
        } else {
            setSelectedRanges(ranges.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false)
        }
        controller.lastSelection = selectedRange()
        scrollRangeToVisible(NSRange(location: active, length: 0))
    }

    private func vimPublishStatus(_ controller: VimController, deferred: Bool = false) {
        let engine = controller.engine
        var status = VimStatus()
        status.mode = engine.mode
        status.pending = engine.pendingKeys
        status.recording = engine.recordingRegister
        if engine.mode == .commandLine {
            status.commandLine = String(engine.commandPrompt) + engine.commandLineText
        }
        status.message = controller.message
        status.isError = controller.messageIsError
        let modeChanged = controller.status.mode != status.mode
        if status != controller.status || deferred {
            controller.status = status
            if deferred {
                DispatchQueue.main.async { [weak self, weak controller] in
                    guard let self, let controller, self.vim === controller else { return }
                    self.onVimStatus?(status)
                }
            } else {
                onVimStatus?(status)
            }
        }
        if modeChanged {
            updateInsertionPointStateAndRestartTimer(true)
            setNeedsDisplay(vimCaretRect().insetBy(dx: -4, dy: -2))
        }
    }

    // MARK: Scrolling and host options

    private func vimScroll(_ scroll: VimScroll) {
        guard let scrollView = enclosingScrollView, let layoutManager else { return }
        let clip = scrollView.contentView
        let lineHeight = max(1, layoutManager.defaultLineHeight(for: editorFont))
        var origin = clip.bounds.origin
        switch scroll {
        case .lines(let count):
            origin.y += CGFloat(count) * lineHeight
        case .cursorToTop:
            origin.y = vimCaretRect().minY - textContainerInset.height
        case .cursorToCenter:
            origin.y = vimCaretRect().midY - clip.bounds.height / 2
        case .cursorToBottom:
            origin.y = vimCaretRect().maxY - clip.bounds.height + textContainerInset.height
        }
        let maxY = max(0, frame.height - clip.bounds.height)
        origin.y = min(max(0, origin.y), maxY)
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// `:set number`, `:set nowrap` ... change the matching setting of the app.
    private func vimHostOption(_ name: String, _ value: String) {
        let enabled = value == "true"
        let key: String
        switch name {
        case "number": key = SettingsKey.showLineNumbers
        case "wrap": key = SettingsKey.wordWrap
        case "list": key = SettingsKey.showInvisibles
        case "cursorline": key = SettingsKey.highlightCurrentLine
        default: return
        }
        UserDefaults.standard.set(enabled, forKey: key)
    }

    // MARK: Mapping timeout

    private func vimUpdateMappingTimer(_ controller: VimController) {
        controller.mappingTimer?.invalidate()
        controller.mappingTimer = nil
        guard controller.engine.hasPendingMapping else { return }
        let delay = Double(max(100, controller.engine.options.timeoutLen)) / 1000
        controller.mappingTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self, weak controller] _ in
            guard let self, let controller, self.vim === controller else { return }
            self.vimSync(controller)
            let output = controller.engine.flushPendingMappings()
            self.vimApply(output, controller)
        }
    }

    // MARK: Which-key hints

    private func vimUpdateHints(_ controller: VimController) {
        controller.hintTimer?.invalidate()
        controller.hintTimer = nil
        let engine = controller.engine
        guard !engine.pendingKeys.isEmpty, !engine.mode.isInsertLike else {
            controller.hintPopover?.close()
            controller.hintPopover = nil
            return
        }
        controller.hintTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self, weak controller] _ in
            guard let self, let controller, self.vim === controller else { return }
            self.vimShowHints(controller)
        }
    }

    private func vimShowHints(_ controller: VimController) {
        let engine = controller.engine
        let hints = VimWhichKey.hints(forPending: engine.pendingKeys, mode: engine.mode, surround: engine.surroundEnabled)
        guard !hints.isEmpty, window != nil else { return }
        controller.hintPopover?.close()
        let popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let title = engine.pendingKeys
        popover.contentViewController = NSHostingController(rootView: VimHintsView(pending: title, hints: hints))
        popover.show(relativeTo: vimCaretRect(), of: self, preferredEdge: .maxY)
        controller.hintPopover = popover
    }

    // MARK: Caret

    /// The rectangle of the character at the caret in view coordinates.
    func vimCaretRect() -> NSRect {
        guard let layoutManager, let textContainer else { return NSRect(x: 0, y: 0, width: 8, height: 16) }
        let ns = string as NSString
        let location = min(selectedRange().location, ns.length)
        let origin = textContainerOrigin
        var rect: NSRect
        if location < ns.length, ns.character(at: location) != 10 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
            rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        } else if ns.length > 0, location > 0, location == ns.length, ns.character(at: location - 1) != 10 {
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location - 1, length: 1), actualCharacterRange: nil)
            rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            rect.origin.x = rect.maxX
            rect.size.width = 0
        } else if ns.length > 0, location < ns.length {
            let glyph = layoutManager.glyphIndexForCharacter(at: location)
            rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            rect.size.width = 0
        } else {
            rect = layoutManager.extraLineFragmentRect
            if rect.isEmpty { rect = NSRect(x: 0, y: 0, width: 0, height: layoutManager.defaultLineHeight(for: editorFont)) }
            rect.size.width = 0
        }
        rect.origin.x += origin.x
        rect.origin.y += origin.y
        return rect
    }

    /// The width of the block that replaces the thin caret in normal mode: the character's, else a space.
    private var vimCaretWidth: CGFloat {
        let rect = vimCaretRect()
        if rect.width > 1 { return rect.width }
        return max(6, NSString(string: " ").size(withAttributes: [.font: editorFont]).width)
    }

    /// The rectangle to draw the caret in: a block in normal and visual mode, an underline in replace mode;
    /// nil for the system caret.
    func vimCaretShape(for rect: NSRect) -> NSRect? {
        guard let mode = vim?.engine.mode else { return nil }
        switch mode {
        case .normal, .visual, .visualLine, .visualBlock, .jump:
            var block = rect
            block.size.width = vimCaretWidth
            return block
        case .replace:
            return NSRect(x: rect.minX, y: rect.maxY - 2, width: vimCaretWidth, height: 2)
        case .insert, .commandLine:
            return nil
        }
    }

    /// Widens an invalidated caret rectangle to cover the block.
    func vimInvalidRect(_ rect: NSRect) -> NSRect {
        guard vim != nil, rect.width <= 4 else { return rect }
        var wider = rect
        wider.size.width = 48
        return wider
    }

    // MARK: Jump labels

    /// Draws the labels of an easymotion-style jump over the text.
    func drawVimOverlays() {
        guard let controller = vim, controller.engine.mode == .jump,
              let layoutManager, let textContainer else { return }
        let text = controller.text
        let origin = textContainerOrigin
        let font = NSFont.monospacedSystemFont(ofSize: max(10, options.fontSize - 1), weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        for label in controller.engine.jumpLabels {
            let location = VimTextMap.utf16Offset(of: label.position, in: text)
            guard location < text.utf16.count else { continue }
            let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            rect.origin.x += origin.x
            rect.origin.y += origin.y
            let size = NSString(string: String(label.label)).size(withAttributes: attributes)
            let pill = NSRect(x: rect.minX, y: rect.minY, width: max(rect.width, size.width + 4), height: rect.height)
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: pill, xRadius: 3, yRadius: 3).fill()
            NSString(string: String(label.label)).draw(
                at: NSPoint(x: pill.minX + (pill.width - size.width) / 2, y: pill.minY + (pill.height - size.height) / 2),
                withAttributes: attributes)
        }
    }
}

/// The which-key popover: the keys that can follow the pending command.
struct VimHintsView: View {
    let pending: String
    let hints: [VimHint]

    var body: some View {
        VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
            Text(pending)
                .font(.headline.monospaced())
            Divider()
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(alignment: .firstTextBaseline, spacing: HIGMetrics.controlSpacing) {
                    Text(hint.key)
                        .font(.callout.monospaced())
                        .frame(minWidth: 96, alignment: .leading)
                    Text(hint.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(HIGMetrics.barPadding)
        .fixedSize()
        .accessibilityLabel("Vim command hints")
    }
}
#endif
