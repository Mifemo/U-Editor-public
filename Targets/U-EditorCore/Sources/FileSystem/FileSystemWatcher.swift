import Foundation

/// Monitors file system changes at a given path using DispatchSource
public actor FileSystemWatcher {
    private var sourceDict: [String: DispatchSourceFileSystemObject] = [:]
    private var handlerDict: [String: (FileSystemEvent) -> Void] = [:]
    
    /// File system change event
    public enum FileSystemEvent {
        case modified
        case deleted
        case renamed
        case metadataChanged
        case unknown
    }
    
    public init() {}
    
    /// Start watching a file/folder for changes
    /// - Parameters:
    ///   - path: The file or folder path to monitor
    ///   - debounceMs: Debounce interval in milliseconds (default 300)
    ///   - onChange: Callback when changes detected
    public func startWatching(
        path: String,
        debounceMs: Int = 300,
        onChange: @escaping (FileSystemEvent) -> Void
    ) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: path) else {
            throw FileSystemWatcherError.pathNotFound(path)
        }
        
        let fd = open(path, O_EVTONLY)
        guard fd != -1 else {
            throw FileSystemWatcherError.cannotOpenPath(path)
        }
        
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.all],
            queue: DispatchQueue.global(qos: .default)
        )
        
        // Debounce rapid changes
        var lastEventTime: Date?
        
        source.setEventHandler { [weak self] in
            let now = Date()
            let shouldProcess: Bool
            
            if let lastTime = lastEventTime {
                shouldProcess = now.timeIntervalSince(lastTime) >= Double(debounceMs) / 1000.0
            } else {
                shouldProcess = true
            }
            
            if shouldProcess {
                lastEventTime = now
                Task { [weak self] in
                    await self?.dispatchEvent(onChange)
                }
            }
        }
        
        source.setCancelHandler {
            close(fd)
        }
        
        source.resume()
        
        // Store source and handler
        sourceDict[path] = source
        handlerDict[path] = onChange
    }
    
    /// Stop watching a path
    public func stopWatching(path: String) {
        if let source = sourceDict.removeValue(forKey: path) {
            source.cancel()
        }
        handlerDict.removeValue(forKey: path)
    }
    
    /// Stop watching all paths
    public func stopWatchingAll() {
        for (_, source) in sourceDict {
            source.cancel()
        }
        sourceDict.removeAll()
        handlerDict.removeAll()
    }
    
    /// Check if currently watching a path
    public func isWatching(path: String) -> Bool {
        return sourceDict[path] != nil
    }
    
    // MARK: - Private Helpers
    
    nonisolated private func dispatchEvent(_ handler: @escaping (FileSystemEvent) -> Void) {
        // In real implementation, would map system events to FileSystemEvent
        handler(.modified)
    }
    
    deinit {
        for (_, source) in sourceDict {
            source.cancel()
        }
    }
}

/// Errors when starting a watcher (file missing, descriptor could not be opened).
public enum FileSystemWatcherError: LocalizedError {
    case pathNotFound(String)
    case cannotOpenPath(String)
    
    public var errorDescription: String? {
        switch self {
        case .pathNotFound(let path):
            return "Path not found: \(path)"
        case .cannotOpenPath(let path):
            return "Cannot open path for monitoring: \(path)"
        }
    }
}
