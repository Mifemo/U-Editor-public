#if os(macOS)
import SwiftUI
import AppKit

// Visual (WYSIWYG) Markdown editor, ported from Xcode-Markdown's VisualEditorView/FormattingToolbar.
//
// The Markdown <-> rich text mapping lives in `VisualMarkdownCodec` below instead of MarkdownCore's
// `AttributedStringMarkdownConverter`: that converter's NSAttributedString -> Markdown direction only knows
// bold/italic/inline code/links (no headings, lists, quotes, code blocks, strikethrough), so writing its output
// back into the document would destroy the source on the first keystroke.
//
// Model: one Markdown line = one paragraph of the text view. Every paragraph carries its block kind and its
// original Markdown prefix ("## ", "  - [x] ", "> ", ...) as attributes, plus the source line it was rendered
// from. Paragraphs the user did not change are written back verbatim, so editing one line never rewrites the
// rest of the document.

// MARK: - Public view

/// Formatting toolbar on top of a rich text view that edits `markdown` in place.
struct VisualMarkdownEditor: View {
    @Binding var markdown: String
    var isDark: Bool
    var fontSize: CGFloat = 15

    @StateObject private var controller = VisualMarkdownController()

    init(markdown: Binding<String>, isDark: Bool, fontSize: CGFloat = 15) {
        self._markdown = markdown
        self.isDark = isDark
        self.fontSize = fontSize
    }

    var body: some View {
        let theme = VisualMarkdownTheme(fontSize: fontSize, isDark: isDark)
        VStack(spacing: 0) {
            VisualMarkdownToolbar(controller: controller, theme: theme)
            Divider()
            VisualMarkdownTextRepresentable(markdown: $markdown, theme: theme, controller: controller)
        }
        .background(Color(nsColor: theme.backgroundColor))
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

// MARK: - Theme

/// Fonts and colors of the visual editor; derived from the host's font size and light/dark choice.
struct VisualMarkdownTheme: Equatable {
    var fontSize: CGFloat
    var isDark: Bool

    init(fontSize: CGFloat = 15, isDark: Bool = false) {
        self.fontSize = max(8, fontSize)
        self.isDark = isDark
    }

    var textColor: NSColor {
        isDark ? NSColor(srgbRed: 0.88, green: 0.88, blue: 0.90, alpha: 1)
               : NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
    }

    var secondaryTextColor: NSColor {
        isDark ? NSColor(srgbRed: 0.60, green: 0.60, blue: 0.64, alpha: 1)
               : NSColor(srgbRed: 0.42, green: 0.42, blue: 0.45, alpha: 1)
    }

    var backgroundColor: NSColor {
        isDark ? NSColor(srgbRed: 0.12, green: 0.12, blue: 0.13, alpha: 1)
               : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1)
    }

    var toolbarBackgroundColor: NSColor {
        isDark ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1)
               : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)
    }

    var codeBackgroundColor: NSColor {
        isDark ? NSColor(srgbRed: 0.20, green: 0.20, blue: 0.22, alpha: 1)
               : NSColor(srgbRed: 0.94, green: 0.94, blue: 0.95, alpha: 1)
    }

    var linkColor: NSColor {
        isDark ? NSColor(srgbRed: 0.42, green: 0.67, blue: 1.0, alpha: 1)
               : NSColor(srgbRed: 0.0, green: 0.40, blue: 0.85, alpha: 1)
    }

    var bodyFont: NSFont { NSFont.systemFont(ofSize: fontSize) }

    var codeFont: NSFont {
        NSFont.monospacedSystemFont(ofSize: max(8, (fontSize * 0.9).rounded()), weight: .regular)
    }

    func headingFont(level: Int) -> NSFont {
        let scales: [CGFloat] = [1.9, 1.55, 1.3, 1.15, 1.0, 0.9]
        let index = min(max(level, 1), 6) - 1
        return NSFont.systemFont(ofSize: (fontSize * scales[index]).rounded(), weight: .bold)
    }

    func font(for kind: VisualMarkdownBlockKind) -> NSFont {
        if let level = kind.headingLevel { return headingFont(level: level) }
        if kind.isVerbatim { return codeFont }
        return bodyFont
    }

    func color(for kind: VisualMarkdownBlockKind) -> NSColor {
        switch kind {
        case .quote, .fenceOpen, .fenceClose:
            return secondaryTextColor
        default:
            return textColor
        }
    }
}

// MARK: - Block kinds and styles

/// What a paragraph of the visual editor is in Markdown (stored on the paragraph as an attribute).
enum VisualMarkdownBlockKind: String {
    case body
    case heading1, heading2, heading3, heading4, heading5, heading6
    case quote
    case bullet
    case ordered
    case task
    /// A line inside a fenced code block (written back verbatim).
    case code
    case fenceOpen
    case fenceClose
    /// A line the editor does not interpret (tables, HTML, rules, definitions, indented code); verbatim.
    case raw

    static func heading(_ level: Int) -> VisualMarkdownBlockKind {
        switch level {
        case ...1: return .heading1
        case 2: return .heading2
        case 3: return .heading3
        case 4: return .heading4
        case 5: return .heading5
        default: return .heading6
        }
    }

    var headingLevel: Int? {
        switch self {
        case .heading1: return 1
        case .heading2: return 2
        case .heading3: return 3
        case .heading4: return 4
        case .heading5: return 5
        case .heading6: return 6
        default: return nil
        }
    }

    var isHeading: Bool { headingLevel != nil }
    var isList: Bool { self == .bullet || self == .ordered || self == .task }
    var isVerbatim: Bool { self == .code || self == .fenceOpen || self == .fenceClose || self == .raw }
}

/// Paragraph styles offered by the toolbar.
enum VisualMarkdownBlockStyle: Hashable {
    case body
    case heading(Int)
    case quote
    case codeBlock
    case bullet
    case ordered
    case task

    init(kind: VisualMarkdownBlockKind) {
        switch kind {
        case .quote: self = .quote
        case .bullet: self = .bullet
        case .ordered: self = .ordered
        case .task: self = .task
        case .code, .fenceOpen, .fenceClose: self = .codeBlock
        default:
            if let level = kind.headingLevel {
                self = .heading(level)
            } else {
                self = .body
            }
        }
    }

    var title: String {
        switch self {
        case .body: return "Body"
        case .heading(let level): return "Heading \(level)"
        case .quote: return "Quote"
        case .codeBlock: return "Code Block"
        case .bullet: return "Bulleted List"
        case .ordered: return "Numbered List"
        case .task: return "Task List"
        }
    }

    var isList: Bool { self == .bullet || self == .ordered || self == .task }
}

/// Character styles the toolbar toggles.
enum VisualMarkdownInlineFeature {
    case bold
    case italic
    case underline
    case strikethrough
    case code
}

extension NSAttributedString.Key {
    /// `VisualMarkdownBlockKind.rawValue` of the paragraph.
    static let vmeBlock = NSAttributedString.Key("UEVisualMarkdownBlock")
    /// The Markdown prefix of the paragraph as it was in the source ("## ", "  1. ", "> ").
    static let vmePrefix = NSAttributedString.Key("UEVisualMarkdownPrefix")
    /// The source line the paragraph was rendered from, and what the codec would generate for it unchanged.
    static let vmeSource = NSAttributedString.Key("UEVisualMarkdownSource")
    static let vmeCanonical = NSAttributedString.Key("UEVisualMarkdownCanonical")
    /// Display-only list marker characters ("•\t", "3.\t", "☐\t"); never written to Markdown.
    static let vmeMarker = NSAttributedString.Key("UEVisualMarkdownMarker")
    /// Text written back verbatim (images, inline HTML, autolinks, footnote references).
    static let vmeLiteral = NSAttributedString.Key("UEVisualMarkdownLiteral")
    static let vmeBold = NSAttributedString.Key("UEVisualMarkdownBold")
    static let vmeItalic = NSAttributedString.Key("UEVisualMarkdownItalic")
    static let vmeCode = NSAttributedString.Key("UEVisualMarkdownCode")
    /// The link destination exactly as written in Markdown (may contain a title).
    static let vmeLinkTarget = NSAttributedString.Key("UEVisualMarkdownLinkTarget")
}

// MARK: - Codec

/// Markdown <-> NSAttributedString mapping of the visual editor. Pure functions (AppKit only for fonts/colors).
enum VisualMarkdownCodec {

    struct Fence: Equatable {
        var marker: Character
        var length: Int
    }

    /// A classified Markdown line: `prefix + content == line` for every kind but `code`/`raw`/fences, whose
    /// content is the whole line.
    struct Line: Equatable {
        var kind: VisualMarkdownBlockKind
        var prefix: String
        var content: String
    }

    struct InlineStyle: Equatable {
        var bold = false
        var italic = false
        var strikethrough = false
        var underline = false
        var code = false
        var link: String? = nil
        var literal = false

        func has(_ feature: VisualMarkdownInlineFeature) -> Bool {
            switch feature {
            case .bold: return bold
            case .italic: return italic
            case .underline: return underline
            case .strikethrough: return strikethrough
            case .code: return code
            }
        }

        mutating func set(_ feature: VisualMarkdownInlineFeature, _ on: Bool) {
            switch feature {
            case .bold: bold = on
            case .italic: italic = on
            case .underline: underline = on
            case .strikethrough: strikethrough = on
            case .code: code = on
            }
        }
    }

    struct Span: Equatable {
        var text: String
        var style: InlineStyle

        init(_ text: String, _ style: InlineStyle = InlineStyle()) {
            self.text = text
            self.style = style
        }
    }

    enum Marker: Equatable {
        case underline
        case strikethrough
        case bold
        case italic
        case link(String)
    }

    /// Attributes that belong to the paragraph rather than to characters.
    static var paragraphLevelKeys: [NSAttributedString.Key] {
        [.paragraphStyle, .vmeBlock, .vmePrefix, .vmeSource, .vmeCanonical]
    }

