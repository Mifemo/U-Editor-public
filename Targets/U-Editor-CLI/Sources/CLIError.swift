import Foundation

/// All errors the CLI can surface to the user.
///
/// Each case carries enough context to render three levels of text: `errorDescription` (what happened),
/// `failureReason` (why) and `recoverySuggestion` (what to try). `exitCode()` maps cases to
/// process exit codes: `2` for usage errors (bad argument, bad format, unsupported language), `1` otherwise.
enum CLIError: Swift.Error, LocalizedError, CustomStringConvertible, Sendable {
    /// Used by ArgumentParser when it prints an error that reaches `main()`.
    var description: String { errorDescription ?? "Unknown error" }

    case buildFailed(message: String)
    case formatError(message: String)
    case scaffoldError(message: String)
    case exportError(message: String)
    case parseError(message: String)
    case invalidArgument(message: String)
    case fileNotFound(path: String)
    case fileAccessDenied(path: String)
    case invalidFormat(format: String)
    case processError(code: Int32, stderr: String)
    case unsupportedLanguage(language: String)
    case networkError(statusCode: Int, response: String)
    case internalError(message: String)

    var errorDescription: String? {
        switch self {
        case .buildFailed(let message):
            return "Build failed: \(message)"
        case .formatError(let message):
            return "Format error: \(message)"
        case .scaffoldError(let message):
            return "Scaffold error: \(message)"
        case .exportError(let message):
            return "Export error: \(message)"
        case .parseError(let message):
            return "Parse error: \(message)"
        case .invalidArgument(let message):
            return "Invalid argument: \(message)"
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .fileAccessDenied(let path):
            return "Access denied: \(path)"
        case .invalidFormat(let format):
            return "Invalid format: \(format)"
        case .processError(let code, _):
            return "Process exited with code \(code)"
        case .unsupportedLanguage(let language):
            return "Unsupported language: \(language)"
        case .networkError(let statusCode, _):
            return "Network error: HTTP \(statusCode)"
        case .internalError(let message):
            return "Internal error: \(message)"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .buildFailed(let message):
            return "Check the build configuration and ensure all dependencies are installed. Details: \(message)"
        case .formatError(let message):
            return "Verify the input format matches the expected schema. Details: \(message)"
        case .scaffoldError(let message):
            return "Ensure the template exists and has correct permissions. Details: \(message)"
        case .exportError(let message):
            return "Verify the output path is writable and has sufficient disk space. Details: \(message)"
        case .parseError(let message):
            return "Check the syntax and structure of the input. Details: \(message)"
        case .invalidArgument(let message):
            return "Review the command-line arguments and try again. Details: \(message)"
        case .fileNotFound(let path):
            return "Ensure the file exists at: \(path)"
        case .fileAccessDenied(let path):
            return "Check file permissions or run with appropriate privileges for: \(path)"
        case .invalidFormat(let format):
            return "Ensure the format '\(format)' is supported. Run --help to see available formats."
        case .processError(_, let stderr):
            return "Check the error output for details: \(stderr)"
        case .unsupportedLanguage(let language):
            return "Ensure '\(language)' is a supported language. Run --help for supported options."
        case .networkError(let statusCode, let response):
            return "Network request failed with status \(statusCode). Response: \(response)"
        case .internalError(let message):
            return "An unexpected error occurred. Please report this issue with details: \(message)"
        }
    }

    var failureReason: String? {
        switch self {
        case .buildFailed:
            return "Build process encountered an error"
        case .formatError:
            return "Input format is not valid or recognized"
        case .scaffoldError:
            return "Template scaffolding operation failed"
        case .exportError:
            return "Export operation could not complete"
        case .parseError:
            return "Failed to parse input data"
        case .invalidArgument:
            return "Command-line argument is invalid or missing"
        case .fileNotFound:
            return "Specified file does not exist"
        case .fileAccessDenied:
            return "Permission denied accessing file"
        case .invalidFormat:
            return "Specified format is not supported"
        case .processError:
            return "External process execution failed"
        case .unsupportedLanguage:
            return "Language is not supported by the CLI"
        case .networkError:
            return "Network request failed"
        case .internalError:
            return "Unexpected internal error"
        }
    }

    /// Process exit status for this error (2 = usage error, 1 = runtime failure).
    func exitCode() -> Int32 {
        switch self {
        case .invalidArgument, .invalidFormat, .unsupportedLanguage:
            return 2
        default:
            return 1
        }
    }
}
