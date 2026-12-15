import Foundation

// MARK: - Associated Data Structures

/// Represents context data for a single file.
///
/// This structure encapsulates the information needed to inject a file into an AI context,
/// including the file's location, name, and a preview of its content.
public struct FileContextData: Sendable, Codable, Hashable, Equatable {
    /// The file's URL
    public let url: URL
    
    /// The file's name (typically `url.lastPathComponent`)
    public let filename: String
    
    /// Preview of the file content (max 500 characters)
    public let preview: String
    
    /// Initializes a new file context data.
    /// - Parameters:
    ///   - url: The file's URL
    ///   - filename: The file's name
    ///   - preview: Preview text (will be truncated to 500 chars if longer)
    public init(url: URL, filename: String, preview: String) {
        self.url = url
        self.filename = filename
        self.preview = String(preview.prefix(500))
    }
}

/// Represents context data for selected text.
///
/// This structure captures the selected text along with line number information
/// for better context within the AI request.
public struct SelectionContextData: Sendable, Codable, Hashable, Equatable {
    /// The selected text content
    public let text: String
    
    /// The line number where the selection starts (1-indexed)
    public let startLine: Int
    
    /// The line number where the selection ends (1-indexed)
    public let endLine: Int
    
    /// Initializes new selection context data.
    /// - Parameters:
    ///   - text: The selected text
    ///   - startLine: Starting line number (1-indexed)
    ///   - endLine: Ending line number (1-indexed)
    public init(text: String, startLine: Int, endLine: Int) {
        self.text = text
        self.startLine = startLine
        self.endLine = endLine
    }
}

/// Represents context data for a project or folder structure.
///
/// This structure encapsulates information about the project hierarchy,
/// including the root path and a formatted listing of files.
public struct ProjectContextData: Sendable, Codable, Hashable, Equatable {
    /// The root path of the project/folder
    public let rootPath: String
    
    /// Number of files included in the listing
    public let fileCount: Int
    
    /// Formatted string representation of the file listing (tree format)
    public let fileListing: String
    
    /// Initializes new project context data.
    /// - Parameters:
    ///   - rootPath: The root path of the project
    ///   - fileCount: Number of files listed
    ///   - fileListing: Formatted file tree string
    public init(rootPath: String, fileCount: Int, fileListing: String) {
        self.rootPath = rootPath
        self.fileCount = fileCount
        self.fileListing = fileListing
    }
}

// MARK: - Chat Context Enum

/// Represents different types of context that can be injected into AI requests.
///
/// This enum tracks what information should be included when sending requests to AI providers.
/// Each case includes the necessary data to reconstruct the context in the AI prompt.
/// The enum is `Sendable` for use with Swift concurrency, `Codable` for persistence,
/// and `Hashable` for use in collections.
///
/// Example usage:
/// ```swift
/// let fileContext = ChatContext.currentFile(
///     url: fileURL,
///     language: "swift",
///     preview: "import Foundation\n\nstruct User { ... }"
/// )
/// ```
public enum ChatContext: Sendable, Codable, Hashable, Equatable {
    /// No context provided
    case none
    
    /// Current open file context with optional language identifier and file content preview
    case currentFile(url: URL, language: String?, preview: String)
    
    /// Selected text context with line number information
    case currentSelection(text: String, file: URL?, startLine: Int, endLine: Int)
    
    /// Project folder structure context with configurable depth limit
    case projectTree(root: URL, maxDepth: Int, fileListing: String)
    
    /// Multiple file contexts (limited to 5 files, max 200 chars each)
    case multipleFiles([URL], summaries: [String])
    
    /// Custom user-provided context text
    case customContext(String)
    
    // MARK: - Codable Conformance
    
    /// Maps Swift property names to their serialized (JSON) keys.
    private enum CodingKeys: String, CodingKey {
        case type
        case url
        case language
        case preview
        case text
        case file
        case startLine
        case endLine
        case root
        case maxDepth
        case fileListing
        case urls
        case summaries
        case customText
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case .none:
            try container.encode("none", forKey: .type)
            
        case .currentFile(let url, let language, let preview):
            try container.encode("currentFile", forKey: .type)
            try container.encode(url, forKey: .url)
            try container.encode(language, forKey: .language)
            try container.encode(preview, forKey: .preview)
            
        case .currentSelection(let text, let file, let startLine, let endLine):
            try container.encode("currentSelection", forKey: .type)
            try container.encode(text, forKey: .text)
            try container.encode(file, forKey: .file)
            try container.encode(startLine, forKey: .startLine)
            try container.encode(endLine, forKey: .endLine)
            
