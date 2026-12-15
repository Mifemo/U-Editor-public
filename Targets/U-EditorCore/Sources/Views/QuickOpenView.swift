import SwiftUI

#if os(macOS)
import AppKit

/// Navigate ▸ Open Quickly (⇧⌘O), a floating palette: type to fuzzy-filter project files, Return opens the selected
/// result, arrow keys navigate the list, Escape closes.
struct QuickOpenView: View {
    let files: [ProjectFile]
    let onSelect: (ProjectFile) -> Void
    var onClose: () -> Void = {}

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var queryFocused: Bool

    private var ranked: [ProjectFile] {
        guard !query.isEmpty else {
            return Array(files.prefix(40))
        }
        let lower = query.lowercased()
        let scored: [(ProjectFile, Int)] = files.compactMap { file in
            guard let score = fuzzyScore(needle: lower, haystack: file.path.lowercased()) else {
                return nil
            }
            return (file, score)
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(40).map { $0.0 }
    }

    var body: some View {
        let results = ranked
        VStack(spacing: 0) {
            PaletteField(prompt: "Open Quickly", systemImage: "magnifyingglass", text: $query, focused: $queryFocused,
                         onSubmit: { activate(results) },
                         onMove: { delta in
                             selectedIndex = min(max(selectedIndex + delta, 0), max(0, results.count - 1))
                         },
                         onEscape: onClose)
                .onChange(of: query) { selectedIndex = 0 }
            Divider()

            if results.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(height: 180)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.offset) { index, file in
                                row(file, selected: index == selectedIndex) {
                                    selectedIndex = index
                                    activate(results)
                                }
                                .id(index)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 360)
                    .onChange(of: selectedIndex) { proxy.scrollTo(selectedIndex, anchor: .center) }
                }
                Text("^[\(results.count) match](inflect: true)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
        .onAppear { queryFocused = true }
    }

    private func row(_ file: ProjectFile, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Image(systemName: FileIcons.symbol(forFileNamed: file.name))
                    .foregroundStyle(FileIcons.color(forFileNamed: file.name))
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.name)
                    Text(file.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? AnyShapeStyle(.selection) : AnyShapeStyle(Color.clear),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(file.name), \(file.path)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func activate(_ results: [ProjectFile]) {
        guard results.indices.contains(selectedIndex) else { return }
        onSelect(results[selectedIndex])
        onClose()
    }

    /// Subsequence fuzzy match: every character of `needle` must
    /// appear in order in `haystack`. Score rewards consecutive
    /// matches and prefix matches.
    private func fuzzyScore(needle: String, haystack: String) -> Int? {
        var ni = needle.startIndex
        var hi = haystack.startIndex
        var score = 0
        var consecutive = 0
        var isAtBoundary = true

        while ni < needle.endIndex, hi < haystack.endIndex {
            if needle[ni] == haystack[hi] {
                score += 1 + consecutive * 2
                if isAtBoundary { score += 3 }
                consecutive += 1
                ni = needle.index(after: ni)
            } else {
                consecutive = 0
            }
            isAtBoundary = haystack[hi] == "/" || haystack[hi] == "_" || haystack[hi] == "-" || haystack[hi] == "."
            hi = haystack.index(after: hi)
        }
        return ni == needle.endIndex ? score : nil
    }
}

#endif
