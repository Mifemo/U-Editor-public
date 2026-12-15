import Foundation

/// Reads and writes one file through a security-scoped bookmark: access is started before each operation and released afterwards, so sandboxed access never leaks.
public actor BookmarkedFileHandle {
    private let securityManager: FileSecurityManager
    private let path: String
    private let fileManager: FileManager
    
    public init(
        path: String,
        securityManager: FileSecurityManager,
        fileManager: FileManager = .default
    ) {
        self.path = path
        self.securityManager = securityManager
        self.fileManager = fileManager
    }
    
    // MARK: - File Operations
    
    /// Read file contents as Data
    public func readData() async throws -> Data {
        let url = try await securityManager.startAccessing(for: path)
        defer { Task { try? await securityManager.stopAccessing(for: path) } }
        
        do {
            return try Data(contentsOf: url)
        } catch {
            throw FileAccessError.readFailed(path: path, underlyingError: error)
        }
    }
    
    /// Read file contents as String
    public func readString(encoding: String.Encoding = .utf8) async throws -> String {
        let data = try await readData()
        guard let content = String(data: data, encoding: encoding) else {
            throw FileAccessError.encodingMismatch(path: path)
        }
        return content
    }
    
    /// Write data to file (creates or overwrites)
    public func write(data: Data) async throws {
        let url = try await securityManager.startAccessing(for: path)
        defer { Task { try? await securityManager.stopAccessing(for: path) } }
        
        do {
            try data.write(to: url, options: [.atomic])
        } catch {
            throw FileAccessError.writeFailed(path: path, underlyingError: error)
        }
    }
    
    /// Write string to file
    public func write(string: String, encoding: String.Encoding = .utf8) async throws {
        guard let data = string.data(using: encoding) else {
            throw FileAccessError.encodingMismatch(path: path)
        }
        try await write(data: data)
    }
    
    /// Append data to file
    public func append(data: Data) async throws {
        let url = try await securityManager.startAccessing(for: path)
        defer { Task { try? await securityManager.stopAccessing(for: path) } }
        
        do {
            if fileManager.fileExists(atPath: url.path) {
                let fileHandle = try FileHandle(forWritingTo: url)
                defer { try? fileHandle.close() }
                fileHandle.seekToEndOfFile()
                fileHandle.write(data)
            } else {
                try data.write(to: url, options: [.atomic])
            }
        } catch {
            throw FileAccessError.writeFailed(path: path, underlyingError: error)
        }
    }
    
    /// Get file attributes
    public func attributes() async throws -> FileSystemAttributes {
        let url = try await securityManager.startAccessing(for: path)
        defer { Task { try? await securityManager.stopAccessing(for: path) } }
        
        do {
            let attrs = try fileManager.attributesOfItem(atPath: url.path)
            return FileSystemAttributes(
                size: attrs[.size] as? Int64 ?? 0,
                modificationDate: attrs[.modificationDate] as? Date ?? Date(),
                creationDate: attrs[.creationDate] as? Date,
                isHidden: (try url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false
            )
        } catch {
            throw FileAccessError.attributesFailed(path: path, underlyingError: error)
        }
    }
    
    /// Delete file
    public func delete() async throws {
        let url = try await securityManager.startAccessing(for: path)
        defer { Task { try? await securityManager.stopAccessing(for: path) } }
        
        do {
            try fileManager.removeItem(at: url)
        } catch {
            throw FileAccessError.deleteFailed(path: path, underlyingError: error)
        }
    }
}

/// Errors of `BookmarkedFileHandle`: read, write, delete and attribute failures (with the underlying error) and encoding mismatches.
public enum FileAccessError: LocalizedError {
    case readFailed(path: String, underlyingError: Error)
    case writeFailed(path: String, underlyingError: Error)
    case deleteFailed(path: String, underlyingError: Error)
    case attributesFailed(path: String, underlyingError: Error)
    case encodingMismatch(path: String)
    
    public var errorDescription: String? {
        switch self {
        case .readFailed(let path, _):
            return "Failed to read file at: \(path)"
        case .writeFailed(let path, _):
            return "Failed to write file at: \(path)"
        case .deleteFailed(let path, _):
            return "Failed to delete file at: \(path)"
        case .attributesFailed(let path, _):
            return "Failed to get attributes for: \(path)"
        case .encodingMismatch(let path):
            return "Text encoding mismatch for file: \(path)"
        }
    }
}
