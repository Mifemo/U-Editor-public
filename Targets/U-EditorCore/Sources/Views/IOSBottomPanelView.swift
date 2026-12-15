import SwiftUI

/// iOS variant of bottom panel using sheet presentation instead of split view
/// Features drag handle for resizing and tab picker at bottom
public struct IOSBottomPanelView: View {
    @Environment(\.dynamicColors) var colors
    @State private var selectedTab: PanelTab = .build
    @State private var sheetHeight: CGFloat = 200
    @State private var isDragging = false
    
    /// Tabs of the iOS bottom panel.
    public enum PanelTab: String, CaseIterable {
        case build = "Build"
        case console = "Console"
        case debug = "Debug"
        case terminal = "Terminal"
    }
    
    let lines: [OutputLine]
    
    public init(lines: [OutputLine] = []) {
        self.lines = lines
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // Drag handle
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(colors.foregroundColor.opacity(0.3))
                    .frame(width: 40, height: 5)
            }
            .frame(height: 16)
            .frame(maxWidth: .infinity)
            .background(colors.secondaryBackgroundColor)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        isDragging = true
                        sheetHeight = max(100, sheetHeight - value.translation.height)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            
            Divider()
            
            // Content area
            ZStack {
                switch selectedTab {
                case .build:
                    BuildOutputView(lines: lines)
                case .console:
                    ConsoleView(lines: lines)
                case .debug:
                    IOSDebugPanelView()
                case .terminal:
                    TerminalView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Tab picker at bottom
            VStack(spacing: 0) {
                Divider()
                
                Picker("Panel", selection: $selectedTab) {
                    ForEach(PanelTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(8)
                .background(colors.secondaryBackgroundColor)
            }
        }
        .background(colors.backgroundColor)
        .frame(height: sheetHeight)
    }
}

// MARK: - Debug Panel

/// Debug log list.
private struct IOSDebugPanelView: View {
    @Environment(\.dynamicColors) var colors
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Debug Console")
                .font(.headline)
                .padding(12)
            
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    DebugLogItem(
                        level: "info",
                        message: "Application started",
                        timestamp: "10:23:45"
                    )
                    DebugLogItem(
                        level: "warning",
                        message: "Memory usage above 80%",
                        timestamp: "10:23:50"
                    )
                    DebugLogItem(
                        level: "error",
                        message: "Failed to load file",
                        timestamp: "10:23:55"
                    )
                }
                .padding(12)
            }
        }
        .background(colors.backgroundColor)
    }
}

/// One debug log line.
private struct DebugLogItem: View {
    @Environment(\.dynamicColors) var colors
    let level: String
    let message: String
    let timestamp: String
    
    var levelColor: Color {
        switch level {
        case "error": return colors.errorColor
        case "warning": return colors.warningColor
        case "info": return colors.infoColor
        default: return colors.foregroundColor
        }
    }
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconForLevel(level))
                .font(.caption)
                .foregroundColor(levelColor)
                .frame(width: 16)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.caption)
                    .foregroundColor(colors.foregroundColor)
                
                Text(timestamp)
                    .font(.caption2)
                    .foregroundColor(colors.foregroundColor.opacity(0.5))
            }
            
            Spacer()
        }
        .padding(8)
        .background(colors.secondaryBackgroundColor)
        .cornerRadius(4)
    }
    
    private func iconForLevel(_ level: String) -> String {
        switch level {
        case "error": return "xmark.circle.fill"
        case "warning": return "exclamationmark.circle.fill"
        case "info": return "info.circle.fill"
        default: return "circle.fill"
        }
    }
}


