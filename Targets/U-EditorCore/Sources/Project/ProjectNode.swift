import Foundation

/// Represents a node in the project's file/folder hierarchy
public enum ProjectNode: Codable, Identifiable {
    case file(ProjectFile)
    case folder(ProjectFolder)
    
    public var id: String { path }
    
    public var path: String {
        switch self {
        case .file(let file):
            return file.path
        case .folder(let folder):
            return folder.path
        }
    }
    
    public var name: String {
        switch self {
        case .file(let file):
            return file.name
        case .folder(let folder):
            return folder.name
        }
    }
    
    public var isHidden: Bool {
        switch self {
        case .file(let file):
            return file.isHidden
        case .folder(let folder):
            return folder.isHidden
        }
    }
    
    public var modificationDate: Date {
        switch self {
        case .file(let file):
            return file.modificationDate
        case .folder(let folder):
            return folder.modificationDate
        }
    }
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case file, folder
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        if container.contains(.file) {
            let file = try container.decode(ProjectFile.self, forKey: .file)
            self = .file(file)
        } else if container.contains(.folder) {
            let folder = try container.decode(ProjectFolder.self, forKey: .folder)
            self = .folder(folder)
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "No valid ProjectNode case found"
                )
            )
        }
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        switch self {
        case .file(let file):
            try container.encode(file, forKey: .file)
        case .folder(let folder):
            try container.encode(folder, forKey: .folder)
        }
    }
}

/// Represents a file in the project
public struct ProjectFile: Codable, Identifiable {
    public let path: String  // Full path from project root
    public let name: String
    public let size: Int64   // In bytes
    public let modificationDate: Date
    public let type: String  // UTType identifier (e.g., "com.apple.swift-source")
    public let isHidden: Bool
    public let encoding: String.Encoding  // For text files
    
    public var id: String { path }
    
    public init(
        path: String,
        name: String,
        size: Int64,
        modificationDate: Date,
        type: String,
        isHidden: Bool,
        encoding: String.Encoding = .utf8
    ) {
        self.path = path
        self.name = name
        self.size = size
        self.modificationDate = modificationDate
        self.type = type
        self.isHidden = isHidden
        self.encoding = encoding
    }
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case path, name, size, modificationDate, type, isHidden, encoding
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        name = try container.decode(String.self, forKey: .name)
        size = try container.decode(Int64.self, forKey: .size)
        modificationDate = try container.decode(Date.self, forKey: .modificationDate)
        type = try container.decode(String.self, forKey: .type)
        isHidden = try container.decode(Bool.self, forKey: .isHidden)
        
        let encodingRaw = try container.decode(UInt.self, forKey: .encoding)
        encoding = String.Encoding(rawValue: encodingRaw)
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(name, forKey: .name)
        try container.encode(size, forKey: .size)
        try container.encode(modificationDate, forKey: .modificationDate)
        try container.encode(type, forKey: .type)
        try container.encode(isHidden, forKey: .isHidden)
        try container.encode(encoding.rawValue, forKey: .encoding)
    }
}

/// Represents a folder in the project
public struct ProjectFolder: Codable, Identifiable {
    public let path: String
    public let name: String
    public let modificationDate: Date
    public let isHidden: Bool
    
    public var children: [ProjectNode] = []
    public var isExpanded: Bool = false  // UI state
    
    public var id: String { path }
    
    public init(
        path: String,
        name: String,
        modificationDate: Date,
        isHidden: Bool,
        children: [ProjectNode] = [],
        isExpanded: Bool = false
    ) {
        self.path = path
        self.name = name
        self.modificationDate = modificationDate
        self.isHidden = isHidden
        self.children = children
        self.isExpanded = isExpanded
    }
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case path, name, modificationDate, isHidden, children, isExpanded
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        name = try container.decode(String.self, forKey: .name)
        modificationDate = try container.decode(Date.self, forKey: .modificationDate)
        isHidden = try container.decode(Bool.self, forKey: .isHidden)
        children = try container.decode([ProjectNode].self, forKey: .children)
        isExpanded = try container.decodeIfPresent(Bool.self, forKey: .isExpanded) ?? false
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(name, forKey: .name)
        try container.encode(modificationDate, forKey: .modificationDate)
        try container.encode(isHidden, forKey: .isHidden)
        try container.encode(children, forKey: .children)
        try container.encode(isExpanded, forKey: .isExpanded)
    }
}

// MARK: - Tree Traversal Extensions

/// Accessors on the node enum, e.g. `children()` for folders.
extension ProjectNode {
    /// Returns the children of this node if it's a folder, nil if it's a file
    public func children() -> [ProjectNode]? {
        switch self {
        case .file:
            return nil
        case .folder(let folder):
            return folder.children
        }
    }
    
