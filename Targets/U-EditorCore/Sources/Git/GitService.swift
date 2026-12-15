import Foundation

/// Protocol defining the interface for git operations.
/// Implementations include ProcessGitBackend (git CLI) and LibGit2Backend (SwiftGit2).
public protocol GitServiceProtocol: Sendable {
    /// Check if a given path contains a git repository.
    func isRepository(at path: String) async throws -> Bool
    
    /// Initialize a new git repository at the given path.
    func initializeRepository(at path: String) async throws
    
    /// Get the current branch name.
    func getCurrentBranch(repositoryPath: String) async throws -> String
    
    /// List all branches (local and remote).
    func listBranches(repositoryPath: String, includeRemote: Bool) async throws -> [Branch]
    
    /// Switch to a different branch.
    func switchBranch(repositoryPath: String, branchName: String) async throws
    
    /// Create a new branch from the current branch.
    func createBranch(repositoryPath: String, branchName: String, fromBranch: String?) async throws
    
    /// Delete a branch by name.
    func deleteBranch(repositoryPath: String, branchName: String, forceDelete: Bool) async throws
    
    /// List git remotes.
    func listRemotes(repositoryPath: String) async throws -> [RemoteConfig]
    
    /// Add a remote.
    func addRemote(repositoryPath: String, name: String, url: String) async throws
    
    /// Remove a remote.
    func removeRemote(repositoryPath: String, name: String) async throws
    
    /// Get the current repository status.
    func getRepositoryStatus(repositoryPath: String) async throws -> RepositoryStatus
    
    /// Stage a file for commit.
    func stageFile(repositoryPath: String, filePath: String) async throws
    
    /// Unstage a file.
    func unstageFile(repositoryPath: String, filePath: String) async throws
    
    /// Stage all changes.
    func stageAll(repositoryPath: String) async throws
    
    /// Unstage all changes.
    func unstageAll(repositoryPath: String) async throws
    
    /// Get staged files.
    func getStagedFiles(repositoryPath: String) async throws -> [StagingFile]
    
    /// Get unstaged files.
    func getUnstagedFiles(repositoryPath: String) async throws -> [StagingFile]
    
    /// Create a commit with the given message.
    func commit(repositoryPath: String, message: String, description: String?) async throws -> Commit
    
    /// Amend the last commit.
    func amendCommit(repositoryPath: String, message: String) async throws -> Commit
    
    /// Get commit history with pagination.
    func getCommitHistory(repositoryPath: String, page: Int, pageSize: Int) async throws -> [Commit]
    
    /// Get total commit count.
    func getCommitCount(repositoryPath: String) async throws -> Int
    
    /// Get a specific commit by SHA.
    func getCommit(repositoryPath: String, sha: String) async throws -> Commit
    
    /// Get diff for a specific file between two revisions.
    func getDiffForFile(repositoryPath: String, filePath: String, oldRevision: String?, newRevision: String?) async throws -> FileDiff
    
    /// Get diff between two branches.
    func getDiffBetweenBranches(repositoryPath: String, branch1: String, branch2: String) async throws -> [FileDiff]
    
    /// Get diff for staged changes.
    func getDiffStagedChanges(repositoryPath: String) async throws -> [FileDiff]
    
    /// Get diff for unstaged changes.
    func getDiffUnstagedChanges(repositoryPath: String) async throws -> [FileDiff]
    
    /// Fetch from a remote.
    func fetch(repositoryPath: String, remoteName: String, branch: String?) async throws
    
    /// Pull from a remote.
    func pull(repositoryPath: String, remoteName: String, branch: String?) async throws
    
    /// Push to a remote.
    func push(repositoryPath: String, remoteName: String, branch: String?, forcePush: Bool) async throws
    
    /// Merge a branch into the current branch.
    func merge(repositoryPath: String, branchName: String) async throws
    
    /// Get conflicted files during a merge.
    func getConflictedFiles(repositoryPath: String) async throws -> [String]
    
    /// Resolve a conflict by choosing a side (ours or theirs).
    func resolveConflict(repositoryPath: String, filePath: String, side: ConflictResolutionSide) async throws
    
    /// Complete the merge after conflicts are resolved.
    func completeMerge(repositoryPath: String) async throws
    
    /// Abort an ongoing merge.
    func abortMerge(repositoryPath: String) async throws
}

/// Factory for creating git service instances.
public enum GitServiceFactory {
    /// Get the available git service (Process-based git or libgit2 fallback).
    public static func createGitService() throws -> GitServiceProtocol {
        // Use process-based git backend (always available on macOS)
        // Assumes /usr/bin/git is installed (comes with Xcode or macOS)
        return ProcessGitBackend()
    }
}
