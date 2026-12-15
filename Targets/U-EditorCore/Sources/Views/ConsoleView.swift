import SwiftUI

/// Displays console output with real-time appending, max 5000 lines, monospace font, ANSI colors
public struct ConsoleView: View {
    @Environment(\.dynamicColors) var colors
    private static let maxLines = 5000
    
    @State private var isAutoScroll = true
    let lines: [OutputLine]
    
    public init(lines: [OutputLine]) {
        self.lines = Array(lines.suffix(Self.maxLines))
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 12) {
                Text("Lines: \(lines.count) / \(Self.maxLines)")
                    .font(.caption)
                    .foregroundColor(colors.foregroundColor.opacity(0.6))
                
                if lines.count >= Self.maxLines {
                    Label("Buffer Full", systemImage: "exclamationmark.circle.fill")
                        .font(.caption2)
                        .foregroundColor(colors.warningColor)
                }
                
                Spacer()
                
                Button(action: copyToClipboard) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text("Copy")
                    }
                }
                .disabled(lines.isEmpty)
                
                Toggle("Auto-scroll", isOn: $isAutoScroll)
                    .toggleStyle(.switch)
            }
            .padding(8)
            .background(colors.secondaryBackgroundColor)
            .border(colors.borderColor, width: 1)
            
            // Console output
            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lines.indices, id: \.self) { index in
                            HStack(spacing: 8) {
                                Text(String(index + 1))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundColor(colors.foregroundColor.opacity(0.4))
                                    .frame(width: 50, alignment: .trailing)
                                
                                Text(lines[index].text)
                                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                                    .foregroundColor(colorForLevel(lines[index].level))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 2)
                            .padding(.horizontal, 8)
                            .background(index % 2 == 0 ? colors.backgroundColor : colors.secondaryBackgroundColor)
                            .id("line-\(index)")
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
    
    private func copyToClipboard() {
        let text = lines.map { $0.text }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}


