import SwiftUI
import Foundation

// MARK: - Markdown blocks

/// A block of a chat message's Markdown (the chat renders blocks itself; inline formatting such as **bold**,
/// `code` and links is handled by `AttributedString(markdown:)`).
enum ChatMarkdownBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    /// Fenced code; `isClosed` is false while the closing fence has not been streamed yet.
    case code(language: String, code: String, isClosed: Bool)
    /// List items with their nesting level and marker ("•" or "1.").
    case list([ChatListItem])
    case quote(String)
    case rule
}

struct ChatListItem: Equatable {
    var level: Int
    var marker: String
    var text: String
}

enum ChatMarkdownParser {
    /// Splits Markdown into blocks. Fenced code is kept together (an earlier version rendered every line as its own
    /// block, so code blocks fell apart).
    static func parse(_ text: String) -> [ChatMarkdownBlock] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [ChatMarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph.removeAll()
            }
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code block.
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                let indent = line.prefix(while: { $0 == " " }).count
                var code: [String] = []
                index += 1
                var closed = false
                while index < lines.count {
                    let current = lines[index]
                    if current.trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        closed = true
                        index += 1
                        break
                    }
                    // Fences inside list items are indented; remove that indentation from the code.
                    let leading = current.prefix(while: { $0 == " " }).count
                    code.append(String(current.dropFirst(min(indent, leading))))
                    index += 1
                }
                blocks.append(.code(language: language, code: code.joined(separator: "\n"), isClosed: closed))
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // Heading.
            if trimmed.hasPrefix("#") {
                let hashes = trimmed.prefix(while: { $0 == "#" }).count
                let rest = trimmed.dropFirst(hashes)
                if hashes <= 6, rest.hasPrefix(" ") {
                    flushParagraph()
                    blocks.append(.heading(level: hashes, text: rest.trimmingCharacters(in: .whitespaces)))
                    index += 1
                    continue
                }
            }

            // Horizontal rule.
            if trimmed.count >= 3, Set(trimmed.filter { $0 != " " }).count == 1,
               let first = trimmed.first, "-*_".contains(first) {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            // Block quote.
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quote: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    quote.append(current.dropFirst().trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                blocks.append(.quote(quote.joined(separator: "\n")))
                continue
            }

            // Lists (bullets and numbers), including indented sub-items and continuation lines.
            if listItem(from: line) != nil {
                flushParagraph()
                var items: [ChatListItem] = []
                while index < lines.count {
                    let current = lines[index]
                    if let item = listItem(from: current) {
                        items.append(item)
                    } else if !current.trimmingCharacters(in: .whitespaces).isEmpty,
                              current.hasPrefix(" ") || current.hasPrefix("\t"), !items.isEmpty,
                              !current.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                        items[items.count - 1].text += " " + current.trimmingCharacters(in: .whitespaces)
                    } else {
                        break
                    }
                    index += 1
                }
                blocks.append(.list(items))
                continue
            }

            paragraph.append(line)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    /// "- item", "* item", "+ item", "1. item", "2) item" (with leading indentation for nesting).
    static func listItem(from line: String) -> ChatListItem? {
        let indent = line.prefix(while: { $0 == " " || $0 == "\t" })
        let level = indent.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
        let rest = line.dropFirst(indent.count)
        for bullet in ["- ", "* ", "+ "] where rest.hasPrefix(bullet) {
            let text = rest.dropFirst(2)
            // "- [ ] task" / "- [x] task"
            if text.hasPrefix("[ ] ") { return ChatListItem(level: level, marker: "☐", text: String(text.dropFirst(4))) }
            if text.hasPrefix("[x] ") || text.hasPrefix("[X] ") {
                return ChatListItem(level: level, marker: "☑", text: String(text.dropFirst(4)))
            }
            return ChatListItem(level: level, marker: "•", text: String(text))
        }
        let digits = rest.prefix(while: { $0.isNumber })
        if !digits.isEmpty, digits.count <= 3 {
            let after = rest.dropFirst(digits.count)
            if after.hasPrefix(". ") || after.hasPrefix(") ") {
                return ChatListItem(level: level, marker: "\(digits).", text: String(after.dropFirst(2)))
            }
        }
        return nil
    }

    /// Inline Markdown (bold, italic, `code`, links, ~~strike~~) as an attributed string; plain text on failure.
    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - MessageBubbleView

/// One chat message: the user's questions in a tinted bubble on the right, answers full width on the left with
/// rendered Markdown, and hover actions (copy, regenerate, delete).
public struct MessageBubbleView: View {
    let message: ChatMessage
    var onRegenerate: (() -> Void)?
    var onDelete: (() -> Void)?
    var onInsertCode: ((String) -> Void)?

    @State private var isHovering = false
    @State private var copied = false

    public init(
        message: ChatMessage,
        onRegenerate: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onInsertCode: ((String) -> Void)? = nil
    ) {
        self.message = message
        self.onRegenerate = onRegenerate
        self.onDelete = onDelete
        self.onInsertCode = onInsertCode
    }

    private var isUser: Bool { message.role == .user }

