import SwiftUI

/// Dynamic color environment for light/dark mode and syntax highlighting
public struct DynamicColors: Equatable, Sendable {
    // MARK: - UI Colors
    public let backgroundColor: Color
    public let foregroundColor: Color
    public let accentColor: Color
    public let secondaryBackgroundColor: Color
    public let borderColor: Color
    
    // MARK: - Syntax Theme Colors
    public let keywordColor: Color
    public let stringColor: Color
    public let commentColor: Color
    public let numberColor: Color
    public let typeColor: Color
    public let functionColor: Color
    public let variableColor: Color
    public let attributeColor: Color
    
    // MARK: - Semantic Colors
    public let errorColor: Color
    public let warningColor: Color
    public let infoColor: Color
    public let successColor: Color
    
    public init(
        backgroundColor: Color = DynamicColors.systemTextBackground,
        foregroundColor: Color = .primary,
        accentColor: Color = .accentColor,
        secondaryBackgroundColor: Color = DynamicColors.systemControlBackground,
        borderColor: Color = DynamicColors.systemSeparator,
        keywordColor: Color = Color(red: 0.95, green: 0.7, blue: 0.4),
        stringColor: Color = Color(red: 1, green: 0.5, blue: 0.5),
        commentColor: Color = Color(red: 0.6, green: 0.8, blue: 0.6),
        numberColor: Color = Color(red: 0.8, green: 0.8, blue: 0.4),
        typeColor: Color = Color(red: 0.7, green: 0.7, blue: 1),
        functionColor: Color = Color(red: 0.5, green: 0.9, blue: 0.9),
        variableColor: Color = Color(red: 0.9, green: 0.9, blue: 0.5),
        attributeColor: Color = Color(red: 0.9, green: 0.7, blue: 0.7),
        errorColor: Color = .red,
        warningColor: Color = .orange,
        infoColor: Color = .blue,
        successColor: Color = .green
    ) {
        self.backgroundColor = backgroundColor
        self.foregroundColor = foregroundColor
        self.accentColor = accentColor
        self.secondaryBackgroundColor = secondaryBackgroundColor
        self.borderColor = borderColor
        self.keywordColor = keywordColor
        self.stringColor = stringColor
        self.commentColor = commentColor
        self.numberColor = numberColor
        self.typeColor = typeColor
        self.functionColor = functionColor
        self.variableColor = variableColor
        self.attributeColor = attributeColor
        self.errorColor = errorColor
        self.warningColor = warningColor
        self.infoColor = infoColor
        self.successColor = successColor
    }
    
    // Semantic system colors (HIG Color: they adapt to Light/Dark mode and Increase Contrast). The defaults used to
    // be white/black literals, which left the Git panel and the terminal light in Dark Mode.
    #if os(macOS)
    public static let systemTextBackground = Color(nsColor: .textBackgroundColor)
    public static let systemControlBackground = Color(nsColor: .controlBackgroundColor)
    public static let systemSeparator = Color(nsColor: .separatorColor)
    #else
    public static let systemTextBackground = Color(uiColor: .systemBackground)
    public static let systemControlBackground = Color(uiColor: .secondarySystemBackground)
    public static let systemSeparator = Color(uiColor: .separator)
    #endif

    /// Create colors from Theme
    public static func from(theme: Theme) -> DynamicColors {
        DynamicColors(
            backgroundColor: theme.backgroundColor,
            foregroundColor: theme.textColor,
            keywordColor: theme.keywordColor,
            stringColor: theme.stringColor,
            commentColor: theme.commentColor,
            numberColor: theme.numberColor,
            typeColor: theme.typeColor
        )
    }
}

// MARK: - Environment Key
/// SwiftUI environment key for `DynamicColors`.
struct DynamicColorsKey: EnvironmentKey {
    static let defaultValue = DynamicColors()
}

/// Adds `dynamicColors`.
extension EnvironmentValues {
    public var dynamicColors: DynamicColors {
        get { self[DynamicColorsKey.self] }
        set { self[DynamicColorsKey.self] = newValue }
    }
}

// MARK: - View Extension
/// Adds `.dynamicColors(_:)`.
extension View {
    public func dynamicColors(_ colors: DynamicColors) -> some View {
        environment(\.dynamicColors, colors)
    }
}
