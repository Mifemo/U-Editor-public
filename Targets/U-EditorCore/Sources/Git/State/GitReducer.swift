import Foundation
import ComposableArchitecture

// MARK: - Git Actions

/// All git related actions: repository, branches, staging, commits, diffs, merges, pull/merge requests and authentication.
public enum GitAction: Sendable {
    // Repository initialization
    case initializeRepository(path: String)
    case repositoryInitialized(path: String)
    
    // Branch operations
    case fetchBranches
    case branchesFetched([Branch])
    case switchBranch(name: String)
    case branchSwitched(name: String)
    case createBranch(name: String, fromBranch: String?)
    case branchCreated(name: String)
    case deleteBranch(name: String)
    case branchDeleted(name: String)
    
    // Status and staging
    case refreshRepositoryStatus
    case statusRefreshed(RepositoryStatus)
    case stageFile(path: String)
    case fileStagedForCommit(path: String)
    case unstageFile(path: String)
    case fileUnstaged(path: String)
    case stageAll
    case unstageAll
    case refreshStagingArea
    case stagingAreaRefreshed(staged: [StagingFile], unstaged: [StagingFile])
    
    // Commits
    case commit(message: String, description: String?)
    case commitCreated(Commit)
    case amendCommit(message: String)
    case fetchCommitHistory(page: Int)
    case commitHistoryFetched([Commit], totalCount: Int, hasMore: Bool)
    case selectCommit(sha: String)
    
    // Diffs
    case diffFile(path: String, oldRevision: String?, newRevision: String?)
    case fileDiffGenerated(FileDiff)
    case diffBetweenBranches(branch1: String, branch2: String)
    case branchDiffGenerated([FileDiff])
    case switchDiffMode(GitDiffMode)
    case generateDiffForStagedChanges
    case generateDiffForUnstagedChanges
    
    // Remote operations
    case fetchRemote(remoteName: String, branch: String?)
    case fetchFromRemoteCompleted(remoteName: String)
    case pullFromRemote(remoteName: String, branch: String?)
    case pullCompleted(remoteName: String)
    case pushToRemote(remoteName: String, branch: String?, forcePush: Bool)
    case pushCompleted(remoteName: String)
    
    // Merging
    case mergeBranch(name: String)
    case mergeStarted(fromBranch: String)
    case detectMergeConflicts
    case mergeConflictsDetected([String])
    case resolveMergeConflict(filePath: String, side: ConflictResolutionSide)
    case completeMerge
    case mergeCompleted
    case abortMerge
    case mergeAborted
    
    // Pull requests
    case fetchPullRequests(remoteName: String)
    case pullRequestsFetched([PullRequestStateModel.PRMRInfo])
    case selectPullRequest(id: String)
    
    // Remote management
    case listRemotes
    case remotesListed([RemoteConfig])
    
    // Error handling
    case errorOccurred(GitError, context: String)
    case clearError
}

/// Diff presentation: inline or side by side.
public enum GitDiffMode: String, Sendable {
    case inline
    case sideBySide
}

// MARK: - Git Reducer

/// Reducer for `GitState`; runs git work as effects through the injected `GitServiceProtocol`.
public struct GitReducer: Reducer {
    public typealias State = GitState
    public typealias Action = GitAction
    