    // MARK: Character helpers

    private static let asciiPunctuation: Set<Character> = Set("!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~")

    static func isSpaceOrTab(_ c: Character) -> Bool { c == " " || c == "\t" }
    static func isWordCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber }
    static func isASCIIPunctuation(_ c: Character) -> Bool { asciiPunctuation.contains(c) }
    static func isASCIIDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    // MARK: Block classification

    static func classify(_ line: String) -> Line {
        var fence: Fence? = nil
        return classify(line, openFence: &fence)
    }

    /// Classifies one line. `openFence` carries the open fenced code block between lines.
    static func classify(_ line: String, openFence: inout Fence?) -> Line {
        let chars: [Character] = Array(line)
        let count = chars.count
        var i = 0
        var indent = 0
        while i < count && isSpaceOrTab(chars[i]) {
            indent += chars[i] == "\t" ? 4 : 1
            i += 1
        }

        if let fence = openFence {
            if indent <= 3, let run = fenceRun(chars, at: i), run.marker == fence.marker, run.length >= fence.length,
               isBlank(chars, from: i + run.length) {
                openFence = nil
                return Line(kind: .fenceClose, prefix: "", content: line)
            }
            return Line(kind: .code, prefix: "", content: line)
        }

        if i == count {
            return Line(kind: .body, prefix: "", content: line)
        }

        if indent <= 3 {
            if let run = fenceRun(chars, at: i) {
                let info = chars[(i + run.length)...]
                if run.marker != "`" || !info.contains("`") {
                    openFence = run
                    return Line(kind: .fenceOpen, prefix: "", content: line)
                }
            }

            var h = i
            while h < count && chars[h] == "#" { h += 1 }
            let level = h - i
            if level >= 1 && level <= 6 && (h == count || isSpaceOrTab(chars[h])) {
                var c = h
                while c < count && isSpaceOrTab(chars[c]) { c += 1 }
                return Line(kind: .heading(level), prefix: String(chars[0..<c]), content: String(chars[c...]))
            }

            if chars[i] == ">" {
                var c = i
                while c < count && chars[c] == ">" {
                    c += 1
                    if c < count && chars[c] == " " { c += 1 }
                    var d = c
                    while d < count && chars[d] == " " { d += 1 }
                    if d < count && chars[d] == ">" {
                        c = d
                    } else {
                        break
                    }
                }
                return Line(kind: .quote, prefix: String(chars[0..<c]), content: String(chars[c...]))
            }

            if isThematicBreak(chars, from: i) {
                return Line(kind: .raw, prefix: "", content: line)
            }
            let first = chars[i]
            if first == "|" {
                return Line(kind: .raw, prefix: "", content: line)
            }
            if first == "<" && i + 1 < count {
                let next = chars[i + 1]
                if next == "!" || next == "/" || next.isLetter {
                    let rest = String(chars[i...]).lowercased()
                    if !rest.hasPrefix("<u>") && !rest.hasPrefix("<http") && !rest.hasPrefix("<mailto") {
                        return Line(kind: .raw, prefix: "", content: line)
                    }
                }
            }
            if first == "[" && isDefinition(chars, from: i) {
                return Line(kind: .raw, prefix: "", content: line)
            }
            if first == "$" && i + 1 < count && chars[i + 1] == "$" {
                return Line(kind: .raw, prefix: "", content: line)
            }
        }

        if let item = listMarker(chars, from: i) {
            return Line(kind: item.kind, prefix: String(chars[0..<item.end]), content: String(chars[item.end...]))
        }
        if indent >= 4 {
            return Line(kind: .raw, prefix: "", content: line)
        }
        return Line(kind: .body, prefix: String(chars[0..<i]), content: String(chars[i...]))
    }

    private static func fenceRun(_ chars: [Character], at start: Int) -> Fence? {
        guard start < chars.count else { return nil }
        let marker = chars[start]
        guard marker == "`" || marker == "~" else { return nil }
        var k = start
        while k < chars.count && chars[k] == marker { k += 1 }
        return k - start >= 3 ? Fence(marker: marker, length: k - start) : nil
    }

    private static func isBlank(_ chars: [Character], from start: Int) -> Bool {
        var k = start
        while k < chars.count {
            if !isSpaceOrTab(chars[k]) { return false }
            k += 1
        }
        return true
    }

    static func isThematicBreak(_ chars: [Character], from start: Int) -> Bool {
        var marker: Character? = nil
        var n = 0
        var k = start
        while k < chars.count {
            let c = chars[k]
            k += 1
            if isSpaceOrTab(c) { continue }
            if c != "-" && c != "*" && c != "_" && c != "=" { return false }
            if let m = marker, m != c { return false }
            marker = c
            n += 1
        }
        return n >= 3
    }

    private static func isDefinition(_ chars: [Character], from start: Int) -> Bool {
        var k = start + 1
        while k < chars.count {
            if chars[k] == "]" {
                return k + 1 < chars.count && chars[k + 1] == ":"
            }
            k += 1
        }
        return false
    }

    private static func listMarker(_ chars: [Character], from start: Int) -> (kind: VisualMarkdownBlockKind, end: Int)? {
        let count = chars.count
        guard start < count else { return nil }
        var k = start
        var kind: VisualMarkdownBlockKind
        let c = chars[k]
        if c == "-" || c == "*" || c == "+" {
            kind = .bullet
            k += 1
        } else if isASCIIDigit(c) {
            while k < count && isASCIIDigit(chars[k]) { k += 1 }
            guard k - start <= 9, k < count, chars[k] == "." || chars[k] == ")" else { return nil }
            kind = .ordered
            k += 1
        } else {
            return nil
        }
        guard k < count, isSpaceOrTab(chars[k]) else { return nil }
        while k < count && isSpaceOrTab(chars[k]) { k += 1 }
        if kind == .bullet, k + 2 < count, chars[k] == "[", chars[k + 2] == "]",
           chars[k + 1] == " " || chars[k + 1] == "x" || chars[k + 1] == "X",
           k + 3 == count || isSpaceOrTab(chars[k + 3]) {
            kind = .task
            k += 3
            while k < count && isSpaceOrTab(chars[k]) { k += 1 }
        }
        return (kind, k)
    }

    static func blockStyle(ofLine line: String) -> VisualMarkdownBlockStyle {
        VisualMarkdownBlockStyle(kind: classify(line).kind)
    }

    static func canonicalPrefix(for kind: VisualMarkdownBlockKind) -> String {
        if let level = kind.headingLevel {
            return String(repeating: "#", count: level) + " "
        }
        switch kind {
        case .quote: return "> "
        case .bullet: return "- "
        case .ordered: return "1. "
        case .task: return "- [ ] "
        default: return ""
        }
    }

    static func isCheckedTask(prefix: String) -> Bool {
        prefix.contains("[x]") || prefix.contains("[X]")
    }

    /// The prefix for the list item that follows one with `prefix` (numbers count up, tasks start unchecked).
    static func nextListPrefix(after prefix: String) -> String {
        let chars: [Character] = Array(prefix)
        var i = 0
        while i < chars.count && isSpaceOrTab(chars[i]) { i += 1 }
        var j = i
        while j < chars.count && isASCIIDigit(chars[j]) { j += 1 }
        if j > i, let number = Int(String(chars[i..<j])) {
            return String(chars[0..<i]) + String(number + 1) + String(chars[j...])
        }
        if prefix.contains("[x]") { return prefix.replacingOccurrences(of: "[x]", with: "[ ]") }
        if prefix.contains("[X]") { return prefix.replacingOccurrences(of: "[X]", with: "[ ]") }
        return prefix
    }

    /// Checks or unchecks a task list line; other lines are returned unchanged.
    static func toggleTaskLine(_ line: String) -> String {
        let info = classify(line)
        guard info.kind == .task else { return line }
        let newPrefix: String
        if info.prefix.contains("[ ]") {
            newPrefix = info.prefix.replacingOccurrences(of: "[ ]", with: "[x]")
        } else {
            newPrefix = info.prefix.replacingOccurrences(of: "[x]", with: "[ ]")
                .replacingOccurrences(of: "[X]", with: "[ ]")
        }
        return newPrefix + info.content
    }

    /// Escapes the start of a body line that would otherwise be read as a heading, list, quote, fence or rule.
    static func escapeBlockStart(_ line: String) -> String {
        let info = classify(line)
        let chars: [Character] = Array(line)
        var i = 0
        while i < chars.count && isSpaceOrTab(chars[i]) { i += 1 }
        guard i < chars.count else { return line }
        switch info.kind {
        case .body, .code, .fenceClose:
            return line
        case .raw:
            if !isThematicBreak(chars, from: i) { return line }
        default:
            break
        }
        if info.kind == .ordered {
            var j = i
            while j < chars.count && isASCIIDigit(chars[j]) { j += 1 }
            return String(chars[0..<j]) + "\\" + String(chars[j...])
        }
        return String(chars[0..<i]) + "\\" + String(chars[i...])
    }

    /// Applies a paragraph style to Markdown lines: existing block syntax is removed first (fence lines are
    /// dropped, code lines kept verbatim), then the new syntax is added. Blank lines stay blank unless the
    /// style is applied to a single line.
    static func applyBlockStyle(_ style: VisualMarkdownBlockStyle, to lines: [String]) -> [String] {
        var stripped: [String] = []
        var fence: Fence? = nil
        var fenceLines = 0
        for line in lines {
            let info = classify(line, openFence: &fence)
            switch info.kind {
            case .fenceOpen, .fenceClose:
                fenceLines += 1
            case .code:
                stripped.append(line)
            default:
                stripped.append(info.content)
            }
        }

        switch style {
        case .codeBlock:
            if lines.count >= 2, fenceLines == 2,
               classify(lines[0]).kind == .fenceOpen,
               let last = lines.last, isFenceLine(last) {
                return lines
            }
            return ["```"] + stripped + ["```"]
        case .body:
            return stripped
        default:
            let applyToBlank = lines.count == 1
            var number = 1
            var result: [String] = []
            for content in stripped {
                if content.trimmingCharacters(in: .whitespaces).isEmpty && !applyToBlank {
                    result.append(content)
                    continue
                }
                let prefix: String
                switch style {
                case .heading(let level):
                    prefix = String(repeating: "#", count: min(max(level, 1), 6)) + " "
                case .quote:
                    prefix = "> "
                case .bullet:
                    prefix = "- "
                case .task:
                    prefix = "- [ ] "
                case .ordered:
                    prefix = "\(number). "
                    number += 1
                default:
                    prefix = ""
                }
                result.append(prefix + content)
            }
            return result
        }
    }

    /// True when every non-blank line already has `style` (used to toggle lists off).
    static func allLines(_ lines: [String], haveStyle style: VisualMarkdownBlockStyle) -> Bool {
        let nonBlank = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return !nonBlank.isEmpty && nonBlank.allSatisfy { blockStyle(ofLine: $0) == style }
    }

    static func isFenceLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    // MARK: Inline parsing

    /// Splits inline Markdown into styled spans (emphasis, strikethrough, code, links, `<u>`; images, inline
    /// HTML, autolinks and footnote references become literal spans).
    static func parseInline(_ text: String) -> [Span] {
        let chars: [Character] = Array(text)
        var spans: [Span] = []
        parseInline(chars, start: 0, end: chars.count, style: InlineStyle(), into: &spans)
        return spans
    }

    private static func append(_ text: String, _ style: InlineStyle, to spans: inout [Span]) {
        guard !text.isEmpty else { return }
        if let last = spans.last, last.style == style {
            spans[spans.count - 1].text += text
        } else {
            spans.append(Span(text, style))
        }
    }

    private static func parseInline(_ c: [Character], start: Int, end: Int, style: InlineStyle, into spans: inout [Span]) {
        var i = start
        var plain = ""
        while i < end {
            let ch = c[i]

            if ch == "\\" && i + 1 < end && isASCIIPunctuation(c[i + 1]) {
                plain.append(c[i + 1])
                i += 2
                continue
            }

            if ch == "`" {
                let n = runLength(c, at: i, end: end)
                if let close = findBacktickRun(c, from: i + n, end: end, length: n) {
                    append(plain, style, to: &spans)
                    plain = ""
                    var code = String(c[(i + n)..<close])
                    if code.count >= 2 && code.hasPrefix(" ") && code.hasSuffix(" ") && code.contains(where: { $0 != " " }) {
                        code = String(code.dropFirst().dropLast())
                    }
                    var codeStyle = style
                    codeStyle.code = true
                    append(code, codeStyle, to: &spans)
                    i = close + n
                    continue
                }
                plain += String(repeating: "`", count: n)
                i += n
                continue
            }

            if ch == "!" && i + 1 < end && c[i + 1] == "[", let link = parseLink(c, at: i + 1, end: end) {
                append(plain, style, to: &spans)
                plain = ""
                var literalStyle = style
                literalStyle.literal = true
                append(String(c[i..<link.end]), literalStyle, to: &spans)
                i = link.end
                continue
            }

            if ch == "[" {
                if i + 1 < end && c[i + 1] == "^", let close = find(sequence: "]", in: c, from: i + 2, end: end) {
                    append(plain, style, to: &spans)
                    plain = ""
                    var literalStyle = style
                    literalStyle.literal = true
                    append(String(c[i...close]), literalStyle, to: &spans)
                    i = close + 1
                    continue
                }
                if let link = parseLink(c, at: i, end: end) {
                    append(plain, style, to: &spans)
                    plain = ""
                    if link.textStart == link.textEnd {
                        var literalStyle = style
                        literalStyle.literal = true
                        append(String(c[i..<link.end]), literalStyle, to: &spans)
                    } else {
                        var linkStyle = style
                        linkStyle.link = link.destination
                        parseInline(c, start: link.textStart, end: link.textEnd, style: linkStyle, into: &spans)
                    }
                    i = link.end
                    continue
                }
            }

            if ch == "<" {
                if hasSequence("<u>", in: c, at: i, end: end),
                   let close = find(sequence: "</u>", in: c, from: i + 3, end: end) {
                    append(plain, style, to: &spans)
                    plain = ""
                    var underlineStyle = style
                    underlineStyle.underline = true
                    parseInline(c, start: i + 3, end: close, style: underlineStyle, into: &spans)
                    i = close + 4
                    continue
                }
                if let tagEnd = angleSpanEnd(c, at: i, end: end) {
                    append(plain, style, to: &spans)
                    plain = ""
                    var literalStyle = style
                    literalStyle.literal = true
                    append(String(c[i..<tagEnd]), literalStyle, to: &spans)
                    i = tagEnd
                    continue
                }
            }

            if ch == "~" && i + 1 < end && c[i + 1] == "~",
               let close = find(sequence: "~~", in: c, from: i + 2, end: end), close > i + 2 {
                append(plain, style, to: &spans)
                plain = ""
                var strikeStyle = style
                strikeStyle.strikethrough = true
                parseInline(c, start: i + 2, end: close, style: strikeStyle, into: &spans)
                i = close + 2
                continue
            }

            if ch == "*" || ch == "_" {
                let n = runLength(c, at: i, end: end)
                if let emphasis = parseEmphasis(c, at: i, end: end) {
                    append(plain, style, to: &spans)
                    plain = ""
                    var emphasisStyle = style
                    if emphasis.bold { emphasisStyle.bold = true }
                    if emphasis.italic { emphasisStyle.italic = true }
                    parseInline(c, start: emphasis.innerStart, end: emphasis.innerEnd, style: emphasisStyle, into: &spans)
                    i = emphasis.end
                    continue
                }
                plain += String(repeating: String(ch), count: n)
                i += n
                continue
            }

            plain.append(ch)
            i += 1
        }
        append(plain, style, to: &spans)
    }

    private static func runLength(_ c: [Character], at start: Int, end: Int) -> Int {
        let ch = c[start]
        var k = start
        while k < end && c[k] == ch { k += 1 }
        return k - start
    }

    private static func findBacktickRun(_ c: [Character], from start: Int, end: Int, length: Int) -> Int? {
        var k = start
        while k < end {
            if c[k] == "`" {
                let n = runLength(c, at: k, end: end)
                if n == length { return k }
                k += n
            } else {
                k += 1
            }
        }
        return nil
    }

    private static func find(sequence: String, in c: [Character], from start: Int, end: Int) -> Int? {
        let s: [Character] = Array(sequence)
        guard !s.isEmpty else { return nil }
        var k = start
        while k + s.count <= end {
            if hasSequence(sequence, in: c, at: k, end: end) { return k }
            k += 1
        }
        return nil
    }

    private static func hasSequence(_ sequence: String, in c: [Character], at start: Int, end: Int) -> Bool {
        let s: [Character] = Array(sequence)
        guard start >= 0, start + s.count <= end else { return false }
        for m in 0..<s.count where c[start + m] != s[m] {
            return false
        }
        return true
    }

    private static func angleSpanEnd(_ c: [Character], at start: Int, end: Int) -> Int? {
        guard start + 1 < end else { return nil }
        let next = c[start + 1]
        guard next.isLetter || next == "/" || next == "!" else { return nil }
        var k = start + 1
        while k < end {
            if c[k] == ">" { return k + 1 }
            if c[k] == "<" { return nil }
            k += 1
        }
        return nil
    }

    private static func parseLink(_ c: [Character], at start: Int, end: Int) -> (textStart: Int, textEnd: Int, destination: String, end: Int)? {
        guard start < end, c[start] == "[" else { return nil }
        var depth = 0
        var j = start
        var close = -1
        while j < end {
            let ch = c[j]
            if ch == "\\" {
                j += 2
                continue
            }
            if ch == "`" {
                let n = runLength(c, at: j, end: end)
                if let codeClose = findBacktickRun(c, from: j + n, end: end, length: n) {
                    j = codeClose + n
                } else {
                    j += n
                }
                continue
            }
            if ch == "[" {
                depth += 1
            } else if ch == "]" {
                depth -= 1
                if depth == 0 {
                    close = j
                    break
                }
            }
            j += 1
        }
        guard close >= 0, close + 1 < end, c[close + 1] == "(" else { return nil }
        var k = close + 2
        var parens = 1
        while k < end {
            let ch = c[k]
            if ch == "\\" {
                k += 2
                continue
            }
            if ch == "(" {
                parens += 1
            } else if ch == ")" {
                parens -= 1
                if parens == 0 { break }
            }
            k += 1
        }
        guard k < end, parens == 0 else { return nil }
        return (start + 1, close, String(c[(close + 2)..<k]), k + 1)
    }

    private static func parseEmphasis(_ c: [Character], at start: Int, end: Int) -> (bold: Bool, italic: Bool, innerStart: Int, innerEnd: Int, end: Int)? {
        let delimiter = c[start]
        let n = runLength(c, at: start, end: end)
        guard n <= 3 else { return nil }
        let after = start + n
        guard after < end, !c[after].isWhitespace else { return nil }
        if delimiter == "_" && start > 0 && isWordCharacter(c[start - 1]) { return nil }
        let attempts: [Int] = n == 3 ? [3, 2, 1] : [n]
        for want in attempts {
            let innerStart = start + want
            guard let closer = findCloser(c, delimiter: delimiter, want: want, from: innerStart, end: end) else { continue }
            let innerEnd = closer.position + closer.length - want
            guard innerEnd > innerStart else { continue }
            return (want >= 2, want == 1 || want == 3, innerStart, innerEnd, closer.position + closer.length)
        }
        return nil
    }

    private static func findCloser(_ c: [Character], delimiter: Character, want: Int, from start: Int, end: Int) -> (position: Int, length: Int)? {
        var j = start
        while j < end {
            let ch = c[j]
            if ch == "\\" {
                j += 2
                continue
            }
            if ch == "`" {
                let n = runLength(c, at: j, end: end)
                if let close = findBacktickRun(c, from: j + n, end: end, length: n) {
                    j = close + n
                } else {
                    j += n
                }
                continue
            }
            if ch == delimiter {
                let m = runLength(c, at: j, end: end)
                let previousIsText = j > 0 && !c[j - 1].isWhitespace
                let nextIndex = j + m
                let nextIsBoundary = delimiter != "_" || nextIndex >= c.count || !isWordCharacter(c[nextIndex])
                if previousIsText && nextIsBoundary && (m == want || (m >= 3 && m >= want)) {
                    return (j, m)
                }
                j += m
                continue
            }
            j += 1
        }
        return nil
    }

    // MARK: Inline serialization

    static func mergeSpans(_ spans: [Span]) -> [Span] {
        var result: [Span] = []
        for span in spans where !span.text.isEmpty {
            if let last = result.last, last.style == span.style {
                result[result.count - 1].text += span.text
            } else {
                result.append(span)
            }
        }
        return result
    }

    private static func markers(for style: InlineStyle) -> [Marker] {
        var result: [Marker] = []
        if style.underline { result.append(.underline) }
        if style.strikethrough { result.append(.strikethrough) }
        if style.bold { result.append(.bold) }
        if style.italic { result.append(.italic) }
        if let link = style.link { result.append(.link(link)) }
        return result
    }

    private static func opening(_ marker: Marker) -> String {
        switch marker {
        case .underline: return "<u>"
        case .strikethrough: return "~~"
        case .bold: return "**"
        case .italic: return "*"
        case .link: return "["
        }
    }

    private static func closing(_ marker: Marker) -> String {
        switch marker {
        case .underline: return "</u>"
        case .strikethrough: return "~~"
        case .bold: return "**"
        case .italic: return "*"
        case .link(let destination): return "](\(destination))"
        }
    }

    /// Writes styled spans as inline Markdown. Plain text is escaped where it would otherwise turn into markup.
    static func serializeInline(_ input: [Span]) -> String {
        let spans = mergeSpans(input)
        var allChars: [Character] = []
        for span in spans { allChars.append(contentsOf: Array(span.text)) }

        var out = ""
        var open: [Marker] = []
        var pendingWhitespace = ""
        var offset = 0
        for span in spans {
            let chars: [Character] = Array(span.text)
            let start = offset
            offset += chars.count
            let style = span.style
            let isBlank = chars.allSatisfy { isSpaceOrTab($0) }
            if isBlank && !style.code {
                pendingWhitespace += span.text
                continue
            }
            var lead = 0
            var trail = chars.count
            if !style.code {
                while lead < chars.count && isSpaceOrTab(chars[lead]) { lead += 1 }
                while trail > lead && isSpaceOrTab(chars[trail - 1]) { trail -= 1 }
            }

            let target = markers(for: style)
            var common = 0
            while common < open.count && common < target.count && open[common] == target[common] { common += 1 }
            while open.count > common {
                let marker = open.removeLast()
                out += closing(marker)
            }
            out += pendingWhitespace
            pendingWhitespace = ""
            out += String(chars[0..<lead])
            var k = common
            while k < target.count {
                out += opening(target[k])
                open.append(target[k])
                k += 1
            }

            let core = String(chars[lead..<trail])
            if style.code {
                out += codeSpan(core)
            } else if style.literal {
                out += core
            } else {
                out += escape(allChars, from: start + lead, to: start + trail, inLink: style.link != nil)
            }
            pendingWhitespace = String(chars[trail..<chars.count])
        }
        while let marker = open.popLast() {
            out += closing(marker)
        }
        out += pendingWhitespace
        return out
    }

    private static func codeSpan(_ text: String) -> String {
        var longest = 0
        var current = 0
        for ch in text {
            if ch == "`" {
                current += 1
                longest = max(longest, current)
            } else {
                current = 0
            }
        }
        let fence = String(repeating: "`", count: longest + 1)
        let needsPadding = text.hasPrefix("`") || text.hasSuffix("`")
            || (text.hasPrefix(" ") && text.hasSuffix(" ") && text.contains(where: { $0 != " " }))
        return needsPadding ? fence + " " + text + " " + fence : fence + text + fence
    }

    private static func escape(_ all: [Character], from start: Int, to end: Int, inLink: Bool) -> String {
        var out = ""
        var k = start
        while k < end {
            let ch = all[k]
            let previous: Character? = k > 0 ? all[k - 1] : nil
            let next: Character? = k + 1 < all.count ? all[k + 1] : nil
            switch ch {
            case "\\":
                if let next = next, isASCIIPunctuation(next) {
                    out += "\\\\"
                } else {
                    out += "\\"
                }
            case "*", "`":
                out += "\\" + String(ch)
            case "_":
                let previousIsWord = previous.map { isWordCharacter($0) } ?? false
                let nextIsWord = next.map { isWordCharacter($0) } ?? false
                out += (previousIsWord && nextIsWord) ? "_" : "\\_"
            case "~":
                out += (previous == "~" || next == "~") ? "\\~" : "~"
            case "<":
                if let next = next, next.isLetter || next == "/" || next == "!" {
                    out += "\\<"
                } else {
                    out += "<"
                }
            case "[", "]":
                out += inLink ? "\\" + String(ch) : String(ch)
            default:
                out.append(ch)
            }
            k += 1
        }
        return out
    }

    // MARK: Attributes

    static func kind(of attributes: [NSAttributedString.Key: Any]) -> VisualMarkdownBlockKind {
        if let raw = attributes[.vmeBlock] as? String, let kind = VisualMarkdownBlockKind(rawValue: raw) {
            return kind
        }
        return .body
    }

    private static func flag(_ attributes: [NSAttributedString.Key: Any], _ key: NSAttributedString.Key) -> Bool {
        (attributes[key] as? Bool) ?? false
    }

    private static func intValue(_ value: Any?) -> Int {
        if let number = value as? Int { return number }
        if let number = value as? NSNumber { return number.intValue }
        return 0
    }

    /// Reads the inline style of a run (flags set by the editor, or font traits from pasted rich text).
    static func inlineStyle(from attributes: [NSAttributedString.Key: Any], kind: VisualMarkdownBlockKind) -> InlineStyle {
        var style = InlineStyle()
        var traits: NSFontDescriptor.SymbolicTraits = []
        if let font = attributes[.font] as? NSFont {
            traits = font.fontDescriptor.symbolicTraits
        }
        style.bold = flag(attributes, .vmeBold) || (!kind.isHeading && traits.contains(.bold))
        style.italic = flag(attributes, .vmeItalic) || traits.contains(.italic)
        style.code = flag(attributes, .vmeCode) || traits.contains(.monoSpace)
        style.strikethrough = intValue(attributes[.strikethroughStyle]) != 0
        style.underline = intValue(attributes[.underlineStyle]) != 0
        if let target = attributes[.vmeLinkTarget] as? String {
            style.link = target
        } else if let url = attributes[.link] as? URL {
            style.link = url.absoluteString
        } else if let string = attributes[.link] as? String {
            style.link = string
        }
        style.literal = flag(attributes, .vmeLiteral)
        return style
    }

    static func linkValue(_ target: String) -> Any {
        var address = target.trimmingCharacters(in: .whitespaces)
        if address.hasPrefix("<"), let close = address.firstIndex(of: ">") {
            address = String(address[address.index(after: address.startIndex)..<close])
        } else if let space = address.firstIndex(of: " ") {
            address = String(address[..<space])
        }
        if !address.isEmpty, let url = URL(string: address) {
            return url
        }
        return address.isEmpty ? target : address
    }

    /// Font, colors and semantic flags for characters with `style` in a paragraph of `kind`.
    static func characterAttributes(_ style: InlineStyle, kind: VisualMarkdownBlockKind, theme: VisualMarkdownTheme) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [:]
        var font = theme.font(for: kind)
        var color = theme.color(for: kind)
        if kind.isVerbatim {
            attributes[.font] = font
            attributes[.foregroundColor] = color
            if kind != .raw {
                attributes[.backgroundColor] = theme.codeBackgroundColor
            }
            return attributes
        }
        let manager = NSFontManager.shared
        if style.code {
            font = NSFont.monospacedSystemFont(ofSize: max(8, (font.pointSize * 0.92).rounded()), weight: .regular)
            attributes[.backgroundColor] = theme.codeBackgroundColor
            attributes[.vmeCode] = true
        }
        if style.bold {
            if !kind.isHeading {
                font = manager.convert(font, toHaveTrait: .boldFontMask)
            }
            attributes[.vmeBold] = true
        }
        if style.italic {
            font = manager.convert(font, toHaveTrait: .italicFontMask)
            attributes[.vmeItalic] = true
        }
        if style.strikethrough {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if style.underline {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link = style.link {
            attributes[.vmeLinkTarget] = link
            attributes[.link] = linkValue(link)
            color = theme.linkColor
        }
        if style.literal {
            attributes[.vmeLiteral] = true
            if style.link == nil {
                color = theme.secondaryTextColor
            }
        }
        attributes[.font] = font
        attributes[.foregroundColor] = color
        return attributes
    }

    private static func indentWidth(of prefix: String) -> Int {
        var width = 0
        for ch in prefix {
            if ch == " " {
                width += 1
            } else if ch == "\t" {
                width += 4
            } else {
                break
            }
        }
        return width
    }

    static func paragraphStyle(kind: VisualMarkdownBlockKind, prefix: String, theme: VisualMarkdownTheme) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let size = theme.fontSize
        style.lineSpacing = (size * 0.15).rounded()
        style.paragraphSpacing = (size * 0.25).rounded()
        if kind.isHeading {
            style.paragraphSpacingBefore = (size * 0.5).rounded()
        }
        switch kind {
        case .quote:
            let depth = max(1, prefix.filter { $0 == ">" }.count)
            let indent = CGFloat(depth) * 16
            style.firstLineHeadIndent = indent
            style.headIndent = indent
        case .bullet, .ordered, .task:
            let depth = min(indentWidth(of: prefix) / 2, 8)
            let base = CGFloat(depth) * 20
            let markerWidth: CGFloat = kind == .ordered ? 28 : 22
            style.firstLineHeadIndent = base
            style.headIndent = base + markerWidth
            style.tabStops = [NSTextTab(textAlignment: .left, location: base + markerWidth)]
            style.defaultTabInterval = 28
        case .code, .fenceOpen, .fenceClose:
            style.lineSpacing = 0
            style.paragraphSpacing = 0
            style.firstLineHeadIndent = 8
            style.headIndent = 8
        case .raw:
            style.paragraphSpacing = 0
        default:
            break
        }
        return style
    }

    static func paragraphAttributes(kind: VisualMarkdownBlockKind, prefix: String?, theme: VisualMarkdownTheme) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .paragraphStyle: paragraphStyle(kind: kind, prefix: prefix ?? canonicalPrefix(for: kind), theme: theme),
            .vmeBlock: kind.rawValue
        ]
        if let prefix = prefix {
            attributes[.vmePrefix] = prefix
        }
        return attributes
    }

    static func merge(_ base: [NSAttributedString.Key: Any], _ overrides: [NSAttributedString.Key: Any]) -> [NSAttributedString.Key: Any] {
        base.merging(overrides) { _, new in new }
    }

    /// Typing attributes for an (empty) paragraph of `kind`.
    static func typingAttributes(kind: VisualMarkdownBlockKind, prefix: String?, theme: VisualMarkdownTheme) -> [NSAttributedString.Key: Any] {
        merge(characterAttributes(InlineStyle(), kind: kind, theme: theme),
              paragraphAttributes(kind: kind, prefix: prefix, theme: theme))
    }

    static func typingAttributes(forLine line: String, theme: VisualMarkdownTheme) -> [NSAttributedString.Key: Any] {
        let info = classify(line)
        return typingAttributes(kind: info.kind, prefix: info.prefix, theme: theme)
    }

    static func markerText(kind: VisualMarkdownBlockKind, prefix: String) -> String {
        switch kind {
        case .bullet:
            let glyphs: [String] = ["•", "◦", "▪"]
            return glyphs[(indentWidth(of: prefix) / 2) % 3] + "\t"
        case .ordered:
            let trimmed = prefix.trimmingCharacters(in: .whitespaces)
            return (trimmed.isEmpty ? "1." : trimmed) + "\t"
        case .task:
            return (isCheckedTask(prefix: prefix) ? "☑" : "☐") + "\t"
        default:
            return ""
        }
    }

    // MARK: Rendering (Markdown -> attributed)

    /// One paragraph without its trailing newline.
    static func renderParagraph(_ line: Line, theme: VisualMarkdownTheme) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        let paragraph = paragraphAttributes(kind: line.kind, prefix: line.prefix, theme: theme)
        if line.kind.isVerbatim {
            let attributes = merge(characterAttributes(InlineStyle(), kind: line.kind, theme: theme), paragraph)
            result.append(NSAttributedString(string: line.content, attributes: attributes))
            return result
        }
        if line.kind.isList {
            var markerAttributes = merge(characterAttributes(InlineStyle(), kind: line.kind, theme: theme), paragraph)
            markerAttributes[.vmeMarker] = true
            result.append(NSAttributedString(string: markerText(kind: line.kind, prefix: line.prefix), attributes: markerAttributes))
        }
        let checkedTask = line.kind == .task && isCheckedTask(prefix: line.prefix)
        for span in parseInline(line.content) {
            var attributes = merge(characterAttributes(span.style, kind: line.kind, theme: theme), paragraph)
            if checkedTask && span.style.link == nil {
                attributes[.foregroundColor] = theme.secondaryTextColor
            }
            result.append(NSAttributedString(string: span.text, attributes: attributes))
        }
        return result
    }

    /// Renders lines, each terminated by a newline that carries its paragraph's attributes.
    static func renderLines(_ lines: [String], theme: VisualMarkdownTheme) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        var fence: Fence? = nil
        for line in lines {
            let info = classify(line, openFence: &fence)
            let paragraph = renderParagraph(info, theme: theme)
            let contentLength = paragraph.length
            let newlineAttributes = merge(characterAttributes(InlineStyle(), kind: info.kind, theme: theme),
                                          paragraphAttributes(kind: info.kind, prefix: info.prefix, theme: theme))
            paragraph.append(NSAttributedString(string: "\n", attributes: newlineAttributes))
            let canonical = markdownLine(paragraph, content: NSRange(location: 0, length: contentLength),
                                         hasNewline: true, useSourceCache: false)
            paragraph.addAttributes([.vmeSource: line, .vmeCanonical: canonical],
                                    range: NSRange(location: 0, length: paragraph.length))
            result.append(paragraph)
        }
        return result
    }

    static func render(markdown: String, theme: VisualMarkdownTheme) -> NSMutableAttributedString {
        let result = renderLines(markdown.components(separatedBy: "\n"), theme: theme)
        if result.length > 0 {
            result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1))
        }
        return result
    }

    // MARK: Serialization (attributed -> Markdown)

    static func markdown(from attributed: NSAttributedString) -> String {
        let ns = attributed.string as NSString
        let length = ns.length
        var lines: [String] = []
        var location = 0
        while true {
            let newline = ns.range(of: "\n", options: [.literal], range: NSRange(location: location, length: length - location))
            if newline.location == NSNotFound {
                lines.append(markdownLine(attributed, content: NSRange(location: location, length: length - location),
                                          hasNewline: false, useSourceCache: true))
                break
            }
            lines.append(markdownLine(attributed, content: NSRange(location: location, length: newline.location - location),
                                      hasNewline: true, useSourceCache: true))
            location = newline.location + 1
        }
        return lines.joined(separator: "\n")
    }

    /// Markdown for one paragraph. With `useSourceCache`, an unchanged paragraph returns its source line verbatim.
    static func markdownLine(_ attributed: NSAttributedString, content: NSRange, hasNewline: Bool, useSourceCache: Bool) -> String {
        guard content.length > 0 || hasNewline else { return "" }
        let attributes = attributed.attributes(at: content.location, effectiveRange: nil)
        let blockKind = VisualMarkdownCodec.kind(of: attributes)
        let generated = generatedLine(attributed, content: content, kind: blockKind,
                                      storedPrefix: attributes[.vmePrefix] as? String)
        if useSourceCache,
           let source = attributes[.vmeSource] as? String,
           let canonical = attributes[.vmeCanonical] as? String,
           generated == canonical {
            if content.length == 0 { return source }
            let lastSource = attributed.attribute(.vmeSource, at: NSMaxRange(content) - 1, effectiveRange: nil) as? String
            if lastSource == source { return source }
        }
        return generated
    }

    private static func generatedLine(_ attributed: NSAttributedString, content: NSRange, kind: VisualMarkdownBlockKind, storedPrefix: String?) -> String {
        if kind.isVerbatim {
            let ns = attributed.string as NSString
            var text = ""
            attributed.enumerateAttribute(.vmeMarker, in: content, options: []) { value, range, _ in
                if value == nil {
                    text += ns.substring(with: range)
                }
            }
            return text.replacingOccurrences(of: "\u{2028}", with: " ").replacingOccurrences(of: "\u{FFFC}", with: "")
        }
        let prefix = validPrefix(storedPrefix, for: kind)
        var line = prefix + serializeInline(spans(in: attributed, range: content, kind: kind))
        if kind == .body {
            line = escapeBlockStart(line)
        }
        return line
    }

    private static func validPrefix(_ stored: String?, for kind: VisualMarkdownBlockKind) -> String {
        if let stored = stored, classify(stored + "x").kind == kind {
            return stored
        }
        return canonicalPrefix(for: kind)
    }

    /// Styled spans of a paragraph's content (list markers skipped).
    static func spans(in attributed: NSAttributedString, range: NSRange, kind: VisualMarkdownBlockKind) -> [Span] {
        var result: [Span] = []
        let ns = attributed.string as NSString
        attributed.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
            if attributes[.vmeMarker] != nil { return }
            let text = ns.substring(with: subrange)
                .replacingOccurrences(of: "\u{FFFC}", with: "")
                .replacingOccurrences(of: "\u{2028}", with: " ")
            guard !text.isEmpty else { return }
            // Text that came from a heading keeps ignoring its heading font's bold trait after a merge.
            let runKind = VisualMarkdownCodec.kind(of: attributes)
            let styleKind: VisualMarkdownBlockKind = runKind.isHeading ? runKind : kind
            result.append(Span(text, inlineStyle(from: attributes, kind: styleKind)))
        }
        return result
    }

    // MARK: Paragraph ranges

    /// The paragraphs (separated by "\n" only) touched by `selection`, including the last one's newline.
    static func paragraphRange(in ns: NSString, for selection: NSRange) -> NSRange {
        let length = ns.length
        let startLocation = min(selection.location, length)
        let endLocation = min(NSMaxRange(selection), length)
        var start = startLocation
        if start > 0 {
            let previous = ns.range(of: "\n", options: [.backwards, .literal], range: NSRange(location: 0, length: start))
            start = previous.location == NSNotFound ? 0 : previous.location + 1
        }
        let probe = selection.length > 0 ? max(startLocation, endLocation - 1) : startLocation
        let next = ns.range(of: "\n", options: [.literal], range: NSRange(location: probe, length: length - probe))
        let end = next.location == NSNotFound ? length : next.location + 1
        return NSRange(location: start, length: end - start)
    }
}