    public var body: some View {
        if message.role == .system {
            systemNote
        } else {
            HStack(alignment: .top, spacing: 0) {
                if isUser { Spacer(minLength: 36) }
                VStack(alignment: isUser ? .trailing : .leading, spacing: 4) {
                    if !isUser { assistantHeader }
                    content
                    footer
                }
                if !isUser { Spacer(minLength: 0) }
            }
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .contextMenu {
                Button("Copy Message") { copy(message.content) }
                if let onRegenerate, !message.isStreaming {
                    Button(isUser ? "Ask Again" : "Regenerate", action: onRegenerate)
                }
                if let onDelete, !message.isStreaming {
                    Divider()
                    Button("Delete", role: .destructive, action: onDelete)
                }
            }
        }
    }

    private var systemNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
            Text(message.content)
        }
        .font(.caption)
        .foregroundColor(.secondary)
        .frame(maxWidth: .infinity)
    }

    private var assistantHeader: some View {
        HStack(spacing: 5) {
            Image(systemName: "sparkles")
                .foregroundColor(.accentColor)
            Text(message.provider?.shortName ?? "Assistant")
                .fontWeight(.semibold)
        }
        .font(.caption)
    }

    @ViewBuilder
    private var content: some View {
        if isUser {
            ChatMarkdownView(text: message.content, onInsertCode: nil)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.accentColor.opacity(0.16))
                )
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ChatMarkdownView(text: message.content, onInsertCode: onInsertCode)
                if message.isStreaming {
                    TypingIndicator()
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(message.timestamp, style: .time)
                .font(.caption2)
                .foregroundColor(.secondary)
            if !message.isStreaming {
                IconButton(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") { copy(message.content) }
                if !isUser, let onRegenerate {
                    IconButton("Regenerate", systemImage: "arrow.clockwise", action: onRegenerate)
                }
                if let onDelete {
                    IconButton("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        // Shown on hover; the buttons stay reachable for VoiceOver and Full Keyboard Access.
        .opacity(isHovering || copied ? 1 : 0)
        .frame(height: 16)
    }

    private func copy(_ text: String) {
        ChatPasteboard.copy(text)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }
}

enum ChatPasteboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

// MARK: - Markdown view

/// Renders the blocks of `ChatMarkdownParser`.
struct ChatMarkdownView: View {
    let text: String
    var onInsertCode: ((String) -> Void)?

    var body: some View {
        let blocks = ChatMarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: ChatMarkdownBlock) -> some View {
        switch block {
        case .paragraph(let text):
            Text(ChatMarkdownParser.inline(text))
                .fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let text):
            Text(ChatMarkdownParser.inline(text))
                .font(headingFont(level))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        case .code(let language, let code, _):
            CodeBlockView(language: language, code: code, onInsert: onInsertCode)
        case .list(let items):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.marker)
                            .foregroundColor(.secondary)
                            .frame(minWidth: 14, alignment: .trailing)
                        Text(ChatMarkdownParser.inline(item.text))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.level) * 14)
                }
            }
        case .quote(let text):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.secondary.opacity(0.4))
                    .frame(width: 3)
                Text(ChatMarkdownParser.inline(text))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .rule:
            Divider()
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title3.weight(.bold)
        case 2: return .headline
        default: return .subheadline.weight(.semibold)
        }
    }
}

/// A fenced code block: language label, Copy and Insert buttons, horizontally scrollable monospaced code.
struct CodeBlockView: View {
    let language: String
    let code: String
    var onInsert: ((String) -> Void)?

    @State private var copied = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
                Spacer()
                if let onInsert {
                    Button {
                        onInsert(code)
                    } label: {
                        Label("Insert", systemImage: "text.insert")
                    }
                    .help("Insert at the cursor in the editor (replaces the selection)")
                }
                Button {
                    ChatPasteboard.copy(code)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code.isEmpty ? " " : code)
                    .font(.callout.monospaced())
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(.separator)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Three pulsing dots shown while an answer is being generated.
struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.2)) { context in
            let phase = Int(context.date.timeIntervalSinceReferenceDate / 0.35) % 3
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { dot in
                    Circle()
                        .fill(Color.secondary)
                        .frame(width: 6, height: 6)
                        .opacity(dot == phase ? 0.9 : 0.3)
                }
            }
        }
        .frame(height: 10)
        .accessibilityLabel("Generating")
    }
}

// MARK: - Preview

#if DEBUG
/// Xcode canvas preview.
struct MessageBubbleView_Previews: PreviewProvider {
    static var previews: some View {
        ScrollView {
            VStack(spacing: 16) {
                MessageBubbleView(message: ChatMessage.user("What is **SwiftUI**?"))
                MessageBubbleView(
                    message: ChatMessage.assistant(
                        "Here's a quick example:\n\n```swift\nstruct ContentView: View {\n    var body: some View {\n        Text(\"Hello, World!\")\n    }\n}\n```\n\n- It is *declarative*\n- It uses `View` values",
                        provider: .claude
                    )
                )
                MessageBubbleView(message: ChatMessage.assistant("Thinking…", provider: .openai, isStreaming: true))
            }
            .padding()
        }
        .frame(width: 380, height: 600)
    }
}
#endif
