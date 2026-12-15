import Foundation

/// Stores project-level configuration and state
public struct ProjectMetadata: Codable, Identifiable, Sendable {
    public let id: UUID  // Unique project identifier
    public let rootPath: String
    public let name: String
    
    public var recentFiles: [String] = []  // Paths relative to rootPath (FIFO, capped at ~20)
    public var favoriteNodes: Set<String> = []  // Paths to favorite files/folders
    public var bookmarkedResources: [String: Data] = [:]  // path → security-scoped bookmark Data
    public var createdAt: Date = Date()
    public var modifiedAt: Date = Date()
    
    // Encoding preferences per folder/file path
    public var encodingPreferences: [String: String.Encoding] = [:]
    
    // Ignore patterns (like .gitignore) - paths to exclude from indexing/display
    public var ignorePatterns: [String] = [".git", ".gitignore", "node_modules", ".DS_Store", ".swiftpm"]
    
    private let recentFilesCapacity = 20  // Maximum number of recent files to track
    
    public init(rootPath: String, name: String? = nil) {
        self.id = UUID()
        self.rootPath = rootPath
        self.name = name ?? URL(fileURLWithPath: rootPath).lastPathComponent
        self.createdAt = Date()
        self.modifiedAt = Date()
    }
    
    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case id, rootPath, name, recentFiles, favoriteNodes, bookmarkedResources
        case createdAt, modifiedAt, encodingPreferences, ignorePatterns
    }
    
    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        rootPath = try container.decode(String.self, forKey: .rootPath)
        name = try container.decode(String.self, forKey: .name)
        recentFiles = try container.decode([String].self, forKey: .recentFiles)
        favoriteNodes = try container.decode(Set<String>.self, forKey: .favoriteNodes)
        bookmarkedResources = try container.decode([String: Data].self, forKey: .bookmarkedResources)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        modifiedAt = try container.decode(Date.self, forKey: .modifiedAt)
        
        let encodingPrefsRaw = try container.decodeIfPresent([String: UInt].self, forKey: .encodingPreferences) ?? [:]
        encodingPreferences = encodingPrefsRaw.mapValues { String.Encoding(rawValue: $0) }
        
        ignorePatterns = try container.decodeIfPresent([String].self, forKey: .ignorePatterns)
            ?? [".git", ".gitignore", "node_modules", ".DS_Store", ".swiftpm"]
    }
    
    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(rootPath, forKey: .rootPath)
        try container.encode(name, forKey: .name)
        try container.encode(recentFiles, forKey: .recentFiles)
        try container.encode(favoriteNodes, forKey: .favoriteNodes)
        try container.encode(bookmarkedResources, forKey: .bookmarkedResources)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(modifiedAt, forKey: .modifiedAt)
        
        let encodingPrefsRaw = encodingPreferences.mapValues { $0.rawValue }
        try container.encode(encodingPrefsRaw, forKey: .encodingPreferences)
        
        try container.encode(ignorePatterns, forKey: .ignorePatterns)
    }
}

// MARK: - Recent Files Management

/// Recent files.
extension ProjectMetadata {
    /// Adds a file to the recent files list (FIFO, maintains capacity limit)
    public mutating func addRecentFile(_ path: String) {
        // Remove if it already exists to avoid duplicates
        recentFiles.removeAll { $0 == path }
        
        // Add to the beginning (most recent)
        recentFiles.insert(path, at: 0)
        
        // Maintain capacity limit
        if recentFiles.count > recentFilesCapacity {
            recentFiles.removeLast()
        }
        
        modifiedAt = Date()
    }
    
    /// Removes a file from the recent files list
    public mutating func removeRecentFile(_ path: String) {
        recentFiles.removeAll { $0 == path }
        modifiedAt = Date()
    }
    
    /// Clears all recent files
    public mutating func clearRecentFiles() {
        recentFiles.removeAll()
        modifiedAt = Date()
    }
}

// MARK: - Favorites Management

/// Favorites.
extension ProjectMetadata {
    /// Sets the favorite status of a path
    public mutating func setFavorite(_ path: String, _ isFavorite: Bool) {
        if isFavorite {
            favoriteNodes.insert(path)
        } else {
            favoriteNodes.remove(path)
        }
        modifiedAt = Date()
    }
    
    /// Checks if a path is marked as favorite
    public func isFavorite(_ path: String) -> Bool {
        return favoriteNodes.contains(path)
    }
    
    /// Returns all favorite paths
    public func getFavorites() -> [String] {
        return Array(favoriteNodes).sorted()
    }
    
    /// Clears all favorites
    public mutating func clearFavorites() {
        favoriteNodes.removeAll()
        modifiedAt = Date()
    }
}