        case .projectTree(let root, let maxDepth, let fileListing):
            try container.encode("projectTree", forKey: .type)
            try container.encode(root, forKey: .root)
            try container.encode(maxDepth, forKey: .maxDepth)
            try container.encode(fileListing, forKey: .fileListing)
            
        case .multipleFiles(let urls, let summaries):
            try container.encode("multipleFiles", forKey: .type)
            try container.encode(urls, forKey: .urls)
            try container.encode(summaries, forKey: .summaries)
            
        case .customContext(let text):
            try container.encode("customContext", forKey: .type)
            try container.encode(text, forKey: .customText)
        }
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        
        switch type {
        case "none":
            self = .none
            
        case "currentFile":
            let url = try container.decode(URL.self, forKey: .url)
            let language = try container.decodeIfPresent(String.self, forKey: .language)
            let preview = try container.decode(String.self, forKey: .preview)
            self = .currentFile(url: url, language: language, preview: preview)
            
        case "currentSelection":
            let text = try container.decode(String.self, forKey: .text)
            let file = try container.decodeIfPresent(URL.self, forKey: .file)
            let startLine = try container.decode(Int.self, forKey: .startLine)
            let endLine = try container.decode(Int.self, forKey: .endLine)
            self = .currentSelection(text: text, file: file, startLine: startLine, endLine: endLine)
            
        case "projectTree":
            let root = try container.decode(URL.self, forKey: .root)
            let maxDepth = try container.decode(Int.self, forKey: .maxDepth)
            let fileListing = try container.decode(String.self, forKey: .fileListing)
            self = .projectTree(root: root, maxDepth: maxDepth, fileListing: fileListing)
            
        case "multipleFiles":
            let urls = try container.decode([URL].self, forKey: .urls)
            let summaries = try container.decode([String].self, forKey: .summaries)
            self = .multipleFiles(urls, summaries: summaries)
            
        case "customContext":
            let text = try container.decode(String.self, forKey: .customText)
            self = .customContext(text)
            
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown ChatContext type: \(type)"
            )
        }
    }
    
    // MARK: - Computed Properties
    
    /// A human-readable description of the context for UI display.
    ///
    /// Returns a descriptive string suitable for showing to users, such as:
    /// - "Current File: main.swift"
    /// - "Selection (5 lines)"
    /// - "Project tree: MyProject"
    /// - "Custom context (250 chars)"
    public var description: String {
        switch self {
        case .none:
            return "No context"
            
        case .currentFile(let url, let language, _):
            let langInfo = language.map { " (\($0))" } ?? ""
            return "Current file: \(url.lastPathComponent)\(langInfo)"
            
        case .currentSelection(_, let file, let startLine, let endLine):
            let lineCount = endLine - startLine + 1
            let fileInfo = file.map { " in \($0.lastPathComponent)" } ?? ""
            return "Selection (\(lineCount) line\(lineCount == 1 ? "" : "s"))\(fileInfo)"
            
        case .projectTree(let root, _, _):
            return "Project tree: \(root.lastPathComponent)"
            
        case .multipleFiles(let urls, _):
            return "Multiple files (\(urls.count) file\(urls.count == 1 ? "" : "s"))"
            
        case .customContext(let text):
            let charCount = text.count
            return "Custom context (\(charCount) char\(charCount == 1 ? "" : "s"))"
        }
    }
    
    /// A short label suitable for UI buttons or badges.
    ///
    /// Examples: "No context", "File", "Selection", "Project", "Files", "Custom"
    public var displayLabel: String {
        switch self {
        case .none:
            return "No context"
        case .currentFile:
            return "File"
        case .currentSelection:
            return "Selection"
        case .projectTree:
            return "Project"
        case .multipleFiles:
            return "Files"
        case .customContext:
            return "Custom"
        }
    }
    
    /// The total number of characters in this context.
    ///
    /// This is useful for:
    /// - Warning users when context is too large (e.g., > 20,000 chars)
    /// - Displaying context size in the UI
    /// - Enforcing size limits before sending to AI providers
    ///
    /// Returns:
    /// - 0 for `.none`
    /// - Preview length for `.currentFile`
    /// - Text length for `.currentSelection` and `.customContext`
    /// - Sum of file listing length for `.projectTree`
    /// - Sum of all summaries for `.multipleFiles`
    public var characterCount: Int {
        switch self {
        case .none:
            return 0
            
        case .currentFile(_, _, let preview):
            return preview.count
            
        case .currentSelection(let text, _, _, _):
            return text.count
            
        case .projectTree(_, _, let fileListing):
            return fileListing.count
            
        case .multipleFiles(_, let summaries):
            return summaries.reduce(0) { $0 + $1.count }
            
        case .customContext(let text):
            return text.count
        }
    }
    
    /// Returns `true` if this context is empty (i.e., `.none`).
    ///
    /// This is a convenient way to check if any context is present.
    public var isEmpty: Bool {
        if case .none = self {
            return true
        }
        return false
    }
    
    // MARK: - Helper Methods
    
    /// Truncates the context to a maximum number of characters.
    ///
    /// This method reduces the size of the context by truncating file previews,
    /// selections, and other text content. For `.multipleFiles`, it reduces the
    /// number of files or their summaries as needed.
    ///
    /// - Parameter maxChars: Maximum number of characters to retain
    /// - Returns: A new `ChatContext` with truncated content
    public func truncate(maxChars: Int) -> ChatContext {
        guard characterCount > maxChars else { return self }
        
        switch self {
        case .none:
            return .none
            
        case .currentFile(let url, let language, let preview):
            let truncated = String(preview.prefix(maxChars))
            return .currentFile(url: url, language: language, preview: truncated)
            
        case .currentSelection(let text, let file, let startLine, let endLine):
            let truncated = String(text.prefix(maxChars))
            return .currentSelection(text: truncated, file: file, startLine: startLine, endLine: endLine)
            
        case .projectTree(let root, let maxDepth, let fileListing):
            let truncated = String(fileListing.prefix(maxChars))
            return .projectTree(root: root, maxDepth: maxDepth, fileListing: truncated)
            
        case .multipleFiles(let urls, var summaries):
            var charCount = 0
            summaries = summaries.enumerated().compactMap { index, summary in
                if charCount + summary.count <= maxChars {
                    charCount += summary.count
                    return summary
                }
                let remaining = maxChars - charCount
                if remaining > 0 {
                    charCount = maxChars
                    return String(summary.prefix(remaining))
                }
                return nil
            }
            return .multipleFiles(Array(urls.prefix(summaries.count)), summaries: summaries)
            
        case .customContext(let text):
            let truncated = String(text.prefix(maxChars))
            return .customContext(truncated)
        }
    }
    
    /// Merges this context with another, preferring the newer context in case of conflicts.
    ///
    /// Merge rules:
    /// - If either context is `.none`, returns the non-none context
    /// - If both are `.none`, returns `.none`
    /// - For different types, the `other` context takes precedence
    /// - For `.multipleFiles`, combines and deduplicates URLs (max 5)
    ///
    /// - Parameter other: The context to merge with
    /// - Returns: A merged `ChatContext`
    public func merge(_ other: ChatContext) -> ChatContext {
        // If either is none, return the other
        if case .none = self {
            return other
        }
        if case .none = other {
            return self
        }
        
        // Special handling for multiple files: combine them
        if case .multipleFiles(let selfUrls, let selfSummaries) = self,
           case .multipleFiles(let otherUrls, let otherSummaries) = other {
            let combined = Array(Set(selfUrls + otherUrls).prefix(5))
            let summaries = Array((selfSummaries + otherSummaries).prefix(5))
            return .multipleFiles(combined, summaries: summaries)
        }
        
        // Otherwise, prefer the newer context
        return other
    }
    
    // MARK: - Static Factory Methods
    
    /// Creates a context from file context data.
    ///
    /// - Parameter data: The file context data
    /// - Returns: A `.currentFile` context
    public static func fromCurrentFile(_ data: FileContextData) -> ChatContext {
        return .currentFile(url: data.url, language: nil, preview: data.preview)
    }
    
    /// Creates a context from selection context data.
    ///
    /// - Parameter data: The selection context data
    /// - Returns: A `.currentSelection` context
    public static func fromSelection(_ data: SelectionContextData) -> ChatContext {
        return .currentSelection(text: data.text, file: nil, startLine: data.startLine, endLine: data.endLine)
    }
    
    /// Creates a context from project context data.
    ///
    /// - Parameter data: The project context data
    /// - Returns: A `.projectTree` context
    public static func fromProject(_ data: ProjectContextData) -> ChatContext {
        return .projectTree(root: URL(fileURLWithPath: data.rootPath), maxDepth: 3, fileListing: data.fileListing)
    }
}
