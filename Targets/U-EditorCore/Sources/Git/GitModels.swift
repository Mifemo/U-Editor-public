import Foundation

// MARK: - Author Model

/// Represents a git commit author or committer.
public struct Author: Codable, Sendable, Equatable {
    public let name: String
    public let email: String
    public let timestamp: Date
    
    public init(name: String, email: String, timestamp: Date = Date()) {
        self.name = name
        self.email = email
        self.timestamp = timestamp
    }
}

// MARK: - Commit Model

/// Represents a git commit.
public struct Commit: Codable, Sendable, Equatable, Identifiable {
    public let id: String // SHA hash
    public let shortSha: String
    public let author: Author
    public let committer: Author
    public let message: String
    public let summary: String
    public let description: String
    public let parentShas: [String]
    
    public init(
        sha: String,
        author: Author,
        committer: Author,
        message: String,
        parentShas: [String] = []
    ) {
        self.id = sha
        self.shortSha = String(sha.prefix(7))
        self.author = author
        self.committer = committer
        
        let lines = message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        self.summary = String(lines[0])
        self.description = lines.count > 1 ? String(lines[1]).trimmingCharacters(in: .whitespaces) : ""
        self.message = message
        self.parentShas = parentShas
    }
}

// MARK: - Branch Model

/// Represents a git branch.
public struct Branch: Codable, Sendable, Equatable, Identifiable {
    public let id: String // branch name
    public let name: String
    public let isLocal: Bool
    public let isRemote: Bool
    public let isCurrentBranch: Bool
    public let trackingBranch: String?
    public let lastCommitSha: String?
    public let lastCommitMessage: String?
    
    public init(
        name: String,
        isLocal: Bool = true,
        isRemote: Bool = false,
        isCurrentBranch: Bool = false,
        trackingBranch: String? = nil,
        lastCommitSha: String? = nil,
        lastCommitMessage: String? = nil
    ) {
        self.id = name
        self.name = name
        self.isLocal = isLocal
        self.isRemote = isRemote
        self.isCurrentBranch = isCurrentBranch
        self.trackingBranch = trackingBranch
        self.lastCommitSha = lastCommitSha
        self.lastCommitMessage = lastCommitMessage
    }
}

// MARK: - RemoteConfig Model

/// Represents a git remote configuration.
public struct RemoteConfig: Codable, Sendable, Equatable, Identifiable {
    public let id: String // remote name (e.g., "origin")
    public let name: String
    public let fetchUrl: String
    public let pushUrl: String?
    
    public init(name: String, fetchUrl: String, pushUrl: String? = nil) {
        self.id = name
        self.name = name
        self.fetchUrl = fetchUrl
        self.pushUrl = pushUrl
    }
}

// MARK: - StagingFile Model

/// Represents a file in the staging area.
public struct StagingFile: Codable, Sendable, Equatable, Identifiable {
    /// Git status letter of a changed file (A, M, D, R, C, U, ...).
    public enum Status: String, Codable, Sendable {
        case added = "A"
        case modified = "M"
        case deleted = "D"
        case renamed = "R"
        case copied = "C"
        case unmerged = "U"
        case unknown = "?"
        case untracked = "??"
    }
    
    public let id: String // file path
    public let path: String
    public let status: Status
    public let isStagedForCommit: Bool
    
    public init(path: String, status: Status, isStagedForCommit: Bool = false) {
        self.id = path
        self.path = path
        self.status = status
        self.isStagedForCommit = isStagedForCommit
    }
}

// MARK: - DiffLine Model

/// Represents a single line in a unified diff.
public struct DiffLine: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Kind of a diff line: added, removed, context or hunk header.
    public enum LineType: String, Codable, Sendable {
        case added = "+"
        case removed = "-"
        case context = " "
        case hunkHeader = "@"
    }
    
    public let id: UUID
    public let lineNumber: Int
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let type: LineType
    public let content: String
    
    public init(
        lineNumber: Int,
        oldLineNumber: Int? = nil,
        newLineNumber: Int? = nil,
        type: LineType,
        content: String
    ) {
        self.id = UUID()
        self.lineNumber = lineNumber
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.type = type
        self.content = content
    }
}

// MARK: - DiffHunk Model

/// Represents a hunk (section) within a diff.
public struct DiffHunk: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let oldStartLine: Int
    public let oldLineCount: Int
    public let newStartLine: Int
    public let newLineCount: Int
    public let header: String
    public let lines: [DiffLine]
    
    public init(
        oldStartLine: Int,
        oldLineCount: Int,
        newStartLine: Int,
        newLineCount: Int,
        header: String,
        lines: [DiffLine]
    ) {
        self.id = UUID()
        self.oldStartLine = oldStartLine
        self.oldLineCount = oldLineCount
        self.newStartLine = newStartLine
        self.newLineCount = newLineCount
        self.header = header
        self.lines = lines
    }
}

// MARK: - FileDiff Model

/// Represents the diff for a single file.
public struct FileDiff: Codable, Sendable, Equatable, Identifiable {
    public let id: String // file path
    public let filePath: String
    public let oldFilePath: String?
    public let status: StagingFile.Status
    public let hunks: [DiffHunk]
    public let addedLineCount: Int
    public let removedLineCount: Int
    public let isBinaryFile: Bool
    
    public init(
        filePath: String,
        oldFilePath: String? = nil,
        status: StagingFile.Status,
        hunks: [DiffHunk],
        isBinaryFile: Bool = false
    ) {
        self.id = filePath
        self.filePath = filePath
        self.oldFilePath = oldFilePath
        self.status = status
        self.hunks = hunks
        self.isBinaryFile = isBinaryFile
        
        // Calculate statistics
        var addedCount = 0
        var removedCount = 0
        for hunk in hunks {
            for line in hunk.lines {
                switch line.type {
                case .added:
                    addedCount += 1
                case .removed:
                    removedCount += 1
                default:
                    break
                }
            }
        }
        self.addedLineCount = addedCount
        self.removedLineCount = removedCount
    }
}

// MARK: - RepositoryStatus Model

/// Represents the current status of a git repository.
public struct RepositoryStatus: Codable, Sendable, Equatable {
    public let currentBranch: String
    public let isDirty: Bool
    public let stagedChanges: Int
    public let unstagedChanges: Int
    public let untrackedFiles: Int
    public let conflictedFiles: [String]
    
    public init(
        currentBranch: String,
        isDirty: Bool = false,
        stagedChanges: Int = 0,
        unstagedChanges: Int = 0,
        untrackedFiles: Int = 0,
        conflictedFiles: [String] = []
    ) {
        self.currentBranch = currentBranch
        self.isDirty = isDirty
        self.stagedChanges = stagedChanges
        self.unstagedChanges = unstagedChanges
        self.untrackedFiles = untrackedFiles
        self.conflictedFiles = conflictedFiles
    }
}
