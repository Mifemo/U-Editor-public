import SwiftUI

/// Tab strip with its own tab list. The macOS editor window uses `TabBarForEditor` directly (it needs the window's
/// bindings and callbacks); this view is the same strip with local state, and `TabItem` is the tab model both share.
public struct TabBarView: View {
    @State private var tabs: [TabItem]
    @State private var activeTabId: String?

    /// A tab: id, title, file path and dirty flag.
    public struct TabItem: Identifiable, Equatable, Codable {
        public let id: String
        public var title: String
        public let filePath: String
        public var isDirty: Bool = false

        public init(id: String = UUID().uuidString, title: String, filePath: String, isDirty: Bool = false) {
            self.id = id
            self.title = title
            self.filePath = filePath
            self.isDirty = isDirty
        }
    }

    public init(tabs: [TabItem] = [], activeTabId: String? = nil) {
        self._tabs = State(initialValue: tabs)
        self._activeTabId = State(initialValue: activeTabId ?? tabs.first?.id)
    }

    public var body: some View {
        #if os(macOS)
        TabBarForEditor(
            tabs: $tabs,
            activeTabId: $activeTabId,
            onSelectTab: { activeTabId = $0 },
            onCloseTab: { closeTab($0) }
        )
        #else
        compactStrip
        #endif
    }

    private func closeTab(_ id: String) {
        tabs.removeAll { $0.id == id }
        if activeTabId == id {
            activeTabId = tabs.last?.id
        }
    }

    #if !os(macOS)
    /// Plain strip for platforms without the editor window: select, close and move (Move Left / Move Right in the
    /// context menu and as accessibility actions).
    private var compactStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    compactTab(tab)
                }
            }
        }
        .accessibilityLabel("Tabs")
    }

    private func compactTab(_ tab: TabItem) -> some View {
        Button { activeTabId = tab.id } label: {
            Text(tab.title)
                .font(.callout)
                .foregroundStyle(activeTabId == tab.id ? .primary : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activeTabId == tab.id ? [.isSelected] : [])
        .accessibilityAction(named: "Close Tab") { closeTab(tab.id) }
        .accessibilityAction(named: "Move Left") { tabs = TabOrdering.moveLeft(tab.id, in: tabs) }
        .accessibilityAction(named: "Move Right") { tabs = TabOrdering.moveRight(tab.id, in: tabs) }
        .contextMenu {
            Button("Close Tab") { closeTab(tab.id) }
            Button("Move Tab Left") { tabs = TabOrdering.moveLeft(tab.id, in: tabs) }
                .disabled(!TabOrdering.canMoveLeft(tab.id, in: tabs))
            Button("Move Tab Right") { tabs = TabOrdering.moveRight(tab.id, in: tabs) }
                .disabled(!TabOrdering.canMoveRight(tab.id, in: tabs))
        }
    }
    #endif
}
