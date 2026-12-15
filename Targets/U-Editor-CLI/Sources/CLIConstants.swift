import Foundation

/// Constants used throughout the U-Editor CLI
enum CLIConstants {
    /// CLI version matching the package version
    static let VERSION = "0.3.0"  // also the app version (Scripts/build-macos-app.sh reads it)
    
    /// CLI command name
    static let NAME = "u-editor"
    
    /// Supported programming languages for formatting and parsing
    static let SUPPORTED_LANGUAGES: [String] = [
        "swift",
        "python",
        "javascript",
        "typescript",
        "golang",
        "rust",
        "cpp",
        "c",
        "java",
        "kotlin",
        "csharp",
        "ruby",
        "php",
        "shell",
        "markdown",
        "json",
        "yaml",
        "xml",
        "html",
        "css",
    ]
    
    /// Default timeout for CLI operations in seconds
    static let DEFAULT_TIMEOUT_SECONDS: Int = 30
    
    /// Maximum file size for parsing (100 MB)
    /// Enforced by `DocumentService` before reading a file.
    static let MAX_FILE_SIZE_BYTES: Int = 100 * 1024 * 1024
    
    /// Default output buffer size
    static let DEFAULT_BUFFER_SIZE: Int = 8192
}
