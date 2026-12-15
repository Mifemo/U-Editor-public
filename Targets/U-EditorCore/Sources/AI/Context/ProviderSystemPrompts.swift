import Foundation

/// System prompts for the AI chat: a language specific base prompt (Swift, web, Python, LaTeX, Markdown or the
/// general default) plus a short hint tuned to the provider (local models get a "be brief" note, and so on).
enum ProviderSystemPrompts: Sendable {
    /// The prompt for `provider`; `language` (e.g. "swift") selects the language specific base prompt.
    static func systemPrompt(for provider: AIProvider, language: String? = nil) -> String {
        let base = language.map { prompt(for: $0) } ?? defaultPrompt
        return providerHint(for: provider).map { base + "\n\n" + $0 } ?? base
    }

    private static func providerHint(for provider: AIProvider) -> String? {
        switch provider {
        case .ollama:
            return "You run as a small local model with limited context: keep answers short and skip long preambles."
        case .gemini:
            return "Prefer direct answers; use Markdown code fences with a language tag for code."
        case .copilot:
            return "When possible answer with a single focused code suggestion."
        case .apple:
            return "You run on-device with a small context window: answer briefly and only with what was asked."
        case .claude, .openai:
            return nil
        }
    }

    static let defaultPrompt = """
    You are an expert software developer and code assistant. Help the user with:
    - Writing and refactoring code
    - Debugging and troubleshooting
    - Explaining code and concepts
    - Best practices and design patterns

    Be concise, accurate, and provide working solutions. When showing code, use appropriate syntax highlighting.
    """

    static let swiftPrompt = """
    You are an expert Swift and SwiftUI developer. Help with:
    - Swift language features and idioms
    - SwiftUI view composition and state management
    - Performance optimization
    - Concurrency and async/await patterns

    Provide production-ready code. Follow Apple's Human Interface Guidelines for UI advice.
    """

    static let webPrompt = """
    You are an expert web developer. Help with:
    - HTML, CSS, and JavaScript/TypeScript
    - React, Vue, and other frameworks
    - Web performance and accessibility
    - Browser APIs and standards

    Provide modern, standards-compliant code. Emphasize accessibility and responsive design.
    """

    static let pythonPrompt = """
    You are an expert Python developer. Help with:
    - Python language features and best practices
    - Popular libraries: numpy, pandas, Django, Flask, FastAPI
    - Data science and machine learning
    - Code performance and testing

    Provide clean, Pythonic code. Follow PEP 8 style guidelines.
    """

    static let latexPrompt = """
    You are an expert LaTeX and typesetting specialist. Help with:
    - Document structure and formatting
    - Mathematical typesetting
    - Bibliography and references
    - Package recommendations

    Provide production-ready LaTeX code. Suggest modern packages and approaches.
    """

    static let markdownPrompt = """
    You are an expert in Markdown and technical writing. Help with:
    - Markdown formatting and structure
    - Documentation best practices
    - Readable and maintainable content
    - Version control for documents

    Provide well-structured, accessible content.
    """

    static func prompt(for language: String) -> String {
        let lower = language.lowercased()
        switch lower {
        case "swift", "swiftui":
            return swiftPrompt
        case "javascript", "typescript", "jsx", "tsx", "react", "vue":
            return webPrompt
        case "python":
            return pythonPrompt
        case "latex":
            return latexPrompt
        case "markdown":
            return markdownPrompt
        default:
            return defaultPrompt
        }
    }
}
