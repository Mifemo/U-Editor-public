import SwiftUI
#if os(macOS)

/// Navigate ▸ Go to Line (⌘L): a small floating field. Return jumps, Escape closes; "12:5" (line:column) is accepted
/// and the column ignored.
struct GoToLineView: View {
    let lineCount: Int
    let currentLine: Int
    var onGo: (Int) -> Void
    var onClose: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var line: Int? {
        let first = text.trimmingCharacters(in: .whitespaces).split(separator: ":").first.map(String.init) ?? ""
        guard let number = Int(first), number >= 1 else { return nil }
        return min(number, lineCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaletteField(prompt: "Go to Line", systemImage: "arrow.right.to.line", text: $text, focused: $focused,
                         onSubmit: go, onMove: { _ in }, onEscape: onClose)
            Text(line == nil && !text.isEmpty ? "Enter a number from 1 to \(lineCount)." : "Line 1 to \(lineCount)")
                .font(.caption)
                .foregroundStyle(line == nil && !text.isEmpty ? AnyShapeStyle(Color.red) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                .padding(.horizontal, HIGMetrics.barPadding)
                .padding(.bottom, HIGMetrics.controlSpacing)
        }
        .onAppear {
            text = "\(currentLine)"
            focused = true
        }
    }

    private func go() {
        guard let line else { NSSound.beep(); return }
        onGo(line)
        onClose()
    }
}
#endif