// MARK: - Controller (toolbar -> text view)

/// Connects the toolbar to the text view and publishes the paragraph style at the caret.
final class VisualMarkdownController: ObservableObject {
    weak var textView: VisualMarkdownTextView?
    @Published var currentBlockStyle: VisualMarkdownBlockStyle = .body

    func perform(_ action: (VisualMarkdownTextView) -> Void) {
        guard let textView = textView else { return }
        if let window = textView.window, window.firstResponder !== textView {
            window.makeFirstResponder(textView)
        }
        action(textView)
    }
}

// MARK: - Toolbar

struct VisualMarkdownToolbar: View {
    @ObservedObject var controller: VisualMarkdownController
    var theme: VisualMarkdownTheme

    var body: some View {
        HStack(spacing: 2) {
            Group {
                Menu {
                    styleButton("Body", .body)
                    Divider()
                    ForEach(1..<7, id: \.self) { level in
                        styleButton("Heading \(level)", .heading(level))
                    }
                    Divider()
                    styleButton("Quote", .quote)
                    styleButton("Code Block", .codeBlock)
                } label: {
                    Text(controller.currentBlockStyle.title)
                }
                .menuStyle(.borderlessButton)
                .frame(width: 120)
                .help("Paragraph Style")

                separator
                toolButton("bold", "Bold (⌘B)") { $0.toggleInline(.bold) }
                toolButton("italic", "Italic (⌘I)") { $0.toggleInline(.italic) }
                toolButton("underline", "Underline (⌘U)") { $0.toggleInline(.underline) }
                toolButton("strikethrough", "Strikethrough") { $0.toggleInline(.strikethrough) }
                toolButton("chevron.left.forwardslash.chevron.right", "Inline Code") { $0.toggleInline(.code) }
            }
            Group {
                separator
                toolButton("link", "Link (⌘K)") { $0.promptForLink() }
                separator
                toolButton("list.bullet", "Bulleted List") { $0.applyBlockStyle(.bullet) }
                toolButton("list.number", "Numbered List") { $0.applyBlockStyle(.ordered) }
                toolButton("checklist", "Task List") { $0.applyBlockStyle(.task) }
                separator
                toolButton("eraser", "Clear Formatting") { $0.clearFormatting() }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(nsColor: theme.toolbarBackgroundColor))
    }

    private var separator: some View {
        Divider()
            .frame(height: 16)
            .padding(.horizontal, 4)
    }

    private func styleButton(_ title: String, _ style: VisualMarkdownBlockStyle) -> some View {
        Button(title) {
            controller.perform { $0.applyBlockStyle(style) }
        }
    }

    private func toolButton(_ symbol: String, _ help: String, action: @escaping (VisualMarkdownTextView) -> Void) -> some View {
        Button {
            controller.perform(action)
        } label: {
            Image(systemName: symbol)
                .frame(width: 22, height: 18)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

// MARK: - Text view

/// NSTextView that edits the visual Markdown model: formatting commands, list continuation, task checkboxes,
/// Markdown-aware copy and paste.
final class VisualMarkdownTextView: NSTextView {
    static let markdownPasteboardType = NSPasteboard.PasteboardType("com.u-editor.visual-markdown")

    var theme = VisualMarkdownTheme()
    /// A TextKit 1 text view does not own the storage it was created with; this keeps it alive.
    var retainedTextStorage: NSTextStorage?

    private struct StyledRun {
        var range: NSRange
        var style: VisualMarkdownCodec.InlineStyle
        var kind: VisualMarkdownBlockKind
    }

    // Never let list-marker or literal flags leak into typed text.
    override var typingAttributes: [NSAttributedString.Key: Any] {
        get { return super.typingAttributes }
        set {
            var cleaned = newValue
            cleaned.removeValue(forKey: .vmeMarker)
            cleaned.removeValue(forKey: .vmeLiteral)
            super.typingAttributes = cleaned
        }
    }

    func applyThemeColors() {
        let appearanceName: NSAppearance.Name = theme.isDark ? .darkAqua : .aqua
        appearance = NSAppearance(named: appearanceName)
        backgroundColor = theme.backgroundColor
        drawsBackground = true
        insertionPointColor = theme.textColor
        linkTextAttributes = [
            .foregroundColor: theme.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        if let scrollView = enclosingScrollView {
            scrollView.appearance = NSAppearance(named: appearanceName)
            scrollView.backgroundColor = theme.backgroundColor
            scrollView.drawsBackground = true
        }
    }

    // MARK: Keyboard

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let window = window, window.firstResponder === self {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.command) && !flags.contains(.shift) && !flags.contains(.option) && !flags.contains(.control),
               let key = event.charactersIgnoringModifiers?.lowercased() {
                switch key {
                case "b":
                    toggleInline(.bold)
                    return true
                case "i":
                    toggleInline(.italic)
                    return true
                case "u":
                    toggleInline(.underline)
                    return true
                case "k":
                    promptForLink()
                    return true
                default:
                    break
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func insertNewline(_ sender: Any?) {
        guard let storage = textStorage else {
            super.insertNewline(sender)
            return
        }
        let selection = selectedRange()
        let ns = storage.string as NSString
        let paragraph = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: selection.location, length: 0))
        let endsWithNewline = paragraph.length > 0 && ns.character(at: NSMaxRange(paragraph) - 1) == 10
        let contentEnd = NSMaxRange(paragraph) - (endsWithNewline ? 1 : 0)
        let kind = kindOfParagraph(containing: selection.location)
        let atEnd = selection.length == 0 && selection.location == contentEnd

        if kind.isList {
            let content = NSRange(location: paragraph.location, length: contentEnd - paragraph.location)
            if selection.length == 0 && listContentIsEmpty(content) {
                applyBlockStyle(.body)
            } else {
                continueList(kind: kind, paragraphStart: paragraph.location, selection: selection)
            }
            return
        }
        if kind == .quote && selection.length == 0 && contentEnd == paragraph.location {
            retagParagraph(containing: selection.location, as: .body)
            return
        }

        super.insertNewline(sender)
        let caret = selectedRange().location
        if kind.isHeading && atEnd {
            retagParagraph(containing: caret, as: .body)
        } else if kind == .fenceOpen && atEnd {
            retagParagraph(containing: caret, as: .code)
        } else if kind == .fenceClose && atEnd {
            retagParagraph(containing: caret, as: .body)
        }
    }

    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, selection.location > 0, let storage = textStorage, selection.location <= storage.length {
            if storage.attribute(.vmeMarker, at: selection.location - 1, effectiveRange: nil) != nil {
                // Backspace right after a list marker ends the list item.
                applyBlockStyle(.body)
                return
            }
            let ns = storage.string as NSString
            let paragraph = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: selection.location, length: 0))
            if paragraph.location == selection.location {
                let kind = kindOfParagraph(containing: selection.location)
                if kind.isHeading || kind == .quote {
                    retagParagraph(containing: selection.location, as: .body)
                    return
                }
            }
        }
        super.deleteBackward(sender)
    }

    // MARK: Mouse (task checkboxes)

    override func mouseDown(with event: NSEvent) {
        if let layoutManager = layoutManager, let container = textContainer, let storage = textStorage, storage.length > 0 {
            let point = convert(event.locationInWindow, from: nil)
            let origin = textContainerOrigin
            let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
            let glyphIndex = layoutManager.glyphIndex(for: local, in: container)
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            if characterIndex < storage.length,
               (storage.string as NSString).character(at: characterIndex) != 9,
               storage.attribute(.vmeMarker, at: characterIndex, effectiveRange: nil) != nil,
               VisualMarkdownCodec.kind(of: storage.attributes(at: characterIndex, effectiveRange: nil)) == .task {
                let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: container)
                if rect.contains(local) {
                    rewriteParagraphs(around: NSRange(location: characterIndex, length: 0)) { lines in
                        lines.map { VisualMarkdownCodec.toggleTaskLine($0) }
                    }
                    return
                }
            }
        }
        super.mouseDown(with: event)
    }

    // MARK: Copy and paste

    private func selectedMarkdown() -> String? {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage, NSMaxRange(range) <= storage.length else { return nil }
        return VisualMarkdownCodec.markdown(from: storage.attributedSubstring(from: range))
    }

    private func writeMarkdownToPasteboard(_ markdown: String?) {
        guard let markdown = markdown else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.addTypes([Self.markdownPasteboardType, .string], owner: nil)
        pasteboard.setString(markdown, forType: Self.markdownPasteboardType)
        pasteboard.setString(markdown, forType: .string)
    }

    override func copy(_ sender: Any?) {
        let markdown = selectedMarkdown()
        super.copy(sender)
        writeMarkdownToPasteboard(markdown)
    }

    override func cut(_ sender: Any?) {
        let markdown = selectedMarkdown()
        super.cut(sender)
        writeMarkdownToPasteboard(markdown)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let markdown = pasteboard.string(forType: Self.markdownPasteboardType) {
            insertMarkdown(markdown)
            return
        }
        if pasteboard.availableType(from: [.rtf, .rtfd, .html]) != nil {
            let start = selectedRange().location
            super.paste(sender)
            let end = selectedRange().location
            normalizeParagraphs(in: NSRange(location: min(start, end), length: abs(end - start)))
            return
        }
        if let text = pasteboard.string(forType: .string) {
            insertMarkdown(text)
            return
        }
        super.paste(sender)
    }

    /// Inserts Markdown source at the selection, rendered.
    func insertMarkdown(_ markdown: String) {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        guard NSMaxRange(range) <= storage.length else { return }
        let source = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let rendered = VisualMarkdownCodec.render(markdown: source, theme: theme)
        guard shouldChangeText(in: range, replacementString: rendered.string) else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: rendered)
        storage.endEditing()
        didChangeText()
        setSelectedRange(NSRange(location: range.location + rendered.length, length: 0))
        normalizeParagraphs(in: NSRange(location: range.location, length: rendered.length))
    }

