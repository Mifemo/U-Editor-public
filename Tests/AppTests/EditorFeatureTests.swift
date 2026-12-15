import XCTest
@testable import UEditorKit

/// Chat Markdown parsing: fenced code must stay one block (it used to fall apart line by line).
final class ChatMarkdownParserTests: XCTestCase {
    func testFencedCodeIsOneBlock() {
        let text = "Here:\n\n```swift\nlet a = 1\n\nlet b = 2\n```\nDone."
        XCTAssertEqual(ChatMarkdownParser.parse(text), [
            .paragraph("Here:"),
            .code(language: "swift", code: "let a = 1\n\nlet b = 2", isClosed: true),
            .paragraph("Done.")
        ])
    }

    func testUnclosedFenceWhileStreaming() {
        XCTAssertEqual(ChatMarkdownParser.parse("```py\nprint(1)"), [
            .code(language: "py", code: "print(1)", isClosed: false)
        ])
    }

    func testHeadingsListsQuotesAndRules() {
        let text = "# Title\n- one\n  - nested\n2. two\n> quoted\n---\n#hashtag"
        XCTAssertEqual(ChatMarkdownParser.parse(text), [
            .heading(level: 1, text: "Title"),
            .list([
                ChatListItem(level: 0, marker: "•", text: "one"),
                ChatListItem(level: 1, marker: "•", text: "nested"),
                ChatListItem(level: 0, marker: "2.", text: "two")
            ]),
            .quote("quoted"),
            .rule,
            .paragraph("#hashtag")
        ])
    }

    func testParagraphLinesStayTogether() {
        XCTAssertEqual(ChatMarkdownParser.parse("a\nb\n\nc"), [.paragraph("a\nb"), .paragraph("c")])
    }

    func testInlineMarkdownFallsBackToPlainText() {
        XCTAssertEqual(String(ChatMarkdownParser.inline("**bold** and `code`").characters), "bold and code")
    }
}

/// Provider error bodies become readable messages.
final class ProviderHTTPErrorTests: XCTestCase {
    func testExtractsAnthropicAndOpenAIStyleMessages() {
        let body = #"{"type":"error","error":{"type":"invalid_request_error","message":"max_tokens is too large"}}"#
        XCTAssertEqual(ProviderHTTPError.extractMessage(from: body), "max_tokens is too large")
    }

    func testExtractsOllamaAndGeminiArrayMessages() {
        XCTAssertEqual(ProviderHTTPError.extractMessage(from: #"{"error":"model 'x' not found"}"#), "model 'x' not found")
        XCTAssertEqual(ProviderHTTPError.extractMessage(from: #"[{"error":{"code":400,"message":"bad key"}}]"#), "bad key")
        XCTAssertNil(ProviderHTTPError.extractMessage(from: "not json"))
    }

    func testStatusMapping() {
        if case .invalidAPIKey = ProviderHTTPError.from(status: 401, body: "", retryAfter: nil) {} else { XCTFail("401") }
        if case .rateLimited(let retry) = ProviderHTTPError.from(status: 429, body: "", retryAfter: "12") {
            XCTAssertEqual(retry, 12)
        } else {
            XCTFail("429")
        }
        if case .networkError(let message) = ProviderHTTPError.from(status: 500, body: #"{"error":{"message":"overloaded"}}"#, retryAfter: nil) {
            XCTAssertEqual(message, "HTTP 500: overloaded")
        } else {
            XCTFail("500")
        }
    }
}

/// The project loader skips excluded and hidden entries and lists folders first.
final class FileTreeLoadingTests: XCTestCase {
    func testExcludedHiddenAndOrdering() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ue-tree-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: root.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("b.txt"))
        try Data().write(to: root.appendingPathComponent("a10.txt"))
        try Data().write(to: root.appendingPathComponent("a2.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden"))
        defer { try? fm.removeItem(at: root) }

        let options = FileSystemManager.LoadOptions(excludedNames: ["node_modules"], showHidden: false)
        let node = try await FileSystemManager().loadProjectFromPath(root.path + "/", options: options)
        guard case .folder(let folder) = node else { return XCTFail("folder expected") }
        XCTAssertEqual(folder.children.map(\.name), ["Sources", "a2.txt", "a10.txt", "b.txt"])
        XCTAssertEqual(folder.children.first?.path, "Sources")
    }

    func testWriteFileCreatesNewFiles() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("ue-new-\(UUID().uuidString).txt").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try await FileSystemManager().writeFile(at: path, content: "hello")
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "hello")
        try await FileSystemManager().writeFile(at: path, content: "again")
        XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "again")
    }
}

/// Settings fallbacks.
final class EditorSettingsTests: XCTestCase {
    func testExcludedNamesParsingAndModelDefaults() {
        let key = SettingsKey.excludedNames
        let previous = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        UserDefaults.standard.set(" .git ,node_modules,, build ", forKey: key)
        XCTAssertEqual(EditorSettings.excludedNames, [".git", "node_modules", "build"])
        XCTAssertEqual(EditorSettings.suggestedModels(for: .claude).first, "claude-opus-5-5")
        XCTAssertFalse(AIProvider.chatProviders.contains(.copilot))
        XCTAssertFalse(AIProvider.ollama.requiresAPIKey)
    }
}
