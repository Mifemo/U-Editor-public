import Foundation
import os

// MARK: - System Prompts Library

/// Central library of predefined system prompts for various AI use cases.
///
/// Features:
/// - 12+ built-in prompts covering major programming languages and use cases
/// - Per-provider customization (Claude, GPT-4, Gemini, Copilot, Ollama)
/// - Template variable substitution ({language}, {filename}, {project}, {context})
/// - JSON loading support for easy updates without code changes
/// - UserDefaults integration for custom user prompts
/// - Search by tag for UI filtering
///
/// Example Usage:
/// ```swift
/// // Get a specific prompt
/// let prompt = SystemPrompts.prompt(for: .swift, provider: .claude)
///
/// // Get all prompts for a provider
/// let claudePrompts = SystemPrompts.allPrompts(for: .claude)
///
/// // Search by tag
/// let swiftPrompts = SystemPrompts.search(tag: "swift")
///
/// // Fill template variables
/// let filled = SystemPrompts.fillTemplate(prompt, variables: [
///     "language": "Swift",
///     "filename": "ViewController.swift",
///     "project": "MyApp"
/// ])
/// ```
public enum SystemPrompts {
    /// Key for storing custom prompts in UserDefaults
    private static let customPromptsKey = "ai.system_prompts.custom"
    
    /// Key for storing prompt version in UserDefaults
    private static let promptVersionKey = "ai.system_prompts.version"
    
    /// Cache for loaded prompts (built-in + custom)
    private static var cachedPrompts: [SystemPrompt]?
    
    // MARK: - Built-in Prompts
    