    /// Re-renders the paragraphs touched by `range` from their Markdown, so they look like everything else.
    private func normalizeParagraphs(in range: NSRange) {
        rewriteParagraphs(around: range) { $0 }
    }

    // MARK: Inline formatting

    func toggleInline(_ feature: VisualMarkdownInlineFeature) {
        let range = selectedRange()
        if range.length == 0 {
            var style = VisualMarkdownCodec.inlineStyle(from: typingAttributes, kind: VisualMarkdownCodec.kind(of: typingAttributes))
            style.set(feature, !style.has(feature))
            setTypingStyle(style)
            return
        }
        let runs = styledRuns(in: range)
        let allOn = !runs.isEmpty && runs.allSatisfy { $0.style.has(feature) }
        applyInline(in: range) { style in
            style.set(feature, !allOn)
        }
    }

    /// Removes bold/italic/underline/strikethrough/code (links are kept).
    func clearFormatting() {
        let range = selectedRange()
        if range.length == 0 {
            setTypingStyle(VisualMarkdownCodec.InlineStyle())
            return
        }
        applyInline(in: range) { style in
            let link = style.link
            style = VisualMarkdownCodec.InlineStyle()
            style.link = link
        }
    }

    /// Asks for a link address; links the selection, or inserts the address as a link at the caret.
    func promptForLink() {
        guard let storage = textStorage else { return }
        let range = selectedRange()
        var existing = ""
        if range.length > 0, range.location < storage.length {
            let attributes = storage.attributes(at: range.location, effectiveRange: nil)
            existing = VisualMarkdownCodec.inlineStyle(from: attributes, kind: VisualMarkdownCodec.kind(of: attributes)).link ?? ""
        }

        let alert = NSAlert()
        alert.messageText = range.length > 0 ? "Link Selected Text" : "Insert Link"
        alert.informativeText = range.length > 0
            ? "Enter the link address. Leave it empty to remove the link."
            : "Enter the link address. It is inserted as the link text."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "https://example.com"
        field.stringValue = existing
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        window?.makeFirstResponder(self)

        var target = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.contains(" ") && !target.hasPrefix("<") {
            target = "<" + target + ">"
        }
        guard NSMaxRange(range) <= storage.length else { return }
        if range.length > 0 {
            applyInline(in: range) { style in
                style.link = target.isEmpty ? nil : target
            }
            return
        }
        guard !target.isEmpty else { return }
        let current = typingAttributes
        let kind = VisualMarkdownCodec.kind(of: current)
        var style = VisualMarkdownCodec.inlineStyle(from: current, kind: kind)
        style.link = target
        var attributes = VisualMarkdownCodec.characterAttributes(style, kind: kind, theme: theme)
        for key in VisualMarkdownCodec.paragraphLevelKeys {
            if let value = current[key] { attributes[key] = value }
        }
        let text = NSAttributedString(string: target, attributes: attributes)
        guard shouldChangeText(in: range, replacementString: text.string) else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: text)
        storage.endEditing()
        didChangeText()
        setSelectedRange(NSRange(location: range.location + text.length, length: 0))
        style.link = nil
        setTypingStyle(style)
    }

    private func setTypingStyle(_ style: VisualMarkdownCodec.InlineStyle) {
        let current = typingAttributes
        let kind = VisualMarkdownCodec.kind(of: current)
        var attributes = VisualMarkdownCodec.characterAttributes(style, kind: kind, theme: theme)
        for key in VisualMarkdownCodec.paragraphLevelKeys {
            if let value = current[key] { attributes[key] = value }
        }
        typingAttributes = attributes
    }

    private func styledRuns(in range: NSRange) -> [StyledRun] {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return [] }
        let ns = storage.string as NSString
        var runs: [StyledRun] = []
        storage.enumerateAttributes(in: range, options: []) { attributes, subrange, _ in
            if attributes[.vmeMarker] != nil { return }
            let kind = VisualMarkdownCodec.kind(of: attributes)
            if kind.isVerbatim { return }
            if ns.substring(with: subrange) == "\n" { return }
            runs.append(StyledRun(range: subrange, style: VisualMarkdownCodec.inlineStyle(from: attributes, kind: kind), kind: kind))
        }
        return runs
    }

    private func applyInline(in range: NSRange, _ transform: (inout VisualMarkdownCodec.InlineStyle) -> Void) {
        guard let storage = textStorage else { return }
        let runs = styledRuns(in: range)
        guard !runs.isEmpty, shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        for run in runs {
            var style = run.style
            transform(&style)
            var attributes = VisualMarkdownCodec.characterAttributes(style, kind: run.kind, theme: theme)
            let existing = storage.attributes(at: run.range.location, effectiveRange: nil)
            for key in VisualMarkdownCodec.paragraphLevelKeys {
                if let value = existing[key] { attributes[key] = value }
            }
            storage.setAttributes(attributes, range: run.range)
        }
        storage.endEditing()
        didChangeText()
    }

    // MARK: Paragraph formatting

    func currentBlockStyle() -> VisualMarkdownBlockStyle {
        VisualMarkdownBlockStyle(kind: kindOfParagraph(containing: selectedRange().location))
    }

    func kindOfParagraph(containing location: Int) -> VisualMarkdownBlockKind {
        guard let storage = textStorage else { return .body }
        let ns = storage.string as NSString
        let paragraph = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: min(location, ns.length), length: 0))
        if paragraph.length > 0 {
            return VisualMarkdownCodec.kind(of: storage.attributes(at: paragraph.location, effectiveRange: nil))
        }
        return VisualMarkdownCodec.kind(of: typingAttributes)
    }

    private func kindOfParagraph(startingAt location: Int) -> VisualMarkdownBlockKind {
        guard let storage = textStorage, location < storage.length else { return .body }
        return VisualMarkdownCodec.kind(of: storage.attributes(at: location, effectiveRange: nil))
    }

    /// Sets the paragraph style of the selected paragraphs; list styles toggle off when all lines have them.
    func applyBlockStyle(_ style: VisualMarkdownBlockStyle) {
        rewriteParagraphs(around: selectedRange()) { lines in
            var target = style
            if style.isList && VisualMarkdownCodec.allLines(lines, haveStyle: style) {
                target = .body
            }
            return VisualMarkdownCodec.applyBlockStyle(target, to: lines)
        }
    }

    /// Grows a paragraph range so it never cuts a fenced code block in half.
    private func expandToCodeBlocks(_ range: NSRange) -> NSRange {
        guard let storage = textStorage else { return range }
        let ns = storage.string as NSString
        var start = range.location
        var end = NSMaxRange(range)
        let firstKind = kindOfParagraph(startingAt: start)
        if firstKind == .code || firstKind == .fenceClose {
            while start > 0 {
                let previous = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: start - 1, length: 0))
                let previousKind = kindOfParagraph(startingAt: previous.location)
                if previousKind == .fenceOpen {
                    start = previous.location
                    break
                }
                if previousKind != .code { break }
                start = previous.location
            }
        }
        if end > start {
            let last = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: end - 1, length: 0))
            let lastKind = kindOfParagraph(startingAt: last.location)
            if lastKind == .code || lastKind == .fenceOpen {
                var next = NSMaxRange(last)
                while next < ns.length {
                    let paragraph = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: next, length: 0))
                    guard paragraph.length > 0 else { break }
                    let paragraphKind = kindOfParagraph(startingAt: paragraph.location)
                    if paragraphKind == .fenceClose {
                        next = NSMaxRange(paragraph)
                        break
                    }
                    if paragraphKind != .code { break }
                    next = NSMaxRange(paragraph)
                }
                end = max(end, next)
            }
        }
        return NSRange(location: start, length: end - start)
    }

    /// Converts the paragraphs around `target` to Markdown lines, transforms them, renders them back in place
    /// (one undo step) and keeps the caret at the same distance from the paragraph end.
    @discardableResult
    private func rewriteParagraphs(around target: NSRange, transform: ([String]) -> [String]) -> Bool {
        guard let storage = textStorage else { return false }
        let ns = storage.string as NSString
        let clamped = NSRange(location: min(target.location, ns.length),
                              length: min(target.length, ns.length - min(target.location, ns.length)))
        let range = expandToCodeBlocks(VisualMarkdownCodec.paragraphRange(in: ns, for: clamped))
        let endsWithNewline = range.length > 0 && ns.character(at: NSMaxRange(range) - 1) == 10
        let fragment = storage.attributedSubstring(from: range)
        var lines = VisualMarkdownCodec.markdown(from: fragment).components(separatedBy: "\n")
        if endsWithNewline && lines.count > 1 {
            lines.removeLast()
        }
        var newLines = transform(lines)
        if newLines.isEmpty {
            newLines = [""]
        }
        let rendered = VisualMarkdownCodec.renderLines(newLines, theme: theme)
        if !endsWithNewline && rendered.length > 0 {
            rendered.deleteCharacters(in: NSRange(location: rendered.length - 1, length: 1))
        }

        let oldSelection = selectedRange()
        let oldContentEnd = NSMaxRange(range) - (endsWithNewline ? 1 : 0)
        var distanceFromEnd = max(0, oldContentEnd - NSMaxRange(oldSelection))
        let lastNewIsFence = newLines.last.map { VisualMarkdownCodec.isFenceLine($0) } ?? false
        let lastOldIsFence = lines.last.map { VisualMarkdownCodec.isFenceLine($0) } ?? false
        if lastNewIsFence && !lastOldIsFence {
            distanceFromEnd += 4 // keep the caret inside a code block that was just created
        }

        guard shouldChangeText(in: range, replacementString: rendered.string) else { return false }
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: rendered)
        storage.endEditing()
        didChangeText()

        let newContentEnd = max(range.location, range.location + rendered.length - (endsWithNewline ? 1 : 0))
        let selectionInside = oldSelection.location >= range.location && NSMaxRange(oldSelection) <= NSMaxRange(range)
        if selectionInside {
            if oldSelection.length > 0 {
                setSelectedRange(NSRange(location: range.location, length: newContentEnd - range.location))
            } else {
                let caret = min(max(range.location, newContentEnd - distanceFromEnd), newContentEnd)
                setSelectedRange(NSRange(location: caret, length: 0))
            }
        } else if oldSelection.location >= NSMaxRange(range) {
            let delta = rendered.length - range.length
            setSelectedRange(NSRange(location: max(0, oldSelection.location + delta), length: oldSelection.length))
        }
        if newLines.count == 1 && rendered.length == (endsWithNewline ? 1 : 0) {
            typingAttributes = VisualMarkdownCodec.typingAttributes(forLine: newLines[0], theme: theme)
        }
        return true
    }

    /// Changes the kind of one paragraph, keeping its inline styles.
    private func retagParagraph(containing location: Int, as kind: VisualMarkdownBlockKind) {
        guard let storage = textStorage else { return }
        let ns = storage.string as NSString
        let paragraph = VisualMarkdownCodec.paragraphRange(in: ns, for: NSRange(location: min(location, ns.length), length: 0))
        let paragraphAttributes = VisualMarkdownCodec.paragraphAttributes(kind: kind, prefix: nil, theme: theme)
        let currentTheme = theme
        if paragraph.length > 0 && shouldChangeText(in: paragraph, replacementString: nil) {
            storage.beginEditing()
            storage.enumerateAttributes(in: paragraph, options: []) { attributes, subrange, _ in
                let oldKind = VisualMarkdownCodec.kind(of: attributes)
                let style = (kind.isVerbatim || oldKind.isVerbatim)
                    ? VisualMarkdownCodec.InlineStyle()
                    : VisualMarkdownCodec.inlineStyle(from: attributes, kind: oldKind)
                let newAttributes = VisualMarkdownCodec.merge(
                    VisualMarkdownCodec.characterAttributes(style, kind: kind, theme: currentTheme),
                    paragraphAttributes)
                storage.setAttributes(newAttributes, range: subrange)
            }
            storage.endEditing()
            didChangeText()
        }
        typingAttributes = VisualMarkdownCodec.typingAttributes(kind: kind, prefix: nil, theme: theme)
    }

    private func listContentIsEmpty(_ range: NSRange) -> Bool {
        guard let storage = textStorage, range.length > 0 else { return true }
        let ns = storage.string as NSString
        var text = ""
        storage.enumerateAttribute(.vmeMarker, in: range, options: []) { value, subrange, _ in
            if value == nil {
                text += ns.substring(with: subrange)
            }
        }
        return text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Return inside a list item: starts the next item (numbers count up, tasks start unchecked).
    private func continueList(kind: VisualMarkdownBlockKind, paragraphStart: Int, selection: NSRange) {
        guard let storage = textStorage, paragraphStart < storage.length else {
            super.insertNewline(nil)
            return
        }
        var startAttributes = storage.attributes(at: paragraphStart, effectiveRange: nil)
        startAttributes.removeValue(forKey: .vmeMarker)
        let prefix = (startAttributes[.vmePrefix] as? String) ?? VisualMarkdownCodec.canonicalPrefix(for: kind)
        let nextPrefix = VisualMarkdownCodec.nextListPrefix(after: prefix)
        let item = VisualMarkdownCodec.renderLines([nextPrefix], theme: theme)
        if item.length > 0 {
            item.deleteCharacters(in: NSRange(location: item.length - 1, length: 1))
        }
        let insertion = NSMutableAttributedString(string: "\n", attributes: startAttributes)
        insertion.append(item)
        guard shouldChangeText(in: selection, replacementString: insertion.string) else { return }
        storage.beginEditing()
        storage.replaceCharacters(in: selection, with: insertion)
        storage.endEditing()
        didChangeText()
        setSelectedRange(NSRange(location: selection.location + insertion.length, length: 0))
        typingAttributes = VisualMarkdownCodec.typingAttributes(forLine: nextPrefix, theme: theme)
    }
}

