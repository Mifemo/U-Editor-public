import Foundation

/// Output line with timestamp and log level
public struct OutputLine: Codable, Sendable, Identifiable {
    public let id: UUID
    public let text: String
    public let level: String
    public let timestamp: Date
    
    public init(text: String, level: String, timestamp: Date) {
        self.id = UUID()
        self.text = text
        self.level = level
        self.timestamp = timestamp
    }
}

/// Manages terminal output, build logs, and console output for PROMPT 4 UI
public struct OutputState: Codable, Sendable {
    public var tabOutputs: [String: [OutputLine]] = [
        "Terminal": [],
        "Build": [],
        "Logs": [],
        "Console": []
    ]
    public var activeTab: String = "Terminal"
    public var currentTabLines: [OutputLine] = []
    
    public init() {}
    
    public var selectedTabLines: [OutputLine] {
        tabOutputs[activeTab] ?? []
    }
}
