import Foundation

/// Persists and resolves security-scoped bookmarks so the sandboxed app can re-open user-chosen files/folders
/// across launches.
///
/// Bookmarks are stored as a JSON dictionary (`key -> bookmark Data`) in `UserDefaults`; resolved URLs are
/// cached in memory. Typical flow: `createBookmark` after an open panel, later `startAccessing` -> work ->
/// `stopAccessing`. Calls are reference counted per key, so every successful `startAccessing` must be
/// balanced by one `stopAccessing`; extra `stopAccessing` calls are ignored and any access still open is
/// released when the manager is deallocated. If the stored JSON cannot be decoded, the raw data is kept under
/// `<key>.corrupt` instead of being silently overwritten.
public actor FileSecurityManager {
    private static let bookmarkStorageKey = "com.u-editor.file-bookmarks"
    private var activeBookmarks: [String: URL] = [:] // path → resolved URL
    private var accessCounts: [String: Int] = [:]      // path → open startAccessing calls
    private let userDefaults: UserDefaults
    
    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.activeBookmarks = [:]
    }
    
    // MARK: - Bookmark Lifecycle
    
    /// Create and store a security-scoped bookmark for a file/folder
    /// - Parameters:
    ///   - url: The file URL to bookmark
    ///   - path: Unique key for storage (typically relative path from project root)
    /// - Throws: If bookmark creation fails
    public func createBookmark(for url: URL, key path: String) throws {
        let bookmarkData = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        
        // Store in UserDefaults
        var bookmarks = loadBookmarks()
        bookmarks[path] = bookmarkData
        saveBookmarks(bookmarks)
        
        // Cache resolved URL
        activeBookmarks[path] = url
    }
    
    /// Resolve and access a bookmarked file
    /// - Parameter path: The bookmark key
    /// - Returns: URL with security scope active; caller must call stopAccessing()
    /// - Throws: If bookmark resolution fails
    public func resolveBookmark(for path: String) throws -> URL {
        // Check cache first
        if let cachedURL = activeBookmarks[path] {
            return cachedURL
        }
        
        // Load from UserDefaults
        let bookmarks = loadBookmarks()
        guard let bookmarkData = bookmarks[path] else {
            throw FileSecurityError.bookmarkNotFound(path: path)
        }
        
        // Resolve bookmark
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        
        // Update if stale
        if isStale {
            try createBookmark(for: url, key: path)
        }
        
        // Cache and return
        activeBookmarks[path] = url
        return url
    }
    
    /// Start accessing a security-scoped resource
    /// MUST be paired with stopAccessing()
    public func startAccessing(for path: String) throws -> URL {
        let url = try resolveBookmark(for: path)
        let success = url.startAccessingSecurityScopedResource()
        guard success else {
            throw FileSecurityError.accessDenied(path: path)
        }
        accessCounts[path, default: 0] += 1
        return url
    }
    
    /// Stop accessing a security-scoped resource
    public func stopAccessing(for path: String) throws {
        guard let count = accessCounts[path], count > 0 else { return } // unbalanced call: ignore
        let url = try resolveBookmark(for: path)
        url.stopAccessingSecurityScopedResource()
        accessCounts[path] = count - 1
    }
    
    // MARK: - Bookmark Management
    
    /// Delete bookmark for a path
    public func deleteBookmark(for path: String) {
        var bookmarks = loadBookmarks()
        bookmarks.removeValue(forKey: path)
        saveBookmarks(bookmarks)
        if let url = activeBookmarks[path], let count = accessCounts[path], count > 0 {
            for _ in 0..<count { url.stopAccessingSecurityScopedResource() }
        }
        accessCounts.removeValue(forKey: path)
        activeBookmarks.removeValue(forKey: path)
    }
    
    /// Check if bookmark exists
    public func hasBookmark(for path: String) -> Bool {
        let bookmarks = loadBookmarks()
        return bookmarks[path] != nil
    }
    
    /// List all bookmarked paths
    public func listBookmarks() -> [String] {
        let bookmarks = loadBookmarks()
        return Array(bookmarks.keys)
    }
    
    // MARK: - Private Helpers
    
    private func loadBookmarks() -> [String: Data] {
        guard let data = userDefaults.data(forKey: Self.bookmarkStorageKey) else {
            return [:]
        }
        
        do {
            let decoder = JSONDecoder()
            return try decoder.decode([String: Data].self, from: data)
        } catch {
            // Keep the unreadable payload so a later save does not destroy the user's bookmarks.
            userDefaults.set(data, forKey: Self.bookmarkStorageKey + ".corrupt")
            return [:]
        }
    }
    
    private func saveBookmarks(_ bookmarks: [String: Data]) {
        do {
            let encoder = JSONEncoder()
            let data = try encoder.encode(bookmarks)
            userDefaults.set(data, forKey: Self.bookmarkStorageKey)
        } catch {
            // Log error but don't crash
            print("Failed to save bookmarks: \(error)")
        }
    }
    
    deinit {
        // Clean up active security-scoped access
        for (path, count) in accessCounts where count > 0 {
            guard let url = activeBookmarks[path] else { continue }
            for _ in 0..<count { url.stopAccessingSecurityScopedResource() }
        }
    }
}

/// Errors of bookmark handling (bookmark not found, access denied, creation failed).
public enum FileSecurityError: LocalizedError {
    case bookmarkNotFound(path: String)
    case accessDenied(path: String)
    case bookmarkCreationFailed
    
    public var errorDescription: String? {
        switch self {
        case .bookmarkNotFound(let path):
            return "Bookmark not found for path: \(path)"
        case .accessDenied(let path):
            return "Access denied for path: \(path)"
        case .bookmarkCreationFailed:
            return "Failed to create security-scoped bookmark"
        }
    }
}
