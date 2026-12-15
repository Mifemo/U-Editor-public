import Foundation
import os

// MARK: - System Prompt Structure

/// Represents a system prompt for guiding AI model behavior.
/// System prompts are instructions that define the AI's expertise context and communication style.
///
/// Example:
/// ```swift
/// let swiftPrompt = SystemPrompts.prompt(for: .swift, provider: .claude)
/// let filled = SystemPrompts.fillTemplate(swiftPrompt, variables: [
///     "language": "Swift",
///     "project": "MyApp"
/// ])
/// ```
public struct SystemPrompt: Codable, Sendable {
    /// Unique identifier for the prompt (e.g., "swift_expert", "explain_code")
    public let id: String
    
    /// Display name suitable for UI menus (e.g., "Swift Expert")
    public let displayName: String
    
    /// Brief description for dropdown/tooltip (e.g., "Expert in Swift and iOS development")
    public let description: String
    
    /// Provider-specific variant (nil = works for all providers)
    public let provider: AIProvider?
    
    /// The actual system prompt text with optional template variables
    public let content: String
    
    /// Version string for tracking updates (e.g., "1.0", "1.1", "2.0")
    public let version: String
    
    /// Tags for filtering and search (e.g., ["swift", "mobile", "recommended"])
    public let tags: [String]
    
    /// Template variables used in content (e.g., ["language", "filename", "project"])
    public let variables: [String]
    
    /// Optional changelog describing changes in this version
    public let changelog: String?
    
    public init(
        id: String,
        displayName: String,
        description: String,
        provider: AIProvider? = nil,
        content: String,
        version: String = "1.0",
        tags: [String] = [],
        variables: [String] = [],
        changelog: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.provider = provider
        self.content = content
        self.version = version
        self.tags = tags
        self.variables = variables
        self.changelog = changelog
    }
    
    // MARK: - Codable Conformance
    
    /// Maps Swift property names to their serialized (JSON) keys.
    private enum CodingKeys: String, CodingKey {
        case id, displayName, description, provider, content, version, tags, variables, changelog
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(description, forKey: .description)
        try container.encode(provider?.rawValue, forKey: .provider)
        try container.encode(content, forKey: .content)
        try container.encode(version, forKey: .version)
        try container.encode(tags, forKey: .tags)
        try container.encode(variables, forKey: .variables)
        try container.encode(changelog, forKey: .changelog)
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        displayName = try container.decode(String.self, forKey: .displayName)
        description = try container.decode(String.self, forKey: .description)
        let providerString = try container.decodeIfPresent(String.self, forKey: .provider)
        provider = providerString.flatMap { AIProvider(rawValue: $0) }
        content = try container.decode(String.self, forKey: .content)
        version = try container.decode(String.self, forKey: .version)
        tags = try container.decode([String].self, forKey: .tags)
        variables = try container.decode([String].self, forKey: .variables)
        changelog = try container.decodeIfPresent(String.self, forKey: .changelog)
    }
}

// MARK: - Use Case Enum

/// Predefined use cases for system prompts.
/// Each use case has a corresponding system prompt library entry.
public enum UseCase: String, CaseIterable, Sendable {
    /// General-purpose coding assistant
    case general
    
    /// Swift development expert
    case swift
    
    /// SwiftUI expert
    case swiftui
    
    /// Web development (JavaScript/TypeScript/CSS)
    case webDevelopment
    
    /// Python development expert
    case python
    
    /// LaTeX and Markdown documentation expert
    case latexDocumentation
    
    /// Data analysis with Pandas/NumPy
    case dataAnalysis
    
    /// Game development expert
    case gamedev
    
    /// C++ systems programming expert
    case cpp
    
    /// Code explanation specialist
    case explain
    
    /// Code refactoring specialist
    case refactor
    
    /// Unit test generation specialist
    case test
    
    var displayName: String {
        switch self {
        case .general: return "General Assistant"
        case .swift: return "Swift Expert"
        case .swiftui: return "SwiftUI Expert"
        case .webDevelopment: return "Web Development"
        case .python: return "Python Expert"
        case .latexDocumentation: return "LaTeX & Markdown"
        case .dataAnalysis: return "Data Analysis"
        case .gamedev: return "Game Development"
        case .cpp: return "C++ Systems"
        case .explain: return "Code Explanation"
        case .refactor: return "Code Refactoring"
        case .test: return "Test Generation"
        }
    }
}