    /// Returns the number of direct children
    public func childrenCount() -> Int {
        switch self {
        case .file:
            return 0
        case .folder(let folder):
            return folder.children.count
        }
    }
    
    /// Mutates this node to set its expanded state (only for folders)
    public mutating func setExpanded(_ expanded: Bool) {
        switch self {
        case .file:
            break  // Files don't have expanded state
        case .folder(var folder):
            folder.isExpanded = expanded
            self = .folder(folder)
        }
    }
    
    /// Recursively finds a node by path
    public func find(byPath targetPath: String) -> ProjectNode? {
        if path == targetPath {
            return self
        }
        
        if let folderChildren = children() {
            for child in folderChildren {
                if let found = child.find(byPath: targetPath) {
                    return found
                }
            }
        }
        
        return nil
    }
    
    /// Recursively collects all files in this node and its children
    public func allFiles() -> [ProjectFile] {
        var files: [ProjectFile] = []
        
        switch self {
        case .file(let file):
            files.append(file)
        case .folder(let folder):
            for child in folder.children {
                files.append(contentsOf: child.allFiles())
            }
        }
        
        return files
    }
    
    /// Recursively collects all folders in this node and its children
    public func allFolders() -> [ProjectFolder] {
        var folders: [ProjectFolder] = []
        
        switch self {
        case .file:
            break  // Files don't contribute folders
        case .folder(let folder):
            folders.append(folder)
            for child in folder.children {
                folders.append(contentsOf: child.allFolders())
            }
        }
        
        return folders
    }
    
    /// Recursively counts all descendant nodes
    public func descendantCount() -> Int {
        var count = 1  // Count self
        
        if let folderChildren = children() {
            for child in folderChildren {
                count += child.descendantCount()
            }
        }
        
        return count
    }
    
    /// Filters nodes recursively based on a predicate
    public func filter(_ predicate: (ProjectNode) -> Bool) -> [ProjectNode] {
        var result: [ProjectNode] = []
        
        if predicate(self) {
            result.append(self)
        }
        
        if let folderChildren = children() {
            for child in folderChildren {
                result.append(contentsOf: child.filter(predicate))
            }
        }
        
        return result
    }
}

// MARK: - Comparison and Sorting

/// Sorting: folders first, then files, each alphabetically.
extension ProjectNode {
    /// Sorts an array of ProjectNodes: folders first (alphabetically), then files (alphabetically)
    public static func sort(_ nodes: inout [ProjectNode]) {
        nodes.sort { lhs, rhs in
            // Folders come before files
            let lhsIsFolder: Bool
            if case .folder = lhs {
                lhsIsFolder = true
            } else {
                lhsIsFolder = false
            }
            
            let rhsIsFolder: Bool
            if case .folder = rhs {
                rhsIsFolder = true
            } else {
                rhsIsFolder = false
            }
            
            if lhsIsFolder != rhsIsFolder {
                return lhsIsFolder
            }
            
            // Within same type, sort alphabetically by name
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
    
    /// Returns whether this node is a folder
    public var isFolder: Bool {
        if case .folder = self {
            return true
        }
        return false
    }
    
    /// Returns whether this node is a file
    public var isFile: Bool {
        if case .file = self {
            return true
        }
        return false
    }
}

// MARK: - Convenience Extensions

/// Convenience helpers such as the parent path of a node.
extension ProjectNode {
    /// Gets the parent path of this node
    public var parentPath: String {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count > 1 else { return "/" }
        return "/" + components.dropLast().joined(separator: "/")
    }
    
    /// Gets the file extension (for files only)
    public var fileExtension: String? {
        guard case .file = self else { return nil }
        return URL(fileURLWithPath: path).pathExtension.isEmpty ? nil : URL(fileURLWithPath: path).pathExtension
    }
}

// MARK: - Hashable Conformance for use in Sets/Dicts

/// Hashing and equality by path.
extension ProjectNode: Hashable {
    public static func == (lhs: ProjectNode, rhs: ProjectNode) -> Bool {
        return lhs.path == rhs.path
    }
    
    /// Hashes by identity (`id`), consistent with `==`.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
    }
}

/// Hashing and equality by path.
extension ProjectFile: Hashable {
    public static func == (lhs: ProjectFile, rhs: ProjectFile) -> Bool {
        return lhs.path == rhs.path
    }
    
    /// Hashes by identity (`id`), consistent with `==`.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
    }
}

/// Hashing and equality by path.
extension ProjectFolder: Hashable {
    public static func == (lhs: ProjectFolder, rhs: ProjectFolder) -> Bool {
        return lhs.path == rhs.path
    }
    
    /// Hashes by identity (`id`), consistent with `==`.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(path)
    }
}
