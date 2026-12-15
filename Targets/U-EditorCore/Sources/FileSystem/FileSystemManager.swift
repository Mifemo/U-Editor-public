import Foundation

/// Core file system manager with CRUD operations and atomic writes
public actor FileSystemManager {
    private let fileManager: FileManager
    private let securityManager: FileSecurityManager
    
    // Metadata cache to avoid repeated file system calls
    private var metadataCache: [String: FileMetadata] = [:]
    private let cacheExpiration: TimeInterval = 5.0 // seconds
    
    public init(
        fileManager: FileManager = .default,
        securityManager: FileSecurityManager = FileSecurityManager()
    ) {
        self.fileManager = fileManager
        self.securityManager = securityManager
    }
    
    // MARK: - Project Loading
    
    /// Load project recursively from a path
    public func loadProjectFromPath(_ path: String, options: LoadOptions = LoadOptions()) async throws -> ProjectNode {
        // A trailing slash would shift every relative path by one character.
        let root = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        let url = URL(fileURLWithPath: root)
        return try await loadNodeRecursive(at: url, rootPath: root, options: options)
    }
    
    /// Create a security bookmark for the project
    public func createProjectBookmark(for path: String) async throws {
        let url = URL(fileURLWithPath: path)
        try await securityManager.createBookmark(for: url, key: path)
    }
    
    // MARK: - File Operations
    
    /// Create a new file with content
    public func createFile(at path: String, content: String) async throws {
        guard let data = content.data(using: .utf8) else {
            throw FileSystemError.encodingFailed
        }
        try await createFile(at: path, data: data)
    }
    
    /// Create a new file with data
    public func createFile(at path: String, data: Data) async throws {
        // Create parent directories if needed
        let parentPath = (path as NSString).deletingLastPathComponent
        if !fileManager.fileExists(atPath: parentPath) {
            try fileManager.createDirectory(atPath: parentPath, withIntermediateDirectories: true)
        }
        
        // Write with atomic operation
        let tempPath = parentPath + "/.tmp_\(UUID().uuidString)"
        try data.write(to: URL(fileURLWithPath: tempPath), options: [.atomic])
        
        // Move temp file to final location
        try fileManager.moveItem(atPath: tempPath, toPath: path)
        
        // Invalidate cache
        metadataCache.removeValue(forKey: path)
    }
    
    /// Reads a text file. Without `encoding` the encoding is detected (byte order mark, UTF-8, Windows/ISO Latin 1);
    /// the text comes back with "\n" line endings and the file's format is remembered for writing it back.
    public func readFile(at path: String, encoding: String.Encoding? = nil) async throws -> String {
        let data = try await readFileData(at: path)
        if let encoding, encoding != .utf8 {
            guard let decoded = TextFileFormat.decode(data, as: encoding) else { throw FileSystemError.encodingFailed }
            TextFileFormats.shared.set(decoded.format, for: path)
            return decoded.text
        }
        let decoded = TextFileFormat.decode(data)
        TextFileFormats.shared.set(decoded.format, for: path)
        return decoded.text
    }
    
    /// Read file content as data
    public func readFileData(at path: String) async throws -> Data {
        let url = URL(fileURLWithPath: path)
        return try Data(contentsOf: url)
    }
    
    /// Write file content (overwrites existing)
    /// Writes a text file in the format it was read in (encoding, byte order mark, line endings); new files are UTF-8
    /// with LF.
    public func writeFile(at path: String, content: String) async throws {
        guard let data = TextFileFormats.shared.format(for: path).encode(content) else {
            throw FileSystemError.encodingFailed
        }
        try await writeFile(at: path, data: data)
    }
    
    /// Write file data (overwrites existing)
    public func writeFile(at path: String, data: Data) async throws {
        let url = URL(fileURLWithPath: path)
        
        // Atomic write via temp file
        let parentPath = (path as NSString).deletingLastPathComponent
        let tempPath = parentPath + "/.tmp_\(UUID().uuidString)"
        
        try data.write(to: URL(fileURLWithPath: tempPath), options: [.atomic])
        if fileManager.fileExists(atPath: path) {
            _ = try fileManager.replaceItemAt(url, withItemAt: URL(fileURLWithPath: tempPath))
        } else {
            // First save of a new file ("Save As" to a new name): there is nothing to replace.
            try fileManager.moveItem(atPath: tempPath, toPath: path)
        }
        
        metadataCache.removeValue(forKey: path)
    }
    
    /// Delete a file or folder
    public func deleteFile(at path: String) async throws {
        try fileManager.removeItem(atPath: path)
        metadataCache.removeValue(forKey: path)
    }
    
    /// Rename a file
    public func renameFile(at path: String, to newName: String) async throws -> String {
        let parentPath = (path as NSString).deletingLastPathComponent
        let newPath = (parentPath as NSString).appendingPathComponent(newName)
        
        try fileManager.moveItem(atPath: path, toPath: newPath)
        metadataCache.removeValue(forKey: path)
        metadataCache.removeValue(forKey: newPath)
        
        return newPath
    }
    
    /// Move a file to a different directory
    public func moveFile(from fromPath: String, to toPath: String) async throws {
        // Create destination directory if needed
        let parentPath = (toPath as NSString).deletingLastPathComponent
        if !fileManager.fileExists(atPath: parentPath) {
            try fileManager.createDirectory(atPath: parentPath, withIntermediateDirectories: true)
        }
        
        try fileManager.moveItem(atPath: fromPath, toPath: toPath)
        metadataCache.removeValue(forKey: fromPath)
        metadataCache.removeValue(forKey: toPath)
    }
    
    /// Duplicate a file
    public func duplicateFile(at path: String) async throws -> String {
        let baseName = (path as NSString).lastPathComponent
        let parentPath = (path as NSString).deletingLastPathComponent
        let nameWithoutExt = (baseName as NSString).deletingPathExtension
        let ext = (baseName as NSString).pathExtension
        
        var newPath: String
        var counter = 1
        repeat {
            let newName = ext.isEmpty 
                ? "\(nameWithoutExt) copy \(counter)"
                : "\(nameWithoutExt) copy \(counter).\(ext)"
            newPath = (parentPath as NSString).appendingPathComponent(newName)
            counter += 1
        } while fileManager.fileExists(atPath: newPath)
        
        try fileManager.copyItem(atPath: path, toPath: newPath)
        metadataCache.removeValue(forKey: newPath)
        
        return newPath
    }
    
    // MARK: - File Information
    
    /// Get file attributes
    public func attributes(at path: String) async throws -> FileSystemAttributes {
        let url = URL(fileURLWithPath: path)
        let attrs = try fileManager.attributesOfItem(atPath: path)
        
        return FileSystemAttributes(
            size: attrs[.size] as? Int64 ?? 0,
            modificationDate: attrs[.modificationDate] as? Date ?? Date(),
            creationDate: attrs[.creationDate] as? Date,
            isHidden: (try url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false
        )
    }
    
    /// Check if path exists and is a directory
    public func isDirectory(at path: String) -> Bool {
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }
    
    // MARK: - Private Helpers
    
    /// Which entries `loadProjectFromPath` skips.
    public struct LoadOptions: Sendable {
        public var excludedNames: Set<String>
        public var showHidden: Bool

        public init(excludedNames: Set<String> = [], showHidden: Bool = true) {
            self.excludedNames = excludedNames
            self.showHidden = showHidden
        }
    }

    private func loadNodeRecursive(at url: URL, rootPath: String, options: LoadOptions) async throws -> ProjectNode {
        let path = url.path
        let relativePath = String(path.dropFirst(rootPath.count + 1))
        let name = url.lastPathComponent
        
        let attrs = try fileManager.attributesOfItem(atPath: path)
        let modDate = attrs[.modificationDate] as? Date ?? Date()
        let isHidden = (try url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false
        
        var isDir: ObjCBool = false
        let isDirectory = fileManager.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        
        if isDirectory {
            // Load folder recursively
            let contents = try fileManager.contentsOfDirectory(atPath: path)
            var children: [ProjectNode] = []
            
            for item in contents {
                // Excluded names (Settings > General, e.g. .git, node_modules, .build) and, unless enabled, hidden
                // files are skipped: walking them made opening big projects slow and cluttered the tree.
                if options.excludedNames.contains(item) { continue }
                if !options.showHidden && item.hasPrefix(".") { continue }
                let itemPath = (path as NSString).appendingPathComponent(item)
                let itemUrl = URL(fileURLWithPath: itemPath)
                
                do {
                    let node = try await loadNodeRecursive(at: itemUrl, rootPath: rootPath, options: options)
                    children.append(node)
                } catch {
                    // Skip files/folders we can't read
                    continue
                }
            }
            // Folders first, then files; natural, case-insensitive order ("file2" before "file10").
            children.sort { lhs, rhs in
                if lhs.isFolder != rhs.isFolder { return lhs.isFolder }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            
            let folder = ProjectFolder(
                path: relativePath.isEmpty ? "." : relativePath,
                name: name,
                modificationDate: modDate,
                isHidden: isHidden,
                children: children,
                isExpanded: false
            )
            return .folder(folder)
        } else {
            // Load file
            let size = attrs[.size] as? Int64 ?? 0
            let typeStr = "public.plain-text"
            
            let file = ProjectFile(
                path: relativePath,
                name: name,
                size: size,
                modificationDate: modDate,
                type: typeStr,
                isHidden: isHidden
            )
            return .file(file)
        }
    }
}

/// Basic facts about a file: size, dates, permissions.
public struct FileMetadata {
    public let size: Int64
    public let modificationDate: Date
    public let createdAt: Date
    
    public init(size: Int64, modificationDate: Date, createdAt: Date) {
        self.size = size
        self.modificationDate = modificationDate
        self.createdAt = createdAt
    }
}

/// Raw attribute dictionary values of a file.
public struct FileSystemAttributes {
    public let size: Int64
    public let modificationDate: Date
    public let creationDate: Date?
    public let isHidden: Bool
}

/// Errors of the file manager (not found, permission denied, encoding problems, I/O).
public enum FileSystemError: LocalizedError {
    case pathNotFound(String)
    case permissionDenied(String)
    case encodingFailed
    case operationFailed(reason: String)
    
    public var errorDescription: String? {
        switch self {
        case .pathNotFound(let path):
            return "Path not found: \(path)"
        case .permissionDenied(let path):
            return "Permission denied: \(path)"
        case .encodingFailed:
            return "The file is not UTF-8 text"
        case .operationFailed(let reason):
            return "Operation failed: \(reason)"
        }
    }
}
