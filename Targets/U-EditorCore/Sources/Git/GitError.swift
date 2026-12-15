import Foundation

/// Errors that can occur during git operations.
public enum GitError: LocalizedError, Sendable, Equatable {
    case repositoryNotFound(path: String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case parseError(context: String, details: String)
    case authenticationFailed(reason: String)
    case networkError(message: String)
    case conflictDetected(conflictedFiles: [String])
    case notAGitRepository
    case invalidRefName(name: String)
    case fileNotFound(path: String)
    case notImplemented(feature: String)
    case invalidURL
    case remoteOperationFailed(String)
    case unknown(message: String)

    public var errorDescription: String? {
        switch self {
        case .repositoryNotFound(let path):
            return "Git repository not found at path: \(path)"
        case .commandFailed(let command, let exitCode, let stderr):
            return "Git command '\(command)' failed with exit code \(exitCode): \(stderr)"
        case .parseError(let context, let details):
            return "Failed to parse \(context): \(details)"
        case .authenticationFailed(let reason):
            return "Authentication failed: \(reason)"
        case .networkError(let message):
            return "Network error: \(message)"
        case .conflictDetected(let files):
            return "Merge conflict in files: \(files.joined(separator: ", "))"
        case .notAGitRepository:
            return "The specified path is not a git repository"
        case .invalidRefName(let name):
            return "Invalid reference name: \(name)"
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .notImplemented(let feature):
            return "Feature not yet implemented: \(feature)"
        case .invalidURL:
            return "Invalid URL format"
        case .remoteOperationFailed(let message):
            return "Remote operation failed: \(message)"
        case .unknown(let message):
            return "Unknown error: \(message)"
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .repositoryNotFound(let path):
            return "Initialize a new git repository with 'git init' at \(path), or open an existing repository"
        case .commandFailed(_, _, _):
            return "Check that git is installed and the command is valid"
        case .authenticationFailed(_):
            return "Check your credentials or SSH key configuration"
        case .networkError(_):
            return "Check your internet connection"
        case .conflictDetected(let files):
            return "Resolve conflicts in \(files.joined(separator: ", ")) before continuing"
        case .invalidURL:
            return "Verify the URL format is correct"
        case .remoteOperationFailed:
            return "Check your network connection and remote configuration"
        default:
            return nil
        }
    }
}
