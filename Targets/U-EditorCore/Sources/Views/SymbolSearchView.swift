import SwiftUI

#if os(macOS)
import AppKit

/// Navigate ▸ Search Symbols (⌘T), a floating palette that queries LSP workspace/symbol on each keystroke
/// (debounced) and jumps to the chosen symbol.
struct SymbolSearchView: View {
    /// Search closure — supplied by the host so this view doesn't
    /// need to know about LSPEditorBridge.
    let search: (String) async -> [WorkspaceSymbol]
    let onSelect: (WorkspaceSymbol) -> Void
    var onClose: () -> Void = {}

    @State private var query: String = ""
    @State private var results: [WorkspaceSymbol] = []
    @State private var selectedIndex: Int = 0
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var queryFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            PaletteField(prompt: "Search Symbols", systemImage: "function", text: $query, focused: $queryFocused,
                         onSubmit: activate,
                         onMove: { delta in
                             selectedIndex = min(max(selectedIndex + delta, 0), max(0, results.count - 1))
                         },
                         onEscape: onClose)
                .onChange(of: query) { scheduleSearch() }
                .overlay(alignment: .trailing) {
                    if isSearching {
                        ProgressView().controlSize(.small).padding(.trailing, HIGMetrics.barPadding)
                    }
                }
            Divider()

            if results.isEmpty {
                Group {
                    if query.isEmpty {
                        ContentUnavailableView("Search Symbols", systemImage: "function",
                                               description: Text("Type the name of a type, function or variable. The language server provides the results."))
                    } else if isSearching {
                        ProgressView("Searching…").controlSize(.small)
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }
                .frame(height: 180)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.offset) { index, symbol in
                                Button {
                                    selectedIndex = index
                                    activate()
                                } label: {
                                    row(symbol: symbol, isSelected: index == selectedIndex)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(index == selectedIndex ? [.isSelected] : [])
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

    @ViewBuilder
    private func row(symbol: WorkspaceSymbol, isSelected: Bool) -> some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Image(systemName: icon(for: symbol.kindLabel))
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(symbol.name)
                        .font(.body.monospaced())
                    if let container = symbol.containerName, !container.isEmpty {
                        Text("· \(container)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(symbol.path):\(symbol.line + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if !symbol.kindLabel.isEmpty {
                Text(symbol.kindLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isSelected ? AnyShapeStyle(.selection) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "function", "method", "constructor": return "function"
        case "class": return "c.square"
        case "struct": return "s.square"
        case "interface": return "i.square"
        case "enum": return "list.bullet"
        case "module", "namespace", "package": return "shippingbox"
        case "property", "field", "variable", "constant": return "circle.dotted"
        case "file": return "doc"
        default: return "smallcircle.filled.circle"
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        selectedIndex = 0
        let q = query
        guard !q.isEmpty else {
            results = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { isSearching = true }
            let response = await search(q)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                results = response
                isSearching = false
            }
        }
    }

    private func activate() {
        guard results.indices.contains(selectedIndex) else { return }
        onSelect(results[selectedIndex])
        onClose()
    }
}

#endif