// MARK: - NSViewRepresentable

/// Hosts the rich text view and keeps it in sync with the Markdown binding.
struct VisualMarkdownTextRepresentable: NSViewRepresentable {
    @Binding var markdown: String
    var theme: VisualMarkdownTheme
    var controller: VisualMarkdownController

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = false
        scrollView.scrollerStyle = .legacy
        scrollView.drawsBackground = true

        // Explicit TextKit 1 stack (layout manager APIs are used for task checkboxes).
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)

        let textView = VisualMarkdownTextView(frame: .zero, textContainer: container)
        textView.retainedTextStorage = storage
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 16, height: 14)
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.usesFindPanel = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        // Visual editing is prose: Writing Tools work inline (plain text, so the Markdown model stays intact).
        textView.writingToolsBehavior = .complete
        textView.allowedWritingToolsResultOptions = [.plainText]
        textView.delegate = context.coordinator

        scrollView.documentView = textView

        let coordinator = context.coordinator
        coordinator.textView = textView
        coordinator.lastMarkdown = markdown
        coordinator.render(markdown, theme: theme, keepSelection: false)
        controller.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if let textView = coordinator.textView {
            controller.textView = textView
        }
        let themeChanged = coordinator.theme != theme
        if markdown != coordinator.lastMarkdown {
            // Changed outside this view (e.g. typed in the source editor): the outside value wins.
            coordinator.cancelPendingSync()
            coordinator.lastMarkdown = markdown
            coordinator.render(markdown, theme: theme, keepSelection: true)
        } else if themeChanged {
            let source = coordinator.hasPendingSync ? coordinator.currentMarkdown() : markdown
            coordinator.render(source, theme: theme, keepSelection: true)
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        if coordinator.hasPendingSync {
            coordinator.syncNow()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: VisualMarkdownTextRepresentable
        weak var textView: VisualMarkdownTextView?
        /// The Markdown the view currently matches, as far as the binding knows (last rendered or written).
        var lastMarkdown = ""
        var theme: VisualMarkdownTheme
        var isRendering = false
        let visualUndoManager = UndoManager()
        private var syncTimer: Timer?

        init(_ parent: VisualMarkdownTextRepresentable) {
            self.parent = parent
            self.theme = parent.theme
            super.init()
        }

        var hasPendingSync: Bool { syncTimer != nil }

        func render(_ markdown: String, theme: VisualMarkdownTheme, keepSelection: Bool) {
            guard let textView = textView, let storage = textView.textStorage else { return }
            isRendering = true
            let selection = textView.selectedRange()
            let clipView = textView.enclosingScrollView?.contentView
            let scrollOrigin = clipView?.bounds.origin
            self.theme = theme
            textView.theme = theme
            textView.applyThemeColors()
            storage.setAttributedString(VisualMarkdownCodec.render(markdown: markdown, theme: theme))
            let length = storage.length
            if keepSelection {
                let location = min(selection.location, length)
                textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
            } else {
                textView.setSelectedRange(NSRange(location: 0, length: 0))
            }
            if length == 0 {
                textView.typingAttributes = VisualMarkdownCodec.typingAttributes(kind: .body, prefix: nil, theme: theme)
            }
            if let clipView = clipView, let scrollOrigin = scrollOrigin {
                clipView.scroll(to: scrollOrigin)
                textView.enclosingScrollView?.reflectScrolledClipView(clipView)
            }
            visualUndoManager.removeAllActions()
            isRendering = false
        }

        func currentMarkdown() -> String {
            guard let storage = textView?.textStorage else { return lastMarkdown }
            return VisualMarkdownCodec.markdown(from: storage)
        }

        func scheduleSync() {
            syncTimer?.invalidate()
            syncTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                self?.syncNow()
            }
        }

        func cancelPendingSync() {
            syncTimer?.invalidate()
            syncTimer = nil
        }

        /// Writes the view's Markdown to the binding (only when it differs).
        func syncNow() {
            cancelPendingSync()
            guard textView != nil else { return }
            let markdown = currentMarkdown()
            lastMarkdown = markdown
            if parent.markdown != markdown {
                parent.markdown = markdown
            }
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard !isRendering else { return }
            scheduleSync()
        }

        func textDidEndEditing(_ notification: Notification) {
            if hasPendingSync {
                syncNow()
            }
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            visualUndoManager
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = textView else { return }
            let style = textView.currentBlockStyle()
            let controller = parent.controller
            if controller.currentBlockStyle != style {
                DispatchQueue.main.async {
                    controller.currentBlockStyle = style
                }
            }
        }

        /// Keeps the caret out of list markers (they are display-only).
        func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange oldSelectedCharRange: NSRange,
                      toCharacterRange newSelectedCharRange: NSRange) -> NSRange {
            guard newSelectedCharRange.length == 0, let storage = textView.textStorage else { return newSelectedCharRange }
            let location = newSelectedCharRange.location
            guard location < storage.length else { return newSelectedCharRange }
            var markerRange = NSRange(location: 0, length: 0)
            guard storage.attribute(.vmeMarker, at: location, effectiveRange: &markerRange) != nil else {
                return newSelectedCharRange
            }
            let markerEnd = NSMaxRange(markerRange)
            if oldSelectedCharRange.length == 0 && oldSelectedCharRange.location == markerEnd
                && location < markerEnd && markerRange.location > 0 {
                // Moving left out of the item: go to the end of the previous paragraph.
                return NSRange(location: markerRange.location - 1, length: 0)
            }
            return NSRange(location: markerEnd, length: 0)
        }
    }
}
#endif
