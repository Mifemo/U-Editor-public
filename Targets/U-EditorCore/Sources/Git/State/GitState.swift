import Foundation
import ComposableArchitecture

// MARK: - Repository State

/// State representing a git repository's branch and remote configuration.
public struct RepositoryStateModel: Codable, Sendable, Equatable {
    public var repositoryPath: String
    public var currentBranch: String
    public var branches: [Branch] = []
    public var remotes: [RemoteConfig] = []
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public init(repositoryPath: String, currentBranch: String = "main") {
        self.repositoryPath = repositoryPath
        self.currentBranch = currentBranch
    }
}

// MARK: - Staging Area State

/// State representing files staged for commit vs working directory changes.
public struct StagingAreaStateModel: Codable, Sendable, Equatable {
    public var stagedFiles: [StagingFile] = []
    public var unstagedFiles: [StagingFile] = []
    public var unmergedFiles: [StagingFile] = []
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public var totalChanges: Int {
        stagedFiles.count + unstagedFiles.count + unmergedFiles.count
    }
}

// MARK: - Commit History State

/// State representing commit history with pagination.
public struct CommitHistoryStateModel: Codable, Sendable, Equatable {
    public var commits: [Commit] = []
    public var currentPage: Int = 1
    public var pageSize: Int = 50
    public var totalCommits: Int = 0
    public var hasMorePages: Bool = false
    public var selectedCommitSha: String? = nil
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public var canLoadMore: Bool {
        hasMorePages && !isLoading
    }
}

// MARK: - Diff State

/// State representing a file diff view.
public struct DiffStateModel: Codable, Sendable, Equatable {
    /// Inline or side-by-side diff display.
    public enum DiffMode: String, Codable, Sendable {
        case inline = "inline"
        case sideBySide = "sideBySide"
    }
    
    public var selectedFilePath: String? = nil
    public var fileDiffs: [FileDiff] = []
    public var currentDiffMode: DiffMode = .inline
    public var oldRevision: String? = nil
    public var newRevision: String? = nil
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public var selectedFileDiff: FileDiff? {
        guard let filePath = selectedFilePath else { return nil }
        return fileDiffs.first { $0.filePath == filePath }
    }
}

// MARK: - Merge Conflict State

/// State representing merge conflicts during a merge operation.
public struct MergeConflictStateModel: Codable, Sendable, Equatable {
    /// One conflicted file with its current, incoming, base and resolved content.
    public struct ConflictInfo: Codable, Sendable, Equatable {
        public let filePath: String
        public let currentContent: String
        public let incomingContent: String
        public let baseContent: String?
        public var resolvedContent: String?
        public var isResolved: Bool { resolvedContent != nil }
    }
    
    public var isInMerge: Bool = false
    public var conflicts: [ConflictInfo] = []
    public var mergeMessage: String = "Merge in progress"
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public var unresolvedCount: Int {
        conflicts.filter { !$0.isResolved }.count
    }
    
    public var allResolved: Bool {
        !isInMerge || conflicts.allSatisfy { $0.isResolved }
    }
}

// MARK: - Pull Request/Merge Request State

/// State representing GitHub PRs and GitLab MRs.
public struct PullRequestStateModel: Codable, Sendable, Equatable {
    /// Summary of a PR/MR for lists.
    public struct PRMRInfo: Codable, Sendable, Equatable, Identifiable {
        public let id: String // PR/MR number as string
        public let title: String
        public let description: String
        public let author: String
        public let state: String // "open", "closed", "merged", "draft"
        public let sourceRepository: String?
        public let labels: [String]
        public let createdAt: Date
        public let updatedAt: Date
    }
    
    public var pullRequests: [PRMRInfo] = []
    public var selectedPRId: String? = nil
    public var isLoading: Bool = false
    public var lastError: String? = nil
    
    public var selectedPR: PRMRInfo? {
        guard let id = selectedPRId else { return nil }
        return pullRequests.first { $0.id == id }
    }
}

// MARK: - Authentication State

/// State representing authentication tokens for GitHub/GitLab.
public struct AuthenticationStateModel: Codable, Sendable, Equatable {
    /// Credentials for one git host. Review: `token` is part of a `Codable` state; never persist this state to `UserDefaults` or disk, tokens belong in the Keychain.
    public struct ServiceCredentials: Codable, Sendable, Equatable {
        public let serviceName: String // "github", "gitlab", etc
        public let token: String?
        public let username: String?
        public let userEmail: String?
        public let expiresAt: Date?
        
        public var isAuthenticated: Bool {
            token != nil
        }
    }
    
    public var credentials: [String: ServiceCredentials] = [:] // key: service name
    public var isAuthenticating: Bool = false
    public var lastError: String? = nil
}

// MARK: - Main Git State

/// Complete git state combining all sub-states.
@ObservableState
public struct GitState: Sendable {
    public var repositoryState: RepositoryStateModel
    public var stagingAreaState: StagingAreaStateModel = StagingAreaStateModel()
    public var commitHistoryState: CommitHistoryStateModel = CommitHistoryStateModel()
    public var diffState: DiffStateModel = DiffStateModel()
    public var mergeConflictState: MergeConflictStateModel = MergeConflictStateModel()
    public var pullRequestState: PullRequestStateModel = PullRequestStateModel()
    public var authenticationState: AuthenticationStateModel = AuthenticationStateModel()
    
    public init(repositoryPath: String) {
        self.repositoryState = RepositoryStateModel(repositoryPath: repositoryPath)
    }
}
