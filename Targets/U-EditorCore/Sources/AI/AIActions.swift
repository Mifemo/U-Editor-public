import Foundation

/// One-shot AI requests outside the chat: edit a selection, write a commit message, and the prompts the editor sends
/// to the chat for Explain / Fix / Document / Summarize.
enum AIActions {
    private static let factory = AIProviderFactory(credentialManager: CredentialManager.shared)

    /// The chat's default provider (Settings › AI), else Apple Intelligence when available, else Claude.
    static var defaultProvider: AIProvider {
        let raw = UserDefaults.standard.string(forKey: SettingsKey.aiDefaultProvider) ?? ""
        if let provider = AIProvider(rawValue: raw), AIProvider.chatProviders.contains(provider) { return provider }
        return AppleIntelligence.isAvailable ? .apple : .claude
    }

    /// Commit messages stay on the Mac when the on-device model is available.
    static var commitMessageProvider: AIProvider {
        AppleIntelligence.isAvailable ? .apple : defaultProvider
    }

    // MARK: Prompts sent to the chat

    static func explainPrompt(code: String, language: String?) -> String {
        "Explain what this code does, step by step, and point out anything surprising.\n\n" + fenced(code, language)
    }

    static func documentPrompt(code: String, language: String?) -> String {
        "Add concise documentation comments to this code. Answer with the documented code only.\n\n"
            + fenced(code, language)
    }

    static func fixPrompt(code: String, language: String?, diagnostic: String) -> String {
        "The compiler or language server reports: “\(diagnostic)”. Explain the cause briefly and show the corrected code.\n\n"
            + fenced(code, language)
    }

    static func summarizePrompt(text: String) -> String {
        "Summarize this document in a few bullet points, then one sentence with its main point.\n\n"
            + String(text.prefix(30_000))
    }

    // MARK: One-shot requests

    /// Rewrites `code` following `instruction`; returns the replacement text only.
    static func edit(code: String, language: String?, instruction: String) async throws -> String {
        let request = ChatRequest(
            messages: [ChatMessage(role: .user, content: "Instruction: \(instruction)\n\n" + fenced(code, language))],
            model: EditorSettings.effectiveModel(for: defaultProvider),
            systemPrompt: """
            You edit text and code inside an editor. Apply the instruction to the given text and reply with the complete \
            replacement only: no explanations, no Markdown code fences. Keep the original indentation, line endings and \
            style; change nothing the instruction does not ask for.
            """,
            temperature: 0.2,
            maxTokens: 4_000)
        return stripFences(try await complete(request, provider: defaultProvider))
    }

    /// A commit message (subject line, blank line, short body) for the staged `diff`.
    static func commitMessage(diff: String, stat: String) async throws -> String {
        let request = ChatRequest(
            messages: [ChatMessage(role: .user, content: "Files:\n\(stat)\n\nDiff:\n\(String(diff.prefix(12_000)))")],
            model: EditorSettings.effectiveModel(for: commitMessageProvider),
            systemPrompt: """
            Write a Git commit message for the staged changes: an imperative subject line of at most 60 characters, \
            a blank line, then at most three short lines explaining what changed and why. Reply with the message only.
            """,
            temperature: 0.3,
            maxTokens: 300)
        return stripFences(try await complete(request, provider: commitMessageProvider))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func complete(_ request: ChatRequest, provider: AIProvider) async throws -> String {
        try await factory.provider(for: provider).chat(request: request).content
    }

    // MARK: Text helpers

    static func fenced(_ code: String, _ language: String?) -> String {
        "```\(language ?? "")\n\(code)\n```"
    }

    /// Removes one surrounding Markdown code fence, if the model added it anyway.
    static func stripFences(_ text: String) -> String {
        var lines = text.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        guard lines.count >= 2, lines.first?.hasPrefix("```") == true,
              lines.last?.trimmingCharacters(in: .whitespaces) == "```" else { return text }
        lines.removeFirst()
        lines.removeLast()
        return lines.joined(separator: "\n")
    }
}
