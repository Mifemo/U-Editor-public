import Foundation

/// What the editor restores on the next launch when "Restore tabs on launch" is enabled in the preferences:
/// the open project folder, the open files in tab order and the active file.
///
/// Only paths are stored (not file contents), so a restored session always shows the current text on disk.
public struct EditorSession: Codable, Equatable, Sendable {
    public var projectPath: String?
    public var openFiles: [String]
    public var activeFile: String?

    public init(projectPath: String? = nil, openFiles: [String] = [], activeFile: String? = nil) {
        self.projectPath = projectPath
        self.openFiles = openFiles
        self.activeFile = activeFile
    }
}

/// Persists the `EditorSession` in `UserDefaults` as JSON.
public enum SessionStore {
    static let key = "UEditorSession"

    /// Stores `session`. An empty session (no project, no files) removes the saved one.
    public static func save(_ session: EditorSession, defaults: UserDefaults = .standard) {
        if session.projectPath == nil && session.openFiles.isEmpty {
            defaults.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: key)
        }
    }

    /// The saved session, or nil if there is none or it cannot be decoded.
    public static func load(defaults: UserDefaults = .standard) -> EditorSession? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(EditorSession.self, from: data)
    }

    /// Removes the saved session.
    public static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    /// Drops files and folders that no longer exist and makes sure `activeFile` is one of the open files.
    public static func pruned(_ session: EditorSession, fileManager: FileManager = .default) -> EditorSession {
        var result = session
        if let project = result.projectPath {
            var isDirectory: ObjCBool = false
            if !(fileManager.fileExists(atPath: project, isDirectory: &isDirectory) && isDirectory.boolValue) {
                result.projectPath = nil
            }
        }
        var seen = Set<String>()
        result.openFiles = result.openFiles.filter { path in
            fileManager.fileExists(atPath: path) && seen.insert(path).inserted
        }
        if let active = result.activeFile, !result.openFiles.contains(active) {
            result.activeFile = result.openFiles.last
        }
        return result
    }
}