// MARK: - Bookmarks Management

/// Security-scoped bookmarks.
extension ProjectMetadata {
    /// Sets a security-scoped bookmark for a path
    public mutating func setBookmark(_ path: String, _ data: Data) {
        bookmarkedResources[path] = data
        modifiedAt = Date()
    }
    
    /// Gets a security-scoped bookmark for a path
    public func getBookmark(_ path: String) -> Data? {
        return bookmarkedResources[path]
    }
    
    /// Removes a bookmark for a path
    public mutating func removeBookmark(_ path: String) {
        bookmarkedResources.removeValue(forKey: path)
        modifiedAt = Date()
    }
    
    /// Clears all bookmarks
    public mutating func clearBookmarks() {
        bookmarkedResources.removeAll()
        modifiedAt = Date()
    }
}

// MARK: - Ignore Patterns Management

/// Ignore patterns.
extension ProjectMetadata {
    /// Determines if a path should be ignored based on ignore patterns
    public func shouldIgnore(path: String) -> Bool {
        for pattern in ignorePatterns {
            // Check if the path contains the pattern as a path component
            let components = path.split(separator: "/", omittingEmptySubsequences: true)
            if components.contains(where: { String($0) == pattern }) {
                return true
            }
            
            // Also check if the path ends with the pattern (for files like .gitignore)
            if path.hasSuffix(pattern) {
                return true
            }
        }
        return false
    }
    
    /// Adds a new pattern to the ignore list
    public mutating func addIgnorePattern(_ pattern: String) {
        if !ignorePatterns.contains(pattern) {
            ignorePatterns.append(pattern)
            modifiedAt = Date()
        }
    }
    
    /// Removes a pattern from the ignore list
    public mutating func removeIgnorePattern(_ pattern: String) {
        ignorePatterns.removeAll { $0 == pattern }
        modifiedAt = Date()
    }
    
    /// Resets ignore patterns to defaults
    public mutating func resetIgnorePatternsToDefaults() {
        ignorePatterns = [".git", ".gitignore", "node_modules", ".DS_Store", ".swiftpm"]
        modifiedAt = Date()
    }
}

// MARK: - Encoding Preferences Management

/// Encoding preferences.
extension ProjectMetadata {
    /// Sets the encoding preference for a specific path
    public mutating func setEncodingPreference(_ path: String, _ encoding: String.Encoding) {
        encodingPreferences[path] = encoding
        modifiedAt = Date()
    }
    
    /// Gets the encoding preference for a path, with fallback to UTF-8
    public func getEncodingPreference(_ path: String) -> String.Encoding {
        // Check exact path first
        if let encoding = encodingPreferences[path] {
            return encoding
        }
        
        // Check parent directories
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        for i in stride(from: components.count - 1, through: 1, by: -1) {
            let parentPath = "/" + components.prefix(i).joined(separator: "/")
            if let encoding = encodingPreferences[parentPath] {
                return encoding
            }
        }
        
        // Default to UTF-8
        return .utf8
    }
    
    /// Removes encoding preference for a path
    public mutating func removeEncodingPreference(_ path: String) {
        encodingPreferences.removeValue(forKey: path)
        modifiedAt = Date()
    }
    
    /// Clears all encoding preferences
    public mutating func clearEncodingPreferences() {
        encodingPreferences.removeAll()
        modifiedAt = Date()
    }
}

// MARK: - Validation and Utilities

/// Root path validation.
extension ProjectMetadata {
    /// Validates that the root path exists
    public func isRootPathValid() -> Bool {
        let fileManager = FileManager.default
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: rootPath, isDirectory: &isDir) && isDir.boolValue
    }
    
    /// Gets the absolute path for a relative path
    public func absolutePath(for relativePath: String) -> String {
        if relativePath.hasPrefix("/") {
            return rootPath + relativePath
        } else {
            return rootPath + "/" + relativePath
        }
    }
    
    /// Gets the relative path from an absolute path
    public func relativePath(for absolutePath: String) -> String? {
        guard absolutePath.hasPrefix(rootPath) else { return nil }
        
        let relativePath = String(absolutePath.dropFirst(rootPath.count))
        return relativePath.isEmpty ? "/" : relativePath
    }
    
    /// Returns basic metadata summary
    public var summary: String {
        return "\(name) at \(rootPath) (ID: \(id.uuidString))"
    }
}

// MARK: - Hashable Conformance

/// Hashing and equality by project identity.
extension ProjectMetadata: Hashable {
    public static func == (lhs: ProjectMetadata, rhs: ProjectMetadata) -> Bool {
        return lhs.id == rhs.id
    }
    
    /// Hashes by identity (`id`), consistent with `==`.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
