import Foundation
import os.log

/// Formats and injects context into AI requests
/// Handles system prompts, user context, file content, and project structure
public struct ContextBuilder: Sendable {
    private static let logger = Logger(subsystem: "com.u-editor.ai", category: "ContextBuilder")
    
    private let characterLimit: Int
    
    /// Initialize with optional character limit (default 20k)
    public init(characterLimit: Int = 20_000) {
        self.characterLimit = max(1000, min(characterLimit, 100_000)) // Bounds: 1k-100k
    }
    
    // MARK: - System Prompt Building
    
    /// Build provider-specific system prompt
    /// - Parameter provider: AI provider (Claude, GPT-4, Gemini, etc)
    /// - Returns: Formatted system prompt string
    public func buildSystemPrompt(provider: AIProvider) -> String {
        let prompt = SystemPrompts.prompt(for: .general, provider: provider)
            ?? SystemPrompts.defaultPrompt()
            ?? SystemPrompt(id: "default", displayName: "Default", description: "Default prompt", content: "You are a helpful AI assistant.")
        return prompt.content
    }
    
    /// Build system prompt with custom use case
    /// - Parameters:
    ///   - useCase: Use case (swift, python, latexDocumentation, etc)
    ///   - provider: AI provider
    /// - Returns: Formatted system prompt
    public func buildSystemPrompt(useCase: UseCase, provider: AIProvider) -> String {
        let prompt = SystemPrompts.prompt(for: useCase, provider: provider)
            ?? SystemPrompts.defaultPrompt()
            ?? SystemPrompt(id: "default", displayName: "Default", description: "Default prompt", content: "You are a helpful AI assistant.")
        return prompt.content
    }
    
    // MARK: - User Context Building
    
    /// Build user context string from ChatContext
    /// Injects file content, selection, project tree, etc into the message
    /// - Parameters:
    ///   - context: ChatContext enum (file, selection, project, etc)
    ///   - editorState: Optional editor state for additional context
    /// - Returns: Formatted context string (truncated if needed)
    public func buildUserContext(
        context: ChatContext,
        editorState: ContextEditorState? = nil
    ) -> String {
        guard !context.isEmpty else { return "" }
        
        var parts: [String] = []
        
        switch context {
        case .none:
            return ""
            
        case .currentFile(let url, let language, let preview):
            let filename = url.lastPathComponent
            let content = formatFileContent(
                content: preview,
                filename: filename
            )
            parts.append(content)
            
        case .currentSelection(let text, let file, let startLine, let endLine):
            let formatted = formatSelection(
                text: text,
                file: file?.lastPathComponent ?? "unknown",
                startLine: startLine,
                endLine: endLine
            )
            parts.append(formatted)
            
        case .projectTree(let root, _, let fileListing):
            let formatted = formatProjectTree(
                root: root.lastPathComponent,
                listing: fileListing
            )
            parts.append(formatted)
            
        case .multipleFiles(let files, let summaries):
            for (idx, (file, summary)) in zip(files, summaries).enumerated() {
                parts.append("**File \(idx + 1): \(file.lastPathComponent)**")
                parts.append("```")
                parts.append(summary)
                parts.append("```")
            }
            
        case .customContext(let text):
            parts.append(text)
        }
        
        let combined = parts.joined(separator: "\n\n")
        return truncate(combined, toCharacterLimit: characterLimit)
    }
    
    // MARK: - File Context Building
    