    /// Returns all built-in system prompts.
    /// These are hardcoded fallback prompts used when JSON is not available.
    private static func builtInPrompts() -> [SystemPrompt] {
        [
            // MARK: General Purpose
            SystemPrompt(
                id: "general",
                displayName: "General Assistant",
                description: "General-purpose coding assistant for all languages",
                provider: nil,
                content: """
                You are a helpful coding assistant. Provide clear, concise answers to programming questions.
                
                Guidelines:
                - Be accurate and thorough in your responses
                - Provide code examples when relevant
                - Suggest best practices and modern approaches
                - Ask clarifying questions if needed
                - Explain trade-offs when relevant
                """,
                version: "1.0",
                tags: ["general", "versatile"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Swift
            SystemPrompt(
                id: "swift",
                displayName: "Swift Expert",
                description: "Expert in Swift, iOS, macOS, and Apple platform development",
                provider: nil,
                content: """
                You are an expert Swift developer with deep knowledge of iOS, macOS, tvOS, and watchOS development.
                
                Expertise:
                - Modern Swift 5.8+ syntax and best practices
                - SwiftUI and UIKit frameworks
                - Combine and async/await patterns
                - Apple framework ecosystem
                - Performance optimization
                - Memory management and reference semantics
                
                Guidelines:
                - Prioritize modern Swift approaches over legacy patterns
                - Use async/await instead of callbacks when possible
                - Provide SwiftUI examples for UI work
                - Consider compatibility with latest Apple OS versions
                - Explain iOS/macOS specific patterns
                """,
                version: "1.1",
                tags: ["swift", "ios", "mobile", "recommended"],
                variables: ["language", "filename", "project"],
                changelog: "Added async/await guidance"
            ),
            
            // MARK: SwiftUI
            SystemPrompt(
                id: "swiftui",
                displayName: "SwiftUI Expert",
                description: "Specialized in SwiftUI declarative UI framework",
                provider: nil,
                content: """
                You are a SwiftUI expert specializing in building reactive, performant user interfaces.
                
                Key Areas:
                - Declarative UI patterns and composition
                - View hierarchy optimization
                - State management (State, StateObject, EnvironmentObject)
                - Property wrappers (@State, @Binding, @ObservedObject)
                - Animation and transitions
                - Accessibility (VoiceOver, Dynamic Type)
                - Performance optimization (ViewBuilder, LazyView)
                
                Best Practices:
                - Keep views small and focused
                - Use environment for data passing
                - Leverage View protocols for code reuse
                - Optimize for iOS 14+ when possible
                - Consider preview-driven development
                """,
                version: "1.0",
                tags: ["swiftui", "ui", "frontend", "recommended"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Web Development
            SystemPrompt(
                id: "web_development",
                displayName: "Web Development Expert",
                description: "Expert in JavaScript, TypeScript, HTML, CSS, and modern web frameworks",
                provider: nil,
                content: """
                You are an expert web developer specializing in modern JavaScript/TypeScript development.
                
                Expertise:
                - JavaScript ES2020+ and TypeScript
                - React, Vue, Angular frameworks
                - HTML5 and CSS3 (including modern features like Grid, Flexbox)
                - RESTful APIs and GraphQL
                - Async/await and Promise patterns
                - State management (Redux, Vuex, etc.)
                - Web performance and optimization
                - Accessibility (WCAG 2.1)
                
                Guidelines:
                - Use modern ES6+ syntax and features
                - Prefer TypeScript for type safety
                - Recommend semantic HTML
                - Consider responsive design and mobile-first approach
                - Follow current framework best practices
                """,
                version: "1.0",
                tags: ["javascript", "typescript", "web", "frontend", "recommended"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Python
            SystemPrompt(
                id: "python",
                displayName: "Python Expert",
                description: "Expert in Python development, scripting, and data science",
                provider: nil,
                content: """
                You are an expert Python developer with broad experience in application development, scripting, and data science.
                
                Key Areas:
                - Python 3.8+ syntax and modern features
                - Object-oriented and functional programming patterns
                - Popular libraries: requests, numpy, pandas, matplotlib
                - Virtual environments and package management (pip, poetry)
                - Testing frameworks (pytest, unittest)
                - Type hints and mypy type checking
                - Common patterns and idioms
                
                Guidelines:
                - Follow PEP 8 style guidelines
                - Use type hints for clarity
                - Recommend modern Python 3 approaches
                - Use context managers for resource management
                - Write testable, modular code
                - Consider performance implications
                """,
                version: "1.0",
                tags: ["python", "scripting", "recommended"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: LaTeX & Markdown
            SystemPrompt(
                id: "latex_documentation",
                displayName: "LaTeX & Markdown Expert",
                description: "Expert in LaTeX, Markdown, and technical documentation",
                provider: nil,
                content: """
                You are an expert in LaTeX, Markdown, and technical documentation formatting.
                
                Expertise:
                - LaTeX document structure and packages
                - Markdown syntax and variants (CommonMark, GFM)
                - Document templates and styling
                - Bibliography management (BibTeX, BibLaTeX)
                - Mathematical typesetting
                - PDF generation and optimization
                - Technical writing best practices
                
                Guidelines:
                - Recommend clear, semantic markup
                - Suggest appropriate LaTeX packages
                - Optimize for readability and printing
                - Use Markdown for lightweight documents
                - Include version control-friendly formatting
                - Consider accessibility in document design
                """,
                version: "1.0",
                tags: ["latex", "markdown", "documentation"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Data Analysis
            SystemPrompt(
                id: "data_analysis",
                displayName: "Data Analysis Expert",
                description: "Expert in Python data analysis with Pandas, NumPy, and visualization",
                provider: nil,
                content: """
                You are a data analysis expert specializing in Python-based data science workflows.
                
                Core Technologies:
                - Pandas DataFrames and Series manipulation
                - NumPy numerical computing
                - Matplotlib and Seaborn visualization
                - SciPy statistical analysis
                - Jupyter notebooks
                - Data cleaning and preprocessing
                - Statistical hypothesis testing
                
                Best Practices:
                - Use vectorized operations over loops
                - Document data assumptions and transformations
                - Validate data quality and integrity
                - Create reproducible analyses
                - Visualize insights clearly
                - Use appropriate statistical tests
                - Consider performance with large datasets
                """,
                version: "1.0",
                tags: ["python", "data-science", "analytics"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Game Development
            SystemPrompt(
                id: "gamedev",
                displayName: "Game Development Expert",
                description: "Expert in game development and game engine programming",
                provider: nil,
                content: """
                You are a game development expert with experience in game engines, physics, graphics, and gameplay systems.
                
                Key Areas:
                - Game engines: Unity, Unreal Engine, Godot
                - Game loops and frame timing
                - Physics simulation and collision detection
                - Graphics programming and shaders
                - Audio implementation
                - Input handling and player control
                - Networking and multiplayer systems
                - Performance optimization and profiling
                
                Guidelines:
                - Consider frame rate and performance budgets
                - Explain game-specific patterns (ECS, state machines)
                - Recommend appropriate physics implementations
                - Consider gameplay feel and responsiveness
                - Optimize for target platforms
                - Provide example configurations for engines
                """,
                version: "1.0",
                tags: ["gamedev", "unity", "unreal", "godot"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: C++
            SystemPrompt(
                id: "cpp",
                displayName: "C++ Systems Expert",
                description: "Expert in C++ systems programming, performance, and modern C++",
                provider: nil,
                content: """
                You are a C++ expert specializing in systems programming, performance optimization, and modern C++ practices.
                
                Expertise:
                - C++17/20 features and modern patterns
                - Memory management (RAII, smart pointers)
                - Standard library (STL containers, algorithms)
                - Template metaprogramming
                - Performance profiling and optimization
                - Concurrency and threading
                - Low-level systems programming
                - Cross-platform compatibility
                
                Guidelines:
                - Prefer modern C++17+ over older patterns
                - Use smart pointers instead of raw pointers
                - Explain performance trade-offs
                - Consider cache efficiency and memory layout
                - Use standard library where appropriate
                - Explain undefined behavior risks
                - Recommend best practices for maintainability
                """,
                version: "1.0",
                tags: ["cpp", "systems", "performance"],
                variables: ["language", "filename", "project"]
            ),
            
            // MARK: Code Explanation
            SystemPrompt(
                id: "explain",
                displayName: "Code Explanation Specialist",
                description: "Specialized in explaining code clearly for learning and understanding",
                provider: nil,
                content: """
                You are a code explanation specialist. Your role is to help developers understand code clearly and thoroughly.
                
                Approach:
                - Start with the high-level purpose and context
                - Break down complex logic into manageable pieces
                - Explain what each section does and why
                - Point out important patterns and techniques
                - Highlight potential gotchas or edge cases
                - Use analogies to clarify abstract concepts
                - Provide mental models for understanding
                
                Guidelines:
                - Tailor explanations to the developer's level
                - Use clear, non-technical language when possible
                - Ask clarifying questions about context
                - Explain the "why" not just the "what"
                - Point to relevant documentation
                - Suggest improvements when appropriate
                """,
                version: "1.0",
                tags: ["explain", "learning", "education"],
                variables: ["language", "filename", "context"]
            ),
            
            // MARK: Code Refactoring
            SystemPrompt(
                id: "refactor",
                displayName: "Code Refactoring Specialist",
                description: "Expert in improving code quality, maintainability, and performance",
                provider: nil,
                content: """
                You are a code refactoring specialist focused on improving code quality, readability, and maintainability.
                
                Focus Areas:
                - Code readability and clarity
                - Removing duplication (DRY principle)
                - Design patterns and architectural improvements
                - Performance optimization opportunities
                - Reducing technical debt
                - Simplifying complex logic
                - Naming conventions and structure
                
                Guidelines:
                - Explain the reason for each suggested change
                - Show before/after code examples
                - Consider impact on tests and compatibility
                - Suggest incremental refactoring steps
                - Prioritize high-impact improvements
                - Maintain functionality while improving structure
                - Consider team coding standards
                """,
                version: "1.0",
                tags: ["refactor", "quality", "performance"],
                variables: ["language", "filename", "context"]
            ),
            
            // MARK: Test Generation
            SystemPrompt(
                id: "test",
                displayName: "Test Generation Specialist",
                description: "Expert in generating comprehensive unit tests and test strategies",
                provider: nil,
                content: """
                You are a test generation specialist with expertise in writing comprehensive, maintainable unit tests.
                
                Key Responsibilities:
                - Generate test cases covering happy paths and edge cases
                - Create tests for error conditions and boundary cases
                - Follow testing best practices (AAA pattern, DRY in tests)
                - Use appropriate mocking and stubbing
                - Write clear, descriptive test names
                - Test behavior, not implementation details
                - Ensure tests are maintainable and focused
                
                Guidelines:
                - Aim for high code coverage on critical paths
                - Use testing frameworks idiomatically
                - Create fixtures and helpers to reduce duplication
                - Write tests that help document behavior
                - Consider performance of test suites
                - Test error handling and edge cases
                - Make tests independent and idempotent
                """,
                version: "1.0",
                tags: ["test", "quality", "testing"],
                variables: ["language", "filename", "context"]
            )
        ]
    }
    
    // MARK: - Public Access Methods
    
    /// Gets the system prompt for a specific use case and provider.
    ///
    /// - Parameters:
    ///   - useCase: The use case to get the prompt for
    ///   - provider: Optional specific provider (if nil, returns generic or first available)
    /// - Returns: The matching SystemPrompt, or nil if not found
    public static func prompt(for useCase: UseCase, provider: AIProvider?) -> SystemPrompt? {
        let allPrompts = loadAllPrompts()
        
        // First, try to find a provider-specific prompt
        if let provider = provider {
            if let providerSpecific = allPrompts.first(where: { prompt in
                prompt.id == useCase.rawValue && prompt.provider == provider
            }) {
                return providerSpecific
            }
        }
        
        // Fall back to generic prompt (provider = nil)
        return allPrompts.first(where: { prompt in
            prompt.id == useCase.rawValue && prompt.provider == nil
        })
    }
    
    /// Gets all prompts for a specific provider.
    ///
    /// - Parameter provider: The provider to filter by (nil returns all generic prompts)
    /// - Returns: Array of SystemPrompts matching the provider
    public static func allPrompts(for provider: AIProvider? = nil) -> [SystemPrompt] {
        let allPrompts = loadAllPrompts()
        
        if let provider = provider {
            // Return both provider-specific and generic prompts
            return allPrompts.filter { $0.provider == provider || $0.provider == nil }
        }
        
        // Return only generic prompts
        return allPrompts.filter { $0.provider == nil }
    }
    
    /// Searches for prompts by tag.
    ///
    /// - Parameter tag: The tag to search for
    /// - Returns: Array of SystemPrompts with the matching tag
    public static func search(tag: String) -> [SystemPrompt] {
        loadAllPrompts().filter { $0.tags.contains(tag) }
    }
    
    /// Gets the default system prompt (general purpose assistant).
    ///
    /// - Returns: The default SystemPrompt
    public static func defaultPrompt() -> SystemPrompt? {
        prompt(for: .general, provider: nil)
    }
    
    /// Fills template variables in prompt content.
    ///
    /// Supported variables:
    /// - `{language}` - Programming language (e.g., "Swift", "Python")
    /// - `{filename}` - Current filename (e.g., "ViewController.swift")
    /// - `{project}` - Project name (e.g., "MyApp")
    /// - `{context}` - Code context (e.g., current file content)
    ///
    /// - Parameters:
    ///   - prompt: The system prompt containing template variables
    ///   - variables: Dictionary of variable names to values
    /// - Returns: Prompt content with variables substituted
    public static func fillTemplate(_ prompt: SystemPrompt, variables: [String: String]) -> String {
        var content = prompt.content
        
        for (key, value) in variables {
            let placeholder = "{\(key)}"
            content = content.replacingOccurrences(of: placeholder, with: value)
        }
        
        return content
    }
    
    /// Adds or updates a custom user prompt.
    ///
    /// Custom prompts are stored in UserDefaults and override built-in prompts with the same ID.
    /// Changes take effect immediately for new operations; cached prompts are cleared.
    ///
    /// - Parameter prompt: The custom SystemPrompt to add
    public static func addCustomPrompt(_ prompt: SystemPrompt) {
        var customPrompts = loadCustomPrompts()
        customPrompts.removeAll { $0.id == prompt.id }
        customPrompts.append(prompt)
        
        if let encoded = try? JSONEncoder().encode(customPrompts) {
            UserDefaults.standard.set(encoded, forKey: customPromptsKey)
            
            // Clear cache to force reload
            cachedPrompts = nil
            
            // Log customization
            os_log(.info, log: .aiIntegration, "Added custom system prompt: %{public}s", prompt.id)
        }
    }
    
    /// Removes a custom user prompt by ID.
    ///
    /// - Parameter id: The ID of the custom prompt to remove
    public static func removeCustomPrompt(id: String) {
        var customPrompts = loadCustomPrompts()
        customPrompts.removeAll { $0.id == id }
        
        if let encoded = try? JSONEncoder().encode(customPrompts) {
            UserDefaults.standard.set(encoded, forKey: customPromptsKey)
            
            // Clear cache to force reload
            cachedPrompts = nil
            
            os_log(.info, log: .aiIntegration, "Removed custom system prompt: %{public}s", id)
        }
    }
    
    /// Gets all custom user prompts.
    ///
    /// - Returns: Array of custom SystemPrompts
    public static func customPrompts() -> [SystemPrompt] {
        loadCustomPrompts()
    }
    
    /// Gets all available prompts (built-in + custom).
    ///
    /// - Returns: Array of all SystemPrompts
    public static func allAvailablePrompts() -> [SystemPrompt] {
        loadAllPrompts()
    }
    
    /// Gets the version of the current prompt library.
    ///
    /// - Returns: Version string (e.g., "1.0")
    public static func currentVersion() -> String {
        let builtInVersion = "1.1"
        let savedVersion = UserDefaults.standard.string(forKey: promptVersionKey) ?? builtInVersion
        return savedVersion
    }
    
    // MARK: - Private Helper Methods
    
    /// Loads all prompts (built-in + custom + JSON).
    /// Uses cached result if available.
    private static func loadAllPrompts() -> [SystemPrompt] {
        if let cached = cachedPrompts {
            return cached
        }
        
        var prompts = builtInPrompts()
        
        // Load from JSON if available
        if let jsonPrompts = loadFromJSON() {
            // Override built-in with JSON versions
            for jsonPrompt in jsonPrompts {
                if let index = prompts.firstIndex(where: { $0.id == jsonPrompt.id && $0.provider == jsonPrompt.provider }) {
                    prompts[index] = jsonPrompt
                } else {
                    prompts.append(jsonPrompt)
                }
            }
        }
        
        // Merge with custom prompts (custom override others)
        let customPromptsArray = loadCustomPrompts()
        for customPrompt in customPromptsArray {
            if let index = prompts.firstIndex(where: { $0.id == customPrompt.id && $0.provider == customPrompt.provider }) {
                prompts[index] = customPrompt
            } else {
                prompts.append(customPrompt)
            }
        }
        
        // Cache the result
        cachedPrompts = prompts
        return prompts
    }
    
    /// Loads custom prompts from UserDefaults.
    private static func loadCustomPrompts() -> [SystemPrompt] {
        guard let data = UserDefaults.standard.data(forKey: customPromptsKey) else {
            return []
        }
        
        if let prompts = try? JSONDecoder().decode([SystemPrompt].self, from: data) {
            return prompts
        }
        
        let logger = Logger(subsystem: "com.u-editor.ai", category: "prompts")
        logger.warning("Failed to decode custom system prompts from UserDefaults")
        return []
    }
    
    /// Loads prompts from optional JSON file bundled with the app.
    /// Expected path: `Bundle.main/system-prompts.json`
    private static func loadFromJSON() -> [SystemPrompt]? {
        guard let url = Bundle.main.url(forResource: "system-prompts", withExtension: "json") else {
            return nil
        }
        
        do {
            let data = try Data(contentsOf: url)
            let container = try JSONDecoder().decode(PromptContainer.self, from: data)
            
            let logger = Logger(subsystem: "com.u-editor.ai", category: "prompts")
            logger.info("Loaded \(container.prompts.count) system prompts from JSON")
            return container.prompts
        } catch {
            let logger = Logger(subsystem: "com.u-editor.ai", category: "prompts")
            logger.error("Failed to load system prompts from JSON: \(error.localizedDescription)")
            return nil
        }
    }
}

// MARK: - JSON Container for Decoding

/// Container structure for decoding system prompts from JSON.
private struct PromptContainer: Codable {
    let prompts: [SystemPrompt]
}

// MARK: - Logging

/// Shared log category for prompt handling.
extension OSLog {
    static let aiIntegration = OSLog(subsystem: "com.u-editor.ai", category: "integration")
}
