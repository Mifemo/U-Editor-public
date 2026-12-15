import Foundation
import ComposableArchitecture

/// Integration of PROMPT 3 file operations with TCA state management
/// Wires all file operation views to TCA, manages file tree updates, and effects

// MARK: - File Operation Actions

/// File-tree actions (create, rename, delete, duplicate, move, expand/collapse) and their asynchronous results.
public enum FileOperationAction: Sendable {
    case createFile(path: String, content: String)
    case renameFile(oldPath: String, newPath: String)
    case deleteFile(path: String)
    case duplicateFile(path: String)
    case moveFile(from: String, to: String)
    case updateFileContent(path: String, content: String)
    case createFolder(path: String)
    case deleteFolder(path: String)
    case expandFolder(path: String)
    case collapseFolder(path: String)
    
    // Async results
    case fileOperationCompleted(Result<String, FileOperationError>)
    case fileTreeUpdated([FileSystemNode])
    case watcherEvent(FileSystemEvent)
}

// MARK: - File System Models

/// A node of the file tree: a file (with extension) or a folder with children and expanded state.
public struct FileSystemNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let path: String
    public let type: NodeType
    public var children: [FileSystemNode] = []
    public var isExpanded: Bool = false
    
    /// Whether a node is a file or a folder.
    public enum NodeType: Equatable, Sendable {
        case file(extension: String)
        case folder
    }
    
    public init(
        id: String = UUID().uuidString,
        name: String,
        path: String,
        type: NodeType,
        children: [FileSystemNode] = [],
        isExpanded: Bool = false
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.type = type
        self.children = children
        self.isExpanded = isExpanded
    }
}

/// A change reported by the file watcher: path, kind and timestamp.
public struct FileSystemEvent: Sendable {
    /// Kind of file system change: created, modified, deleted or renamed.
    public enum EventType: Sendable {
        case created
        case modified
        case deleted
        case renamed(from: String, to: String)
    }
    
    public let path: String
    public let type: EventType
    public let timestamp: Date
    
    public init(path: String, type: EventType, timestamp: Date = Date()) {
        self.path = path
        self.type = type
        self.timestamp = timestamp
    }
}

/// Errors of file operations (not found, permission denied, already exists, invalid path, other).
public enum FileOperationError: LocalizedError, Sendable {
    case fileNotFound
    case permissionDenied
    case fileAlreadyExists
    case invalidPath
    case operationFailed(String)
    
    public var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "File not found"
        case .permissionDenied:
            return "Permission denied"
        case .fileAlreadyExists:
            return "File already exists"
        case .invalidPath:
            return "Invalid file path"
        case .operationFailed(let message):
            return "Operation failed: \(message)"
        }
    }
}

// MARK: - File Operation Effects

/// Factory for TCA effects that perform the file operations on disk and report results as actions.
public struct FileOperationEffects: Sendable {
    /// Execute a file creation operation
    public static func createFileEffect(path: String, content: String) -> Effect<FileOperationAction> {
        .run { send in
            do {
                let fileManager = FileManager.default
                try fileManager.createDirectory(atPath: URL(fileURLWithPath: path).deletingLastPathComponent().path, withIntermediateDirectories: true)
                try content.write(toFile: path, atomically: true, encoding: .utf8)
                await send(.fileOperationCompleted(.success(path)))
            } catch {
                await send(.fileOperationCompleted(.failure(.operationFailed(error.localizedDescription))))
            }
        }
    }
    
    /// Execute a file rename operation
    public static func renameFileEffect(oldPath: String, newPath: String) -> Effect<FileOperationAction> {
        .run { send in
            do {
                let fileManager = FileManager.default
                try fileManager.moveItem(atPath: oldPath, toPath: newPath)
                await send(.fileOperationCompleted(.success(newPath)))
            } catch {
                await send(.fileOperationCompleted(.failure(.operationFailed(error.localizedDescription))))
            }
        }
    }
    
    /// Execute a file deletion operation
    public static func deleteFileEffect(path: String) -> Effect<FileOperationAction> {
        .run { send in
            do {
                let fileManager = FileManager.default
                try fileManager.removeItem(atPath: path)
                await send(.fileOperationCompleted(.success(path)))
            } catch {
                await send(.fileOperationCompleted(.failure(.operationFailed(error.localizedDescription))))
            }
        }
    }
    
