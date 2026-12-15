import SwiftUI
#if os(macOS)
import AppKit

/// One entry of the command palette.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    var category: String = ""
    var shortcut: String = ""
    let action: () -> Void
}

/// View ▸ Command Palette (⌥⇧⌘A): type to filter every command (fuzzy), ↑/↓ to choose, Return to run, Escape to close.
struct CommandPaletteView: View {
    let commands: [PaletteCommand]
    /// The placeholder of the search field.
    var prompt = "Type a Command"
    var onClose: () -> Void

    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private var filtered: [PaletteCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return commands }
        return commands
            .compactMap { command -> (PaletteCommand, Int)? in
                let haystack = command.category.isEmpty ? command.title : "\(command.category): \(command.title)"
                guard let score = Self.fuzzyScore(trimmed, in: haystack) else { return nil }
                return (command, score)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    var body: some View {
        let items = filtered
        VStack(spacing: 0) {
            PaletteField(prompt: prompt, systemImage: "command", text: $query, focused: $focused,
                         onSubmit: { run(items) }, onMove: { move($0, count: items.count) }, onEscape: onClose)
                .onChange(of: query) { selection = 0 }
            Divider()
            if items.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(height: 180)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, command in
                                row(command, selected: index == selection) {
                                    selection = index
                                    run(items)
                                }
                                .id(index)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 320)
                    .onChange(of: selection) { proxy.scrollTo(selection) }
                }
            }
        }
        .onAppear { focused = true }
    }

    private func row(_ command: PaletteCommand, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                if !command.category.isEmpty {
                    Text(command.category)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .leading)
                }
                Text(command.title)
                Spacer()
                Text(command.shortcut)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? AnyShapeStyle(.selection) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(command.shortcut.isEmpty ? command.title : "\(command.title), \(command.shortcut)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    private func run(_ items: [PaletteCommand]) {
        guard items.indices.contains(selection) else { return }
        let command = items[selection]
        onClose()
        // Let the palette close before the command opens panels or dialogs.
        DispatchQueue.main.async { command.action() }
    }

    /// Subsequence match: higher is better (consecutive letters, word starts and an early first hit score more);
    /// nil when not every character of `needle` appears in order.
    static func fuzzyScore(_ needle: String, in haystack: String) -> Int? {
        let pattern = Array(needle.lowercased())
        let text = Array(haystack.lowercased())
        guard !pattern.isEmpty else { return 0 }
        var score = 0
        var patternIndex = 0
        var previousMatch = -2
        for (index, character) in text.enumerated() where patternIndex < pattern.count {
            guard character == pattern[patternIndex] else { continue }
            score += 1
            if index == previousMatch + 1 { score += 10 }
            if index == 0 || text[index - 1] == " " || text[index - 1] == ":" { score += 8 }
            if patternIndex == 0 { score -= min(index, 20) / 4 }
            previousMatch = index
            patternIndex += 1
        }
        return patternIndex == pattern.count ? score : nil
    }
}

/// The search field at the top of a floating palette: a large plain field with a symbol; ↑/↓ move the selection,
/// Return runs it and Escape closes the palette.
struct PaletteField: View {
    let prompt: String
    let systemImage: String
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var onSubmit: () -> Void
    var onMove: (Int) -> Void
    var onEscape: () -> Void

    var body: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .font(.title3)
                .focused(focused)
                .onSubmit(onSubmit)
                .onKeyPress(.upArrow) { onMove(-1); return .handled }
                .onKeyPress(.downArrow) { onMove(1); return .handled }
                .onKeyPress(.escape) { onEscape(); return .handled }
        }
        .padding(HIGMetrics.barPadding)
    }
}
#endif