    /// Build file content string with line numbers
    /// - Parameters:
    ///   - url: File URL
    ///   - maxLines: Maximum lines to include (default 50)
    /// - Returns: Formatted file content with line numbers
    public func buildFileContext(url: URL, maxLines: Int = 50) -> String {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let lines = content.components(separatedBy: .newlines)
            let truncatedLines = Array(lines.prefix(maxLines))
            
            var result = "**File: \(url.lastPathComponent)**\n```\n"
            for (idx, line) in truncatedLines.enumerated() {
                let lineNum = String(format: "%3d", idx + 1)
                result += "\(lineNum): \(line)\n"
            }
            result += "```"
            
            if lines.count > maxLines {
                result += "\n\n*(Truncated: \(lines.count - maxLines) more lines)*"
            }
            
            return result
        } catch {
            Self.logger.error("Failed to read file \(url.lastPathComponent): \(error)")
            return "*(Could not read file: \(url.lastPathComponent))*"
        }
    }
    
    // MARK: - Project Context Building
    
    /// Build project structure string
    /// - Parameters:
    ///   - root: Project root path
    ///   - maxFiles: Maximum files to list (default 50)
    ///   - maxDepth: Maximum directory depth (default 3)
    /// - Returns: Formatted project tree
    public func buildProjectContext(
        root: URL,
        maxFiles: Int = 50,
        maxDepth: Int = 3
    ) -> String {
        var result = "**Project Structure: \(root.lastPathComponent)**\n```\n"
        var fileCount = 0
        
        func buildTree(_ url: URL, prefix: String = "", depth: Int = 0) {
            guard depth < maxDepth && fileCount < maxFiles else { return }
            
            do {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey]
                )
                
                for item in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    guard fileCount < maxFiles else { break }
                    
                    let isDir = (try item.resourceValues(forKeys: [.isDirectoryKey]))
                        .isDirectory ?? false
                    let name = item.lastPathComponent
                    
                    if isDir {
                        result += "\(prefix)📁 \(name)/\n"
                        buildTree(item, prefix: prefix + "  ", depth: depth + 1)
                    } else {
                        result += "\(prefix)📄 \(name)\n"
                        fileCount += 1
                    }
                }
            } catch {
                Self.logger.warning("Could not read directory \(url.lastPathComponent)")
            }
        }
        
        buildTree(root)
        result += "```"
        
        if fileCount >= maxFiles {
            result += "\n\n*(Showing \(maxFiles) files)*"
        }
        
        return result
    }
    
    // MARK: - Utility Methods
    
    /// Truncate text to character limit, preserving word boundaries
    /// - Parameters:
    ///   - text: Original text
    ///   - limit: Character limit
    /// - Returns: Truncated text or original if under limit
    public func truncate(_ text: String, toCharacterLimit limit: Int) -> String {
        guard text.count > limit else { return text }
        
        let truncated = String(text.prefix(limit))
        if let lastSpace = truncated.lastIndex(of: " ") {
            return String(truncated[..<lastSpace]) + "\n\n*(Truncated)*"
        }
        return truncated + "\n*(Truncated)*"
    }
    
    /// Count estimated tokens (rough approximation)
    /// - Parameter text: Text to count
    /// - Returns: Estimated token count
    public static func estimateTokens(in text: String) -> Int {
        // Rough approximation: 1 character ≈ 1.3 tokens
        return Int(Double(text.count) * 1.3)
    }
    
    // MARK: - Private Formatters
    
    private func formatFileContent(content: String, filename: String) -> String {
        return """
        **Current File: \(filename)**
        ```
        \(content)
        ```
        """
    }
    
    private func formatSelection(
        text: String,
        file: String,
        startLine: Int,
        endLine: Int
    ) -> String {
        return """
        **Selection in \(file) (Lines \(startLine)-\(endLine))**
        ```
        \(text)
        ```
        """
    }
    
    private func formatProjectTree(
        root: String,
        listing: String
    ) -> String {
        return """
        **Project Structure: \(root)**
        
        ```
        \(listing)
        ```
        """
    }
}

// MARK: - EditorState Protocol (for future integration)

/// Protocol for editor state access during context building
public protocol ContextEditorState: Sendable {
    var currentFile: URL? { get }
    var selectedText: String? { get }
    var projectRoot: URL? { get }
    var openFiles: [URL] { get }
    /// Full text of the current file (the editor's buffer, including unsaved edits).
    var currentFileContent: String? { get }
    /// Language id of the current file (e.g. "swift").
    var currentLanguage: String? { get }
    /// 1-based line range of the selection, if known.
    var selectedLineRange: ClosedRange<Int>? { get }
}

public extension ContextEditorState {
    var currentFileContent: String? { nil }
    var currentLanguage: String? { nil }
    var selectedLineRange: ClosedRange<Int>? { nil }
}
