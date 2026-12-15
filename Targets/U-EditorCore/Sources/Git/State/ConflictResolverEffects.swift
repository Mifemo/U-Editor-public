import Foundation
import ComposableArchitecture

// MARK: - Conflict Resolution Effects

/// Namespace for conflict resolution TCA effects
public enum ConflictResolverEffects {
    /// Effect to resolve a merge conflict by choosing a resolution side
    public static func resolveConflict(
        repositoryPath: String,
        filePath: String,
        side: ConflictResolutionSide,
        gitService: GitServiceProtocol
    ) -> Effect<GitAction> {
        .run { send in
            do {
                try await gitService.resolveConflict(repositoryPath: repositoryPath, filePath: filePath, side: side)
                // Dispatch merge completion step
                await send(.completeMerge)
            } catch let error as GitError {
                await send(.errorOccurred(error, context: "Conflict resolution"))
            } catch {
                await send(.errorOccurred(
                    GitError.unknown(message: error.localizedDescription),
                    context: "Conflict resolution"
                ))
            }
        }
    }
    
    /// Effect to finalize merge after all conflicts are resolved
    public static func finalizeMerge(
        repositoryPath: String,
        gitService: GitServiceProtocol,
        commitMessage: String = "Merge completed"
    ) -> Effect<GitAction> {
        .run { send in
            do {
                try await gitService.completeMerge(repositoryPath: repositoryPath)
                await send(.mergeCompleted)
            } catch let error as GitError {
                await send(.errorOccurred(error, context: "Finalize merge"))
            } catch {
                await send(.errorOccurred(
                    GitError.unknown(message: error.localizedDescription),
                    context: "Finalize merge"
                ))
            }
        }
    }
    
    /// Effect to abort ongoing merge
    public static func abortMerge(
        repositoryPath: String,
        gitService: GitServiceProtocol
    ) -> Effect<GitAction> {
        .run { send in
            do {
                try await gitService.abortMerge(repositoryPath: repositoryPath)
                await send(.mergeAborted)
            } catch let error as GitError {
                await send(.errorOccurred(error, context: "Abort merge"))
            } catch {
                await send(.errorOccurred(
                    GitError.unknown(message: error.localizedDescription),
                    context: "Abort merge"
                ))
            }
        }
    }
}

// MARK: - Conflict Models

/// Which version to keep for a conflicted file: current (ours), incoming (theirs), a manually edited text, or both. `.both` keeps our lines followed by theirs with the markers removed.
public enum ConflictResolutionSide: Sendable {
    case current
    case incoming
    case both
    case manual(String)
}

/// The three versions of a conflicted file: current, base and incoming.
public struct ConflictContent: Sendable, Codable {
    public let filePath: String
    public let current: String
    public let base: String
    public let incoming: String
    
    public init(filePath: String, current: String, base: String, incoming: String) {
        self.filePath = filePath
        self.current = current
        self.base = base
        self.incoming = incoming
    }
}
