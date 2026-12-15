import Foundation

/// Stores the selected `ColorSchemePreference` in `UserDefaults` (key `UEditorColorScheme`, distinct from the editor theme id stored under `UEditorTheme`); defaults to `.system`.
public actor ThemePersistence: Sendable {
    public static let shared = ThemePersistence()
    private let userDefaults: UserDefaults
    
    private static let key = "UEditorColorScheme"
    
    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }
    
    public func saveTheme(_ theme: ColorSchemePreference) async throws {
        userDefaults.set(theme.rawValue, forKey: Self.key)
    }
    
    public func loadTheme() async -> ColorSchemePreference {
        guard let savedValue = userDefaults.string(forKey: Self.key),
              let theme = ColorSchemePreference(rawValue: savedValue) else {
            return .system
        }
        return theme
    }
    
    public func deleteTheme() async throws {
        userDefaults.removeObject(forKey: Self.key)
    }
}
