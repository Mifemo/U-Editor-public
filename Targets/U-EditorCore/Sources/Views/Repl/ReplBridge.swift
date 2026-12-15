import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// The interpreter chosen per project (Environment pane ▸ Python Interpreter). Stored in the user defaults, keyed by
/// the project folder; the Python pack's run command and REPL use it.
enum PythonInterpreterSelection {
    private static let key = "pythonInterpreterByWorkspace"

    static func selected(forWorkspace root: String?) -> PythonInterpreter? {
        guard let root, !root.isEmpty,
              let all = UserDefaults.standard.dictionary(forKey: key) as? [String: String],
              let json = all[root], let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PythonInterpreter.self, from: data)
    }

    static func set(_ interpreter: PythonInterpreter?, forWorkspace root: String) {
        guard !root.isEmpty else { return }
        var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: String]) ?? [:]
        if let interpreter, let data = try? JSONEncoder().encode(interpreter), let json = String(data: data, encoding: .utf8) {
            all[root] = json
        } else {
            all.removeValue(forKey: root)
        }
        UserDefaults.standard.set(all, forKey: key)
    }
}

/// What the helper scripts of the running REPLs write to a temp folder (variables, plots, data frames), watched with
/// `FileSystemWatcher`. One per window; it feeds the Environment pane.
@MainActor
final class ReplBridge: ObservableObject {
    @Published private(set) var snapshot = ReplEnvironmentSnapshot()
    @Published private(set) var plots: [URL] = []
    @Published private(set) var tables: [ReplTable] = []
    @Published private(set) var interpreters: [PythonInterpreter] = []
    @Published private(set) var interpreter: PythonInterpreter?
    /// True once a REPL with a helper script was started in this window.
    @Published private(set) var isActive = false

    private var directory: URL?
    private var watchedPaths: [String] = []
    private let watcher = FileSystemWatcher()
    private var reloadTask: Task<Void, Never>?

    private struct Loaded: Sendable {
        var snapshot: ReplEnvironmentSnapshot?
        var plots: [URL]
        var tables: [ReplTable]
    }

    /// Finds the interpreters of `projectRoot` and restores the choice made for it.
    func refreshInterpreters(projectRoot: String) {
        let fm = FileManager.default
        interpreters = PythonInterpreterDetector.detect(
            projectRoot: projectRoot.isEmpty ? nil : projectRoot,
            environment: ProcessInfo.processInfo.environment,
            home: NSHomeDirectory(),
            fileExists: { fm.isExecutableFile(atPath: $0) || fm.fileExists(atPath: $0) },
            listDirectory: { (try? fm.contentsOfDirectory(atPath: $0)) ?? [] })
        interpreter = PythonInterpreterSelection.selected(forWorkspace: projectRoot)
    }

    func chooseInterpreter(_ choice: PythonInterpreter?, projectRoot: String) {
        interpreter = choice
        PythonInterpreterSelection.set(choice, forWorkspace: projectRoot)
    }

    /// Creates the folder, writes the helper script of `languageId` and starts watching. Returns the environment
    /// variables the REPL needs to load the helper (empty for languages without one).
    func prepare(languageId: String) -> [String: String] {
        guard let helper = ReplBridgeLayout.helperScript(languageId: languageId) else { return [:] }
        let fm = FileManager.default
        let root: URL
        if let directory { root = directory } else {
            root = fm.temporaryDirectory.appendingPathComponent("U-Editor-REPL-\(UUID().uuidString)", isDirectory: true)
            directory = root
        }
        let plotsURL = root.appendingPathComponent(ReplBridgeLayout.plotsFolder, isDirectory: true)
        let dataURL = root.appendingPathComponent(ReplBridgeLayout.dataFolder, isDirectory: true)
        let script = root.appendingPathComponent(helper.fileName)
        do {
            try fm.createDirectory(at: plotsURL, withIntermediateDirectories: true)
            try fm.createDirectory(at: dataURL, withIntermediateDirectories: true)
            try helper.source.write(to: script, atomically: true, encoding: .utf8)
        } catch {
            return [:]
        }
        isActive = true
        startWatching([root.path, plotsURL.path, dataURL.path])
        return ReplBridgeLayout.environment(languageId: languageId, directory: root.path, scriptPath: script.path)
    }

    /// Where `prepare` wrote the helper script of `languageId`, or nil before `prepare` or without a helper.
    func helperPath(languageId: String) -> String? {
        guard let directory, let helper = ReplBridgeLayout.helperScript(languageId: languageId) else { return nil }
        return directory.appendingPathComponent(helper.fileName).path
    }

    private func startWatching(_ paths: [String]) {
        let new = paths.filter { !watchedPaths.contains($0) }
        guard !new.isEmpty else { return }
        watchedPaths += new
        let watcher = watcher
        Task {
            for path in new {
                do {
                    try await watcher.startWatching(path: path, debounceMs: 100) { _ in
                        Task { @MainActor in self.scheduleReload() }
                    }
                } catch {
                    // The folder is gone (window closing); nothing to show.
                }
            }
        }
    }

    /// Reads the folder shortly after the last change, and once more later: the watcher drops events that come
    /// quickly after one it handled.
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [self] in
            for delay in [150_000_000, 700_000_000] as [UInt64] {
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let directory else { return }
                let loaded = await Task.detached { Self.read(directory) }.value
                if let snap = loaded.snapshot, snap != snapshot { snapshot = snap }
                if loaded.plots != plots { plots = loaded.plots }
                if loaded.tables != tables { tables = loaded.tables }
            }
        }
    }

    private nonisolated static func read(_ root: URL) -> Loaded {
        let fm = FileManager.default
        let snap = (try? Data(contentsOf: root.appendingPathComponent(ReplBridgeLayout.environmentFile)))
            .flatMap { ReplBridgeLayout.decodeEnvironment($0) }
        let plotsURL = root.appendingPathComponent(ReplBridgeLayout.plotsFolder, isDirectory: true)
        let plotNames = ReplBridgeLayout.sortedPlots((try? fm.contentsOfDirectory(atPath: plotsURL.path)) ?? [])
        let dataURL = root.appendingPathComponent(ReplBridgeLayout.dataFolder, isDirectory: true)
        let tableFiles = ((try? fm.contentsOfDirectory(atPath: dataURL.path)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
        let tables = tableFiles.compactMap { name in
            (try? Data(contentsOf: dataURL.appendingPathComponent(name))).flatMap { ReplBridgeLayout.decodeTable($0) }
        }
        return Loaded(snapshot: snap, plots: plotNames.map { plotsURL.appendingPathComponent($0) }, tables: tables)
    }

    /// Stops watching and deletes the folder (window closing).
    func stop() {
        reloadTask?.cancel()
        let watcher = watcher
        let paths = watchedPaths
        watchedPaths = []
        Task { for path in paths { await watcher.stopWatching(path: path) } }
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
        isActive = false
    }
}
#endif
