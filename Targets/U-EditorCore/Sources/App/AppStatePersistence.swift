import Foundation

/// The part of `AppState` that is persisted: layout, theme and editor preferences (all `Codable`).
/// Git, chat, output and workspace state are runtime-only and intentionally not stored (the git state holds
/// credentials; tabs and project are restored by `SessionStore`).
private struct PersistedAppState: Codable {
    var layout: LayoutState
    var theme: ThemeState
    var preferences: PreferencesState
}

/// Saves and restores the persisted part of `AppState` as JSON in
/// `~/Library/Application Support/U-Editor/state.json` (a non-sandboxed location under the user's library).
public final class AppStatePersistence: @unchecked Sendable {
    private let fileManager = FileManager.default
    private let basePath: URL
    private var autoSaveTask: Task<Void, Never>?
    private let autoSaveInterval: TimeInterval = 30

    public init() {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        self.basePath = support.appendingPathComponent("U-Editor", isDirectory: true)
    }

    private var stateURL: URL { basePath.appendingPathComponent("state.json") }

    /// Loads the saved layout, theme and preferences into a fresh `AppState`.
    /// Returns the default state if nothing was saved or the file cannot be decoded.
    public func loadAppState() -> AppState {
        var state = AppState()
        guard let data = try? Data(contentsOf: stateURL),
              let saved = try? JSONDecoder().decode(PersistedAppState.self, from: data) else {
            return state
        }
        state.layoutState = saved.layout
        state.themeState = saved.theme
        state.preferencesState = saved.preferences
        return state
    }

    /// Writes layout, theme and preferences of `state` atomically.
    public func saveAppState(_ state: AppState) throws {
        try ensureDirectoryExists()
        let snapshot = PersistedAppState(
            layout: state.layoutState,
            theme: state.themeState,
            preferences: state.preferencesState
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(snapshot).write(to: stateURL, options: .atomic)
    }

    /// Start auto-saving with debouncing.
    public func startAutoSave(_ state: AppState) {
        autoSaveTask?.cancel()
        autoSaveTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.autoSaveInterval * 1_000_000_000))
            guard !Task.isCancelled else { return }
            try? self.saveAppState(state)
        }
    }

    /// Stop auto-saving.
    public func stopAutoSave() {
        autoSaveTask?.cancel()
        autoSaveTask = nil
    }

    private func ensureDirectoryExists() throws {
        if !fileManager.fileExists(atPath: basePath.path) {
            try fileManager.createDirectory(at: basePath, withIntermediateDirectories: true)
        }
    }
}

public struct StatePersistenceSettings: Sendable {
    public let autoSaveEnabled: Bool
    public let autoSaveInterval: TimeInterval
    public let restoreWindowsOnLaunch: Bool
    public let restoreTabsOnLaunch: Bool

    public init(
        autoSaveEnabled: Bool = true,
        autoSaveInterval: TimeInterval = 30,
        restoreWindowsOnLaunch: Bool = true,
        restoreTabsOnLaunch: Bool = true
    ) {
        self.autoSaveEnabled = autoSaveEnabled
        self.autoSaveInterval = autoSaveInterval
        self.restoreWindowsOnLaunch = restoreWindowsOnLaunch
        self.restoreTabsOnLaunch = restoreTabsOnLaunch
    }
}
