import SwiftUI
#if os(macOS)

/// Help ▸ Keyboard Shortcuts: every menu shortcut, grouped by menu and searchable. It reads `AppShortcuts`, the same
/// catalog the menus use, so it is always current.
struct KeyboardShortcutsView: View {
    @State private var search = ""

    private var groups: [(AppShortcut.Category, [AppShortcut])] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        return AppShortcut.Category.allCases.compactMap { group in
            let items = (AppShortcuts.all + Self.systemShortcuts).filter {
                $0.group == group && (query.isEmpty || $0.title.lowercased().contains(query)
                                      || $0.display.lowercased().contains(query))
            }
            return items.isEmpty ? nil : (group, items)
        }
    }

    /// Standard items macOS adds to the menus.
    static let systemShortcuts: [AppShortcut] = [
        AppShortcut("sys.settings", "Settings…", .file, ","),
        AppShortcut("sys.sidebar", "Show or Hide Sidebar", .view, "s", [.control, .command]),
        AppShortcut("sys.toolbar", "Show or Hide Toolbar", .view, "t", [.option, .command]),
        AppShortcut("sys.inspector", "Show or Hide Inspector", .view, "i", [.control, .command]),
        AppShortcut("sys.fullScreen", "Enter Full Screen", .view, "f", [.control, .command]),
    ]

    var body: some View {
        Group {
            if groups.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                List {
                    ForEach(groups, id: \.0) { group, items in
                        Section(group.rawValue) {
                            ForEach(items) { shortcut in
                                LabeledContent(shortcut.title) {
                                    Text(shortcut.display)
                                        .font(.body.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search Shortcuts")
        .frame(minWidth: 460, minHeight: 420)
        .navigationTitle("Keyboard Shortcuts")
    }
}
#endif
