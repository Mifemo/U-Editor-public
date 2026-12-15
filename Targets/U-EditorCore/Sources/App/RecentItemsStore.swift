import Foundation
#if os(macOS)
import AppKit
#endif

/// Recently opened projects (folders) and files, newest first, shown on the start screen.
/// Also reported to `NSDocumentController`, so they appear in File ▸ Open Recent and the Dock menu.
final class RecentItemsStore: ObservableObject {
    static let shared = RecentItemsStore()

    static let projectsKey = "recent.projects"
    static let filesKey = "recent.files"
    static let limit = 15

    @Published private(set) var projects: [String]
    @Published private(set) var files: [String]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        projects = defaults.stringArray(forKey: Self.projectsKey) ?? []
        files = defaults.stringArray(forKey: Self.filesKey) ?? []
    }

    func addProject(_ path: String) {
        projects = Self.adding(path, to: projects)
        defaults.set(projects, forKey: Self.projectsKey)
        noteRecent(path)
    }

    func addFile(_ path: String) {
        guard !path.isEmpty else { return }
        files = Self.adding(path, to: files)
        defaults.set(files, forKey: Self.filesKey)
        noteRecent(path)
    }

    func remove(_ path: String) {
        #if os(macOS)
        SpotlightIndexer.remove(path: path)
        #endif
        projects.removeAll { $0 == path }
        files.removeAll { $0 == path }
        defaults.set(projects, forKey: Self.projectsKey)
        defaults.set(files, forKey: Self.filesKey)
    }

    func clear() {
        projects = []
        files = []
        defaults.removeObject(forKey: Self.projectsKey)
        defaults.removeObject(forKey: Self.filesKey)
        #if os(macOS)
        NSDocumentController.shared.clearRecentDocuments(nil)
        SpotlightIndexer.removeAll()
        #endif
    }

    /// Entries whose file or folder still exists.
    var existingProjects: [String] { projects.filter { FileManager.default.fileExists(atPath: $0) } }
    var existingFiles: [String] { files.filter { FileManager.default.fileExists(atPath: $0) } }

    /// `path` moved to the front, without duplicates, capped at `limit`.
    static func adding(_ path: String, to list: [String]) -> [String] {
        Array(([path] + list.filter { $0 != path }).prefix(limit))
    }

    /// The menu title of `path`: its name, plus its folder when another entry has the same name ("README.md — ~/a").
    static func menuTitle(for path: String, among paths: [String]) -> String {
        let name = (path as NSString).lastPathComponent
        guard paths.contains(where: { $0 != path && ($0 as NSString).lastPathComponent == name }) else { return name }
        return name + " — " + ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }

    private func noteRecent(_ path: String) {
        #if os(macOS)
        NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path))
        SpotlightIndexer.index(path: path)
        #endif
    }
}
