import SwiftUI

/// Displays build output logs with scrollable text, monospace font, and ANSI colors
public struct BuildOutputView: View {
    @Environment(\.dynamicColors) var colors
    @State private var outputLines: [String] = []
    @State private var isAutoScroll = true
    
    let lines: [OutputLine]
    
    public init(lines: [OutputLine]) {
        self.lines = lines
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 12) {
                Button(action: clearOutput) {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                        Text("Clear")
                    }
                }
                .disabled(lines.isEmpty)
                
                Button(action: copyToClipboard) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text("Copy")
                    }
                }
                .disabled(lines.isEmpty)
                
                Spacer()
                
                Toggle("Auto-scroll", isOn: $isAutoScroll)
                    .toggleStyle(.switch)
            }
            .padding(8)
            .background(colors.secondaryBackgroundColor)
            .borderBottom
            
            // Output content
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lines.indices, id: \.self) { index in
                            HStack(spacing: 8) {
                                // Line number
                                Text(String(index + 1))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(colors.foregroundColor.opacity(0.5))
                                    .frame(width: 40, alignment: .trailing)
                                
                                // Line content
                                Text(lines[index].text)
                                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                                    .foregroundColor(colorForLevel(lines[index].level))
                                    .lineLimit(1)
                                
                                Spacer()
                            }
                            .padding(.vertical, 2)
                            .padding(.horizontal, 8)
                            .background(index % 2 == 0 ? colors.backgroundColor : colors.secondaryBackgroundColor)
                            .id(index)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(colors.backgroundColor)
    }
    
    private func colorForLevel(_ level: String) -> Color {
        switch level.lowercased() {
        case "error":
            return colors.errorColor
        case "warning":
            return colors.warningColor
        case "info":
            return colors.infoColor
        case "success":
            return colors.successColor
        default:
            return colors.foregroundColor
        }
    }
    
    private func clearOutput() {
        // This would be handled by the parent state manager
    }
    
    private func copyToClipboard() {
        let text = lines.map { $0.text }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Modifiers
/// `borderBottom`: a thin gray separator line used under rows of the build output.
extension View {
    var borderBottom: some View {
        self.border(Color.gray.opacity(0.3), width: 1)
            .frame(height: 1, alignment: .bottom)
    }
}


