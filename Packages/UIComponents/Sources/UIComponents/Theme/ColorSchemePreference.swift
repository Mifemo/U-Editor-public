import SwiftUI

/// Light, dark or follow-the-system appearance; maps to a SwiftUI `ColorScheme?`. (Named `ColorSchemePreference`
/// so it does not clash with the editor color theme `Theme` in `U-EditorCore`.)
public enum ColorSchemePreference: String, Codable, Sendable {
    case light
    case dark
    case system   // Follow system appearance
    
    public var colorScheme: ColorScheme? {
        switch self {
        case .light:
            return .light
        case .dark:
            return .dark
        case .system:
            return nil
        }
    }
    
    public var displayName: String {
        switch self {
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        case .system:
            return "System"
        }
    }
}
