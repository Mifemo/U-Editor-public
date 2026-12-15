import Foundation

// MARK: - Build Service Models

/// Represents the result of a build operation
struct BuildResult: Codable, Sendable {
    let success: Bool
    let output: String
    let errors: [CompilerError]
    let warnings: [CompilerWarning]
    let duration: TimeInterval
    let exitCode: Int32
}

/// Represents a compiler error
struct CompilerError: Codable, Sendable {
    let file: String
    let line: Int
    let column: Int
    let message: String
    let severity: String
}

/// Represents a compiler warning
struct CompilerWarning: Codable, Sendable {
    let file: String
    let line: Int
    let message: String
}

// MARK: - Project Service Models

/// Contains metadata about a project
struct ProjectInfo: Codable, Sendable {
    let name: String
    let path: String
    let targets: [String]
    let swiftVersion: String?
}

// MARK: - Formatter Service Models

/// Represents the result of a code formatting operation
struct FormatResult: Codable, Sendable {
    let original: String
    let formatted: String
    let changed: Bool
    let diff: String?
    let language: String
    let duration: TimeInterval
}

// MARK: - Scaffold Service Models

/// Represents the result of a scaffold operation
struct ScaffoldResult: Codable, Sendable {
    let type: String
    let name: String
    let language: String
    let filesCreated: [String]
    let directory: String
}

/// Represents a scaffold template
struct ScaffoldTemplate: Codable, Sendable {
    let type: String
    let language: String
    let files: [TemplateFile]
}

/// Represents a template file within a scaffold template
struct TemplateFile: Codable, Sendable {
    let path: String
    let content: String
    let isExecutable: Bool

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case path
        case content
        case isExecutable = "is_executable"
    }

    init(path: String, content: String, isExecutable: Bool = false) {
        self.path = path
        self.content = content
        self.isExecutable = isExecutable
    }
}

// MARK: - Export Service Models

/// Represents the result of an export operation
struct ExportResult: Codable, Sendable {
    let inputPath: String
    let outputPath: String?
    let inputFormat: String
    let outputFormat: String
    let bytesRead: Int
    let bytesWritten: Int
    let duration: TimeInterval

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case inputPath = "input_path"
        case outputPath = "output_path"
        case inputFormat = "input_format"
        case outputFormat = "output_format"
        case bytesRead = "bytes_read"
        case bytesWritten = "bytes_written"
        case duration
    }
}

// MARK: - Parse Service Models

/// Represents the result of a parse operation
struct ParseResult: Codable, Sendable {
    let filePath: String
    let format: String
    let ast: DocumentAST
    let stats: ParseStatistics

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case filePath = "file_path"
        case format
        case ast
        case stats
    }
}

/// Represents the Abstract Syntax Tree of a document
struct DocumentAST: Codable, Sendable {
    let type: String
    let root: ASTNode
}

/// Represents a node in the Abstract Syntax Tree
struct ASTNode: Codable, Sendable {
    let kind: String
    let content: String?
    let children: [ASTNode]?
    let metadata: [String: String]?
}

/// Contains statistics about a parsed document
struct ParseStatistics: Codable, Sendable {
    let lines: Int
    let words: Int
    let characters: Int
    let headings: Int
    let codeBlocks: Int
    let links: Int

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case lines
        case words
        case characters
        case headings
        case codeBlocks = "code_blocks"
        case links
    }
}

// MARK: - Batch Operations Models

/// Represents the result of a single file batch operation
struct ProcessResult: Codable, Sendable {
    let filePath: String
    let success: Bool
    let error: String?
    let outputPath: String?
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case filePath = "file_path"
        case success
        case error
        case outputPath = "output_path"
    }
}

/// Represents a batch operation
enum BatchOperation: Sendable {
    case format(language: String, inPlace: Bool)
    case export(sourceFormat: String, targetFormat: String)
}

/// Progress update for batch operations
struct BatchProgress: Sendable {
    let filesProcessed: Int
    let totalFiles: Int
    let currentFile: String
    let percentage: Double
}

// MARK: - Template Models

/// Represents a project template
struct ProjectTemplate: Codable, Sendable {
    let name: String
    let description: String?
    let language: String
    let files: [TemplateFile]
}

/// Represents a file template
struct FileTemplate: Codable, Sendable {
    let name: String
    let language: String
    let fileExtension: String
    let content: String
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case name
        case language
        case fileExtension = "extension"
        case content
    }
}