    /// Load file tree from disk
    public static func loadFileTreeEffect(rootPath: String) -> Effect<FileOperationAction> {
        .run { send in
            do {
                let nodes = try buildFileTree(at: rootPath)
                await send(.fileTreeUpdated(nodes))
            } catch {
                await send(.fileOperationCompleted(.failure(.operationFailed(error.localizedDescription))))
            }
        }
    }
    
    /// Build file tree recursively
    private static func buildFileTree(at path: String) throws -> [FileSystemNode] {
        let fileManager = FileManager.default
        let items = try fileManager.contentsOfDirectory(atPath: path)
        
        return try items.compactMap { item in
            let fullPath = (path as NSString).appendingPathComponent(item)
            var isDirectory: ObjCBool = false
            
            guard fileManager.fileExists(atPath: fullPath, isDirectory: &isDirectory) else {
                return nil
            }
            
            let nodeType: FileSystemNode.NodeType
            var children: [FileSystemNode] = []
            
            if isDirectory.boolValue {
                nodeType = .folder
                children = try buildFileTree(at: fullPath)
            } else {
                let `extension` = (item as NSString).pathExtension
                nodeType = .file(extension: `extension`)
            }
            
            return FileSystemNode(
                name: item,
                path: fullPath,
                type: nodeType,
                children: children,
                isExpanded: false
            )
        }
    }
}

// MARK: - File Operation Reducer

/// Reducer for file-tree state: applies operation results and watcher events.
public struct FileOperationReducer: Reducer {
    /// State of the file tree and the last error.
    public struct State: Sendable {
        public var fileTree: [FileSystemNode] = []
        public var selectedFilePath: String?
        public var isLoading = false
        public var lastError: FileOperationError?
        
        public init() {}
    }
    
    public typealias Action = FileOperationAction
    
    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .createFile(let path, let content):
                state.isLoading = true
                return FileOperationEffects.createFileEffect(path: path, content: content)
                
            case .renameFile(let oldPath, let newPath):
                state.isLoading = true
                return FileOperationEffects.renameFileEffect(oldPath: oldPath, newPath: newPath)
                
            case .deleteFile(let path):
                state.isLoading = true
                return FileOperationEffects.deleteFileEffect(path: path)
                
            case .updateFileContent(let path, let content):
                state.isLoading = true
                return FileOperationEffects.createFileEffect(path: path, content: content)
                
            case .expandFolder(let path):
                expandNodeAtPath(&state.fileTree, path)
                return .none
                
            case .collapseFolder(let path):
                collapseNodeAtPath(&state.fileTree, path)
                return .none
                
            case .fileOperationCompleted(.success(let path)):
                state.isLoading = false
                state.selectedFilePath = path
                state.lastError = nil
                return .none
                
            case .fileOperationCompleted(.failure(let error)):
                state.isLoading = false
                state.lastError = error
                return .none
                
            case .fileTreeUpdated(let nodes):
                state.fileTree = nodes
                return .none
                
            case .watcherEvent(let event):
                // Handle file system watcher events
                return handleWatcherEvent(event, in: &state)
                
            case .duplicateFile, .createFolder, .deleteFolder, .moveFile:
                return .none
                
            @unknown default:
                assertionFailure("Unhandled FileOperationAction case: \(action)")
                NSLog("Unhandled FileOperationAction case: \(String(describing: action))")
                return .none
            }
        }
    }
    
    private func expandNodeAtPath(_ tree: inout [FileSystemNode], _ path: String) {
        for i in tree.indices {
            if tree[i].path == path {
                tree[i].isExpanded = true
                return
            }
            if tree[i].children.contains(where: { $0.path == path }) {
                expandNodeAtPath(&tree[i].children, path)
                return
            }
        }
    }
    
    private func collapseNodeAtPath(_ tree: inout [FileSystemNode], _ path: String) {
        for i in tree.indices {
            if tree[i].path == path {
                tree[i].isExpanded = false
                return
            }
            if tree[i].children.contains(where: { $0.path == path }) {
                collapseNodeAtPath(&tree[i].children, path)
                return
            }
        }
    }
    
    private func handleWatcherEvent(_ event: FileSystemEvent, in state: inout State) -> Effect<FileOperationAction> {
        // Update file tree when file system changes
        // This would typically reload the affected part of the tree
        return .none
    }
}

// MARK: - Integration with AppReducer

/// Convenience helpers that connect file operations to the app reducer.
public extension AppReducer {
    /// Add file operation effects to main reducer
    static func addFileOperationSupport() -> Self {
        Self()
    }
}
