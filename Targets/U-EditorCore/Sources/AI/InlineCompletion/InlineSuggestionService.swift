import Foundation

/// AI inline suggestions (Settings › AI › Inline suggestions): asks the chosen provider what comes next at the caret
/// and cleans the answer so it can be shown as ghost text and inserted with Tab.
enum InlineSuggestionService {
    private static let factory = AIProviderFactory(credentialManager: CredentialManager.shared)

    /// Characters of context sent before and after the caret.
    static let prefixLimit = 4000
    static let suffixLimit = 1500
    static let maxLines = 12

    /// The provider for suggestions: the setting, else the chat's default provider.
    static var provider: AIProvider {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.aiInlineProvider) ?? ""
        if let provider = AIProvider(rawValue: raw), AIProvider.chatProviders.contains(provider) { return provider }
        let chat = UserDefaults.standard.string(forKey: SettingsKey.aiDefaultProvider) ?? ""
        return AIProvider(rawValue: chat).flatMap { AIProvider.chatProviders.contains($0) ? $0 : nil } ?? .claude
    }

    /// A fast model per provider (suggestions must arrive while the user pauses), unless one is set.
    static func model(for provider: AIProvider) -> String? {
        let custom = (UserDefaults.standard.string(forKey: SettingsKey.aiInlineModel) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        switch provider {
        case .claude: return "claude-haiku-5-5"
        case .openai: return "gpt-4o-mini"
        case .gemini: return "gemini-2.0-flash"
        case .ollama, .copilot, .apple: return EditorSettings.effectiveModel(for: provider)
        }
    }

    static let cursorMarker = "⟨CURSOR⟩"

    static func request(prefix: String, suffix: String, language: String?, provider: AIProvider) -> ChatRequest {
        let fence = (language ?? "").isEmpty ? "" : (language ?? "")
        let message = """
        Complete the text at \(cursorMarker).

        ```\(fence)
        \(prefix)\(cursorMarker)\(suffix)
        ```
        """
        return ChatRequest(
            messages: [ChatMessage(role: .user, content: message)],
            model: model(for: provider),
            systemPrompt: """
            You are an autocomplete engine inside a text and code editor. Reply with only the text to insert at \
            \(cursorMarker): no explanations, no Markdown code fences, and never repeat text that is already before \
            or after the cursor. Usually finish the current line or statement; never write more than a few lines. \
            Match the indentation and style of the surrounding text. If nothing sensible fits, reply with nothing.
            """,
            temperature: 0.2,
            maxTokens: 160)
    }

    /// A suggestion for the caret between `prefix` and `suffix`, or nil.
    static func suggestion(prefix: String, suffix: String, language: String?) async throws -> String? {
        let provider = self.provider
        let client = try await factory.provider(for: provider)
        let response = try await client.chat(request: request(prefix: prefix, suffix: suffix, language: language,
                                                               provider: provider))
        try Task.checkCancellation()
        return clean(response.content, prefix: prefix, suffix: suffix)
    }

    /// Forget cached providers (after API keys changed).
    static func reset() async {
        await factory.invalidateAll()
    }

    /// Removes what models add around a completion: code fences, the cursor marker, a repeated copy of the current
    /// line's beginning and of the text right after the caret; limits the length.
    static func clean(_ raw: String, prefix: String, suffix: String) -> String? {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        // ```lang … ``` around the answer.
        let trimmedRaw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedRaw.hasPrefix("```") {
            var lines = trimmedRaw.components(separatedBy: "\n")
            lines.removeFirst()
            if let last = lines.last, last.trimmingCharacters(in: .whitespaces).hasPrefix("```") { lines.removeLast() }
            text = lines.joined(separator: "\n")
        }
        text = text.replacingOccurrences(of: cursorMarker, with: "")

        // The model repeated the current line up to the caret (with or without its indentation).
        let currentLine = prefix.components(separatedBy: "\n").last ?? ""
        let lineHead = String(currentLine.drop { $0 == " " || $0 == "\t" })
        // Short heads ("a", "if") are too likely to start a genuine completion to be treated as an echo.
        if lineHead.trimmingCharacters(in: .whitespaces).count >= 4 {
            let leading = text.drop { $0 == " " || $0 == "\t" }
            if leading.hasPrefix(lineHead) {
                text = String(leading.dropFirst(lineHead.count))
            } else {
                let trimmedHead = lineHead.trimmingCharacters(in: .whitespaces)
                if leading.hasPrefix(trimmedHead) {
                    text = String(leading.dropFirst(trimmedHead.count))
                    // The caret already follows the space the model repeated.
                    if lineHead.count > trimmedHead.count { text = String(text.drop { $0 == " " }) }
                }
            }
        } else if lineHead.isEmpty, !currentLine.isEmpty, text.hasPrefix(currentLine) {
            // On an indented empty line, the model repeated the indentation.
            text = String(text.dropFirst(currentLine.count))
        }
        // A completion in the middle of a line starts right at the caret: no leading line break.
        if !currentLine.trimmingCharacters(in: .whitespaces).isEmpty {
            while text.hasPrefix("\n") { text.removeFirst() }
        }

        // The model repeated what follows the caret.
        let suffixHead = (suffix.components(separatedBy: "\n").first ?? "").trimmingCharacters(in: .whitespaces)
        if !suffixHead.isEmpty, text.trimmingCharacters(in: .whitespaces).hasSuffix(suffixHead) {
            let trimmedEnd = String(text.reversed().drop { $0 == " " || $0 == "\t" }.reversed())
            text = String(trimmedEnd.dropLast(suffixHead.count))
        }

        var lines = text.components(separatedBy: "\n")
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces).isEmpty, lines.count > 1 { lines.removeLast() }
        if lines.count > maxLines { lines = Array(lines.prefix(maxLines)) }
        text = lines.joined(separator: "\n")
        while text.hasSuffix(" ") || text.hasSuffix("\t") { text.removeLast() }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}
