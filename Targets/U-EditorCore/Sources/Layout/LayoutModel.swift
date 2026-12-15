import Foundation

/// Manages layout state for PROMPT 4 UI panels
public struct LayoutState: Codable, Sendable {
    public var leftPanelVisible: Bool = true
    public var rightPanelVisible: Bool = false
    public var bottomPanelVisible: Bool = true
    
    public var leftPanelWidth: Double = 250
    public var rightPanelWidth: Double = 300
    public var bottomPanelHeight: Double = 300
    
    public init() {}
}
