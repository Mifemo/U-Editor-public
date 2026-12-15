import Foundation

/// Manages editor preferences for PROMPT 4 UI
public struct PreferencesState: Codable, Sendable {
    public var fontSize: Int = 14
    public var lineHeight: Double = 1.5
    public var indentationSpaces: Int = 4
    public var spellCheckEnabled: Bool = true
    public var autoCompletionEnabled: Bool = true
    public var showMinimap: Bool = true
    public var showLineNumbers: Bool = true
    
    public init() {}
}
