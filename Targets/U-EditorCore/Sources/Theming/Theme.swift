import Foundation
import SwiftUI

// MARK: - Theme Model

/// Editor color theme. Note: `UIComponents` also declares a `Theme` (light/dark/system); qualify the module when both are imported.
public struct Theme: Equatable, Sendable {
    public let id: String
    public let name: String
    public let backgroundColor: Color
    public let textColor: Color
    public let keywordColor: Color
    public let stringColor: Color
    public let commentColor: Color
    public let numberColor: Color
    public let typeColor: Color
    
    public init(
        id: String,
        name: String,
        backgroundColor: Color,
        textColor: Color,
        keywordColor: Color,
        stringColor: Color,
        commentColor: Color,
        numberColor: Color,
        typeColor: Color
    ) {
        self.id = id
        self.name = name
        self.backgroundColor = backgroundColor
        self.textColor = textColor
        self.keywordColor = keywordColor
        self.stringColor = stringColor
        self.commentColor = commentColor
        self.numberColor = numberColor
        self.typeColor = typeColor
    }
}

// MARK: - Built-in Themes

/// Built-in themes.
extension Theme {
    public static let xcodeLight = Theme(
        id: "xcode_light",
        name: "Xcode Light",
        backgroundColor: Color(red: 1, green: 1, blue: 1),
        textColor: Color(red: 0, green: 0, blue: 0),
        keywordColor: Color(red: 0.6, green: 0.2, blue: 0.8),
        stringColor: Color(red: 0.8, green: 0, blue: 0),
        commentColor: Color(red: 0.4, green: 0.6, blue: 0.4),
        numberColor: Color(red: 0, green: 0, blue: 0.8),
        typeColor: Color(red: 0.4, green: 0.4, blue: 0.6)
    )
    
    public static let xcodeDark = Theme(
        id: "xcode_dark",
        name: "Xcode Dark",
        backgroundColor: Color(red: 0.1, green: 0.1, blue: 0.1),
        textColor: Color(red: 0.9, green: 0.9, blue: 0.9),
        keywordColor: Color(red: 0.95, green: 0.7, blue: 0.4),
        stringColor: Color(red: 1, green: 0.5, blue: 0.5),
        commentColor: Color(red: 0.6, green: 0.8, blue: 0.6),
        numberColor: Color(red: 0.8, green: 0.8, blue: 0.4),
        typeColor: Color(red: 0.7, green: 0.7, blue: 1)
    )
    
    public static let dracula = Theme(
        id: "dracula",
        name: "Dracula",
        backgroundColor: Color(red: 0.102, green: 0.102, blue: 0.149),
        textColor: Color(red: 0.973, green: 0.973, blue: 0.973),
        keywordColor: Color(red: 1, green: 0.565, blue: 0.694),
        stringColor: Color(red: 0.259, green: 1, blue: 0.6),
        commentColor: Color(red: 0.596, green: 0.596, blue: 0.596),
        numberColor: Color(red: 1, green: 0.949, blue: 0.659),
        typeColor: Color(red: 0.565, green: 1, blue: 1)
    )
    
    public static let nord = Theme(
        id: "nord",
        name: "Nord",
        backgroundColor: Color(red: 0.192, green: 0.204, blue: 0.251),
        textColor: Color(red: 0.918, green: 0.918, blue: 0.925),
        keywordColor: Color(red: 0.514, green: 0.68, blue: 0.878),
        stringColor: Color(red: 0.635, green: 0.867, blue: 0.565),
        commentColor: Color(red: 0.465, green: 0.533, blue: 0.596),
        numberColor: Color(red: 1, green: 0.71, blue: 0.486),
        typeColor: Color(red: 0.635, green: 0.867, blue: 0.565)
    )
    
    public static let solarized = Theme(
        id: "solarized",
        name: "Solarized Dark",
        backgroundColor: Color(red: 0, green: 0.169, blue: 0.212),
        textColor: Color(red: 0.839, green: 0.804, blue: 0.741),
        keywordColor: Color(red: 0.204, green: 0.596, blue: 0.596),
        stringColor: Color(red: 0.576, green: 0.631, blue: 0.125),
        commentColor: Color(red: 0.427, green: 0.478, blue: 0.51),
        numberColor: Color(red: 0.998, green: 0.482, blue: 0.145),
        typeColor: Color(red: 0.204, green: 0.596, blue: 0.859)
    )
    
    public static let github = Theme(
        id: "github",
        name: "GitHub Light",
        backgroundColor: Color(red: 1, green: 1, blue: 1),
        textColor: Color(red: 0.125, green: 0.133, blue: 0.149),
        keywordColor: Color(red: 0.776, green: 0.165, blue: 0.686),
        stringColor: Color(red: 0.031, green: 0.569, blue: 0.251),
        commentColor: Color(red: 0.607, green: 0.607, blue: 0.607),
        numberColor: Color(red: 0.996, green: 0.506, blue: 0),
        typeColor: Color(red: 0.627, green: 0.141, blue: 0.349)
    )
    
    public static let oneDark = Theme(
        id: "one_dark",
        name: "One Dark",
        backgroundColor: Color(red: 0.098, green: 0.110, blue: 0.133),
        textColor: Color(red: 0.922, green: 0.922, blue: 0.922),
        keywordColor: Color(red: 0.937, green: 0.533, blue: 0.816),
        stringColor: Color(red: 0.478, green: 0.867, blue: 0.549),
        commentColor: Color(red: 0.498, green: 0.51, blue: 0.553),
        numberColor: Color(red: 0.937, green: 0.678, blue: 0.435),
        typeColor: Color(red: 0.62, green: 0.875, blue: 0.937)
    )
    
    public static let builtInThemes: [Theme] = [
        xcodeLight, xcodeDark, dracula, nord, solarized, github, oneDark
    ]

    /// The built-in themes followed by the imported ones.
    public static var allThemes: [Theme] { builtInThemes + ImportedThemes.all }
}

// MARK: - Theme State

/// Selected theme id and dark-mode flag.
public struct ThemeState: Codable, Equatable, Sendable {
    public var currentThemeId: String = "xcode_light"
    public var isDarkMode: Bool = false
    
    public init(currentThemeId: String = "xcode_light", isDarkMode: Bool = false) {
        self.currentThemeId = currentThemeId
        self.isDarkMode = isDarkMode
    }
    
    public var availableThemes: [Theme] {
        Theme.allThemes
    }
    
    public var currentTheme: Theme {
        availableThemes.first { $0.id == currentThemeId } ?? Theme.xcodeLight
    }
}