    @Dependency(\.gitService) var gitService
    
    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            // MARK: - Repository Initialization
            case .initializeRepository(let path):
                state.repositoryState.isLoading = true
                return .run { send in
                    do {
                        try await gitService.initializeRepository(at: path)
                        await send(.repositoryInitialized(path: path))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Repository initialization"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Repository initialization"))
                    }
                }
            
            case .repositoryInitialized(let path):
                state.repositoryState.isLoading = false
                return .run { send in
                    await send(.fetchBranches)
                    await send(.refreshRepositoryStatus)
                }
            
            // MARK: - Branch Operations
            case .fetchBranches:
                state.repositoryState.isLoading = true
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let branches = try await gitService.listBranches(repositoryPath: repositoryPath, includeRemote: true)
                        await send(.branchesFetched(branches))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Fetching branches"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Fetching branches"))
                    }
                }
            
            case .branchesFetched(let branches):
                state.repositoryState.branches = branches
                state.repositoryState.isLoading = false
                return .none
            
            case .switchBranch(let name):
                state.repositoryState.isLoading = true
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.switchBranch(repositoryPath: repositoryPath, branchName: name)
                        await send(.branchSwitched(name: name))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Switching branch"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Switching branch"))
                    }
                }
            
            case .branchSwitched(let name):
                state.repositoryState.currentBranch = name
                state.repositoryState.isLoading = false
                return .send(.refreshRepositoryStatus)
            
            case .createBranch(let name, let fromBranch):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.createBranch(repositoryPath: repositoryPath, branchName: name, fromBranch: fromBranch)
                        await send(.branchCreated(name: name))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Creating branch"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Creating branch"))
                    }
                }
            
            case .branchCreated(let name):
                return .send(.fetchBranches)
            
            case .deleteBranch(let name):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.deleteBranch(repositoryPath: repositoryPath, branchName: name, forceDelete: false)
                        await send(.branchDeleted(name: name))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Deleting branch"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Deleting branch"))
                    }
                }
            
            case .branchDeleted(let name):
                return .send(.fetchBranches)
            
            // MARK: - Status and Staging
            case .refreshRepositoryStatus:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let status = try await gitService.getRepositoryStatus(repositoryPath: repositoryPath)
                        await send(.statusRefreshed(status))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Refreshing status"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Refreshing status"))
                    }
                }
            
            case .statusRefreshed(let status):
                state.repositoryState.currentBranch = status.currentBranch
                return .send(.refreshStagingArea)
            
            case .stageFile(let path):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.stageFile(repositoryPath: repositoryPath, filePath: path)
                        await send(.fileStagedForCommit(path: path))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Staging file"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Staging file"))
                    }
                }
            
            case .fileStagedForCommit(let path):
                return .send(.refreshStagingArea)
            
            case .unstageFile(let path):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.unstageFile(repositoryPath: repositoryPath, filePath: path)
                        await send(.fileUnstaged(path: path))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Unstaging file"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Unstaging file"))
                    }
                }
            
            case .fileUnstaged(let path):
                return .send(.refreshStagingArea)
            
            case .stageAll:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.stageAll(repositoryPath: repositoryPath)
                        await send(.refreshStagingArea)
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Staging all"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Staging all"))
                    }
                }
            
            case .unstageAll:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.unstageAll(repositoryPath: repositoryPath)
                        await send(.refreshStagingArea)
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Unstaging all"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Unstaging all"))
                    }
                }
            
            case .refreshStagingArea:
                state.stagingAreaState.isLoading = true
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let staged = try await gitService.getStagedFiles(repositoryPath: repositoryPath)
                        let unstaged = try await gitService.getUnstagedFiles(repositoryPath: repositoryPath)
                        await send(.stagingAreaRefreshed(staged: staged, unstaged: unstaged))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Refreshing staging area"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Refreshing staging area"))
                    }
                }
            
            case .stagingAreaRefreshed(let staged, let unstaged):
                state.stagingAreaState.stagedFiles = staged
                state.stagingAreaState.unstagedFiles = unstaged
                state.stagingAreaState.isLoading = false
                return .none
            
            // MARK: - Commits
            case .commit(let message, let description):
                state.commitHistoryState.isLoading = true
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let commit = try await gitService.commit(
                            repositoryPath: repositoryPath,
                            message: message,
                            description: description
                        )
                        await send(.commitCreated(commit))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Creating commit"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Creating commit"))
                    }
                }
            
            case .commitCreated(let commit):
                state.commitHistoryState.isLoading = false
                return .run { send in
                    await send(.refreshStagingArea)
                    await send(.fetchCommitHistory(page: 1))
                }
            
            case .amendCommit(let message):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let commit = try await gitService.amendCommit(repositoryPath: repositoryPath, message: message)
                        await send(.commitCreated(commit))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Amending commit"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Amending commit"))
                    }
                }
            
            case .fetchCommitHistory(let page):
                state.commitHistoryState.isLoading = true
                return .run { [repositoryPath = state.repositoryState.repositoryPath, pageSize = state.commitHistoryState.pageSize] send in
                    do {
                        let commits = try await gitService.getCommitHistory(
                            repositoryPath: repositoryPath,
                            page: page,
                            pageSize: pageSize
                        )
                        let totalCount = try await gitService.getCommitCount(repositoryPath: repositoryPath)
                        let hasMore = (page * pageSize) < totalCount
                        await send(.commitHistoryFetched(commits, totalCount: totalCount, hasMore: hasMore))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Fetching commit history"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Fetching commit history"))
                    }
                }
            
            case .commitHistoryFetched(let commits, let totalCount, let hasMore):
                state.commitHistoryState.commits = commits
                state.commitHistoryState.totalCommits = totalCount
                state.commitHistoryState.hasMorePages = hasMore
                state.commitHistoryState.isLoading = false
                return .none
            
            case .selectCommit(let sha):
                state.commitHistoryState.selectedCommitSha = sha
                return .none
            
            // MARK: - Diffs
            case .diffFile(let path, let oldRevision, let newRevision):
                state.diffState.isLoading = true
                state.diffState.selectedFilePath = path
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let diff = try await gitService.getDiffForFile(
                            repositoryPath: repositoryPath,
                            filePath: path,
                            oldRevision: oldRevision,
                            newRevision: newRevision
                        )
                        await send(.fileDiffGenerated(diff))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Generating file diff"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Generating file diff"))
                    }
                }
            
            case .fileDiffGenerated(let diff):
                if !state.diffState.fileDiffs.contains(where: { $0.filePath == diff.filePath }) {
                    state.diffState.fileDiffs.append(diff)
                } else {
                    if let index = state.diffState.fileDiffs.firstIndex(where: { $0.filePath == diff.filePath }) {
                        state.diffState.fileDiffs[index] = diff
                    }
                }
                state.diffState.isLoading = false
                return .none
            
            case .switchDiffMode(let mode):
                state.diffState.currentDiffMode = (mode == .inline ? .inline : .sideBySide)
                return .none
            
            // MARK: - Remote Operations
            case .fetchRemote(let remoteName, let branch):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.fetch(repositoryPath: repositoryPath, remoteName: remoteName, branch: branch)
                        await send(.fetchFromRemoteCompleted(remoteName: remoteName))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Fetching from remote"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Fetching from remote"))
                    }
                }
            
            case .fetchFromRemoteCompleted(let remoteName):
                return .send(.refreshRepositoryStatus)
            
            case .pullFromRemote(let remoteName, let branch):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.pull(repositoryPath: repositoryPath, remoteName: remoteName, branch: branch)
                        await send(.pullCompleted(remoteName: remoteName))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Pulling from remote"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Pulling from remote"))
                    }
                }
            
            case .pullCompleted(let remoteName):
                return .run { send in
                    await send(.refreshRepositoryStatus)
                    await send(.refreshStagingArea)
                    await send(.fetchCommitHistory(page: 1))
                }
            
            case .pushToRemote(let remoteName, let branch, let forcePush):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.push(repositoryPath: repositoryPath, remoteName: remoteName, branch: branch, forcePush: forcePush)
                        await send(.pushCompleted(remoteName: remoteName))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Pushing to remote"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Pushing to remote"))
                    }
                }
            
            case .pushCompleted(let remoteName):
                return .send(.refreshRepositoryStatus)
            
            // MARK: - Merging
            case .mergeBranch(let name):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.merge(repositoryPath: repositoryPath, branchName: name)
                        await send(.mergeStarted(fromBranch: name))
                    } catch let error as GitError {
                        if case .conflictDetected(let files) = error {
                            await send(.mergeConflictsDetected(files))
                        } else {
                            await send(.errorOccurred(error, context: "Merging branch"))
                        }
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Merging branch"))
                    }
                }
            
            case .mergeStarted(let fromBranch):
                state.mergeConflictState.isInMerge = true
                return .send(.detectMergeConflicts)
            
            case .detectMergeConflicts:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let conflictedFiles = try await gitService.getConflictedFiles(repositoryPath: repositoryPath)
                        if !conflictedFiles.isEmpty {
                            await send(.mergeConflictsDetected(conflictedFiles))
                        }
                    } catch {
                        // Silently ignore if no conflicts
                    }
                }
            
            case .mergeConflictsDetected(let files):
                state.mergeConflictState.conflicts = files.map { filePath in
                    MergeConflictStateModel.ConflictInfo(
                        filePath: filePath,
                        currentContent: "",
                        incomingContent: "",
                        baseContent: nil
                    )
                }
                return .none
            
            case .resolveMergeConflict(let filePath, let side):
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.resolveConflict(repositoryPath: repositoryPath, filePath: filePath, side: side)
                        await send(.refreshStagingArea)
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Resolving conflict"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Resolving conflict"))
                    }
                }
            
            case .completeMerge:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.completeMerge(repositoryPath: repositoryPath)
                        await send(.mergeCompleted)
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Completing merge"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Completing merge"))
                    }
                }
            
            case .mergeCompleted:
                state.mergeConflictState.isInMerge = false
                state.mergeConflictState.conflicts = []
                return .run { send in
                    await send(.refreshRepositoryStatus)
                    await send(.refreshStagingArea)
                    await send(.fetchCommitHistory(page: 1))
                }
            
            case .abortMerge:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        try await gitService.abortMerge(repositoryPath: repositoryPath)
                        await send(.mergeAborted)
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Aborting merge"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Aborting merge"))
                    }
                }
            
            case .mergeAborted:
                state.mergeConflictState.isInMerge = false
                state.mergeConflictState.conflicts = []
                return .send(.refreshRepositoryStatus)
            
            // MARK: - Remote Management
            case .listRemotes:
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let remotes = try await gitService.listRemotes(repositoryPath: repositoryPath)
                        await send(.remotesListed(remotes))
                    } catch let error as GitError {
                        await send(.errorOccurred(error, context: "Listing remotes"))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription), context: "Listing remotes"))
                    }
                }
            
            case .remotesListed(let remotes):
                state.repositoryState.remotes = remotes
                return .none
            
            // MARK: - Pull Requests
            case .fetchPullRequests:
                state.pullRequestState.isLoading = true
                state.pullRequestState.lastError = nil
                return .run { [repositoryPath = state.repositoryState.repositoryPath] send in
                    do {
                        let repository = try await PullRequestService.repository(repositoryPath: repositoryPath)
                        let requests = try await PullRequestService.list(repository, filter: .open)
                        await send(.pullRequestsFetched(requests.map { request in
                            PullRequestStateModel.PRMRInfo(
                                id: String(request.number), title: request.title, description: request.body,
                                author: request.author, state: request.state.rawValue,
                                sourceRepository: repository.path, labels: [],
                                createdAt: request.createdAt ?? Date(), updatedAt: request.updatedAt ?? Date())
                        }))
                    } catch {
                        await send(.errorOccurred(GitError.unknown(message: error.localizedDescription),
                                                  context: "Loading pull requests"))
                        await send(.pullRequestsFetched([]))
                    }
                }

            case .pullRequestsFetched(let requests):
                state.pullRequestState.pullRequests = requests
                state.pullRequestState.isLoading = false
                return .none

            case .selectPullRequest(let id):
                state.pullRequestState.selectedPRId = id
                return .none
            
            // MARK: - Error Handling
            case .errorOccurred(let error, let context):
                state.repositoryState.lastError = "\(context): \(error.errorDescription ?? "Unknown error")"
                state.stagingAreaState.lastError = nil
                state.commitHistoryState.lastError = nil
                state.diffState.lastError = nil
                return .none
            
            case .clearError:
                state.repositoryState.lastError = nil
                state.stagingAreaState.lastError = nil
                state.commitHistoryState.lastError = nil
                state.diffState.lastError = nil
                return .none
            
            default:
                return .none
            }
        }
    }
}

// MARK: - Dependency Key

/// TCA dependency key providing the default git service.
private struct GitServiceKey: DependencyKey {
    static let liveValue: GitServiceProtocol = try! GitServiceFactory.createGitService()
}

/// Exposes the git service as `@Dependency(\.gitService)`.
extension DependencyValues {
    var gitService: GitServiceProtocol {
        get { self[GitServiceKey.self] }
        set { self[GitServiceKey.self] = newValue }
    }
}
