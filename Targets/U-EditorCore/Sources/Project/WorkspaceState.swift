import Foundation
import ComposableArchitecture

/// TCA state for workspace/project management
public struct WorkspaceState: Equatable, Sendable {
    /// Currently open projects
    public var openProjects: [ProjectMetadata] = []
    
    /// Index of currently active project
    public var activeProjectIndex: Int?
    
    /// Sidebar expansion state (path → isExpanded)
    public var sidebarExpandedNodes: Set<String> = []
    
    /// Sidebar search filter
    public var sidebarSearchText: String = ""
    
    /// File system watcher subscriptions (path → watcher)
    public var activeWatchers: Set<String> = []
    
    /// Currently selected file/folder path
    public var selectedNodePath: String?
    
    /// Loading state
    public var isLoadingProject: Bool = false
    
    /// Error message if any
    public var errorMessage: String?
    
    public init() {}
    
    public var activeProject: ProjectMetadata? {
        guard let index = activeProjectIndex, index < openProjects.count else {
            return nil
        }
        return openProjects[index]
    }
}

// MARK: - TCA Actions

/// Workspace actions: open/close/select projects, expand nodes, filter, file operations and error/loading flags.
public enum WorkspaceAction: Equatable, Sendable {
    case openProject(path: String)
    case closeProject(index: Int)
    case selectProject(index: Int)
    case toggleNodeExpanded(path: String)
    case setSearchFilter(String)
    case selectNode(path: String?)
    case createFile(path: String, content: String)
    case deleteFile(path: String)
    case renameFile(fromPath: String, toPath: String)
    case moveFile(fromPath: String, toPath: String)
    case duplicateFile(path: String)
    case fileDidChange(path: String)
    case fileDidDelete(path: String)
    case setLoading(Bool)
    case setError(String?)
}

// MARK: - TCA Reducer (Protocol-based for TCA 1.7+)

/// Reducer for `WorkspaceState`. File operations are only flagged here; the effects run elsewhere (`FileOperationEffects`).
public struct WorkspaceReducer: Reducer {
    public typealias State = WorkspaceState
    public typealias Action = WorkspaceAction
    
    public init() {}
    
    public var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .openProject:
                state.isLoadingProject = true
                return .none
                
            case .closeProject(let index):
                guard index < state.openProjects.count else { return .none }
                state.openProjects.remove(at: index)
                if state.activeProjectIndex == index {
                    state.activeProjectIndex = state.openProjects.isEmpty ? nil : 0
                }
                return .none
                
            case .selectProject(let index):
                guard index < state.openProjects.count else { return .none }
                state.activeProjectIndex = index
                state.sidebarExpandedNodes.removeAll()
                return .none
                
            case .toggleNodeExpanded(let path):
                if state.sidebarExpandedNodes.contains(path) {
                    state.sidebarExpandedNodes.remove(path)
                } else {
                    state.sidebarExpandedNodes.insert(path)
                }
                return .none
                
            case .setSearchFilter(let text):
                state.sidebarSearchText = text
                return .none
                
            case .selectNode(let path):
                state.selectedNodePath = path
                return .none
                
            case .createFile, .deleteFile, .renameFile, .moveFile, .duplicateFile:
                return .none
                
            case .fileDidChange:
                return .none
                
            case .fileDidDelete:
                return .none
                
            case .setLoading(let isLoading):
                state.isLoadingProject = isLoading
                return .none
                
            case .setError(let error):
                state.errorMessage = error
                return .none
            }
        }
    }
}
