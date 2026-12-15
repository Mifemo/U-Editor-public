import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

#if os(macOS)

/// Bookkeeping of tab drags between the tab strips of the editor windows (all in this process).
enum TabTransfer {
    /// The tab being dragged right now (set when a drag starts, cleared when a strip handles the drop).
    nonisolated(unsafe) static var current: TabDragPayload?
    /// Per tab strip: saves and closes one of its tabs so that another window can take the file over.
    /// Returns false when that failed (the tab then stays where it is).
    nonisolated(unsafe) static var detachers: [String: @MainActor (String) -> Bool] = [:]

    /// Removes the dragged tab from the window it came from.
    @MainActor static func detach(_ payload: TabDragPayload) -> Bool {
        detachers[payload.strip]?(payload.tabId) ?? false
    }
}

/// Where a dragged tab would land: next to this tab, on this side.
private struct TabDropIndicator: Equatable {
    var tabId: String
    var placement: TabOrdering.Placement
}

/// Handles tabs dropped on one tab (the side is chosen by the pointer) or on the empty space after the last tab.
/// A tab of this strip is reordered; a tab of another window is handed to `onAccept` with the position it lands at.
private struct TabDropDelegate: DropDelegate {
    /// Dragged tabs carry this private type (not text: dropped on the editor, plain text would be inserted).
    static let typeIdentifier = "com.u-editor.tab"

    /// The tab dropped on, or nil for the empty space after the last tab.
    let targetId: String?
    let width: CGFloat
    let stripId: String
    @Binding var tabs: [TabBarView.TabItem]
    @Binding var indicator: TabDropIndicator?
    let onAccept: (TabDragPayload, Int) -> Bool

    /// The tab and side under the pointer.
    private func landing(_ info: DropInfo) -> TabDropIndicator? {
        if let targetId {
            let placement: TabOrdering.Placement = info.location.x < width / 2 ? .before : .after
            return TabDropIndicator(tabId: targetId, placement: placement)
        }
        guard let last = tabs.last else { return nil }
        return TabDropIndicator(tabId: last.id, placement: .after)
    }

    /// Dropping a tab back where it already is changes nothing.
    private func isNoOp(_ drop: TabDropIndicator, _ payload: TabDragPayload) -> Bool {
        guard payload.strip == stripId else { return false }
        return TabOrdering.move(payload.tabId, drop.placement, of: drop.tabId, in: tabs) == tabs
    }

    /// The marker to show: nothing for a drop that would change nothing.
    private func marker(_ info: DropInfo) -> TabDropIndicator? {
        guard let drop = landing(info) else { return nil }
        if let payload = TabTransfer.current, isNoOp(drop, payload) { return nil }
        return drop
    }

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [Self.typeIdentifier]) && TabTransfer.current != nil
    }

    func dropEntered(info: DropInfo) {
        indicator = marker(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let next = marker(info)
        if next != indicator { indicator = next }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        let own = targetId ?? tabs.last?.id
        if indicator?.tabId == own { indicator = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            indicator = nil
            TabTransfer.current = nil
        }
        guard let payload = TabTransfer.current, let drop = landing(info) else { return false }
        if payload.strip == stripId {
            let moved = TabOrdering.move(payload.tabId, drop.placement, of: drop.tabId, in: tabs)
            if moved != tabs {
                Motion.animate(.easeOut(duration: 0.15)) { tabs = moved }
            }
            return true
        }
        let index = TabOrdering.insertionIndex(drop.placement, of: drop.tabId, in: tabs)
        return onAccept(payload, index)
    }
}

/// Reads the width of a tab, so a drop can tell the left half from the right half.
private struct TabWidthReader: ViewModifier {
    let id: String
    @Binding var widths: [String: CGFloat]

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { record(proxy.size.width) }
                    .onChange(of: proxy.size.width) { width in record(width) }
            }
        )
    }

    private func record(_ width: CGFloat) {
        if widths[id] != width { widths[id] = width }
    }
}

/// VoiceOver actions "Move Left" and "Move Right", offered only where the move is possible.
private struct TabMoveActions: ViewModifier {
    let canMoveLeft: Bool
    let canMoveRight: Bool
    let moveLeft: () -> Void
    let moveRight: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if canMoveLeft && canMoveRight {
            content
                .accessibilityAction(named: "Move Left") { moveLeft() }
                .accessibilityAction(named: "Move Right") { moveRight() }
        } else if canMoveLeft {
            content.accessibilityAction(named: "Move Left") { moveLeft() }
        } else if canMoveRight {
            content.accessibilityAction(named: "Move Right") { moveRight() }
        } else {
            content
        }
    }
}

/// The editor's tab strip: open files with select, close, drag to reorder (with an insertion marker), drop from
/// another window, Move Tab Left/Right and the matching VoiceOver actions. The order rules live in `TabOrdering`.
struct TabBarForEditor: View {
    @Binding var tabs: [TabBarView.TabItem]
    @Binding var activeTabId: String?
    var compact: Bool = false
    var onSelectTab: (String) -> Void
    var onCloseTab: (String) -> Void
    var onCloseOthers: (String) -> Void = { _ in }
    var onCloseToRight: (String) -> Void = { _ in }
    var onCloseAll: () -> Void = {}
    var onReveal: (TabBarView.TabItem) -> Void = { _ in }
    var onCopyPath: (TabBarView.TabItem) -> Void = { _ in }
    var onMoveToNewWindow: (TabBarView.TabItem) -> Void = { _ in }
    /// Saves and closes a tab that another window takes over. Returns false if it could not be moved.
    var onDetachTab: (TabBarView.TabItem) -> Bool = { _ in false }
    /// A tab of another window was dropped here at this position. Returns true if it was taken over.
    var onAcceptTab: (TabDragPayload, Int) -> Bool = { _, _ in false }

    @State private var hoveredTabId: String?
    /// Identifies this strip (window) in drags.
    @State private var stripId = UUID().uuidString
    /// Where the dragged tab would land.
    @State private var indicator: TabDropIndicator?
    @State private var tabWidths: [String: CGFloat] = [:]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        draggableTab(tab)
                            .id(tab.id)
                    }
                }
                .animationIfAllowed(.easeOut(duration: 0.12), value: indicator)
            }
            .onChange(of: activeTabId) { id in
                if let id { Motion.animate(.easeOut(duration: 0.15)) { proxy.scrollTo(id) } }
            }
        }
        .frame(height: compact ? 26 : 30)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        // The space after the last tab (tabs handle their own drops first).
        .onDrop(of: [TabDropDelegate.typeIdentifier], delegate: TabDropDelegate(
            targetId: nil, width: 0, stripId: stripId, tabs: $tabs, indicator: $indicator, onAccept: onAcceptTab))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
        .onAppear { registerAsDragSource() }
        .onDisappear { TabTransfer.detachers.removeValue(forKey: stripId) }
    }

    /// Lets other windows take tabs from this strip.
    private func registerAsDragSource() {
        TabTransfer.detachers[stripId] = { tabId in
            guard let tab = tabs.first(where: { $0.id == tabId }) else { return false }
            return onDetachTab(tab)
        }
    }

    /// One tab with its drag source, drop target and insertion marker.
    @ViewBuilder
    private func draggableTab(_ tab: TabBarView.TabItem) -> some View {
        tabButton(tab)
            .modifier(TabWidthReader(id: tab.id, widths: $tabWidths))
            .overlay { insertionMarker(for: tab) }
            .onDrag { dragProvider(for: tab) }
            .onDrop(of: [TabDropDelegate.typeIdentifier], delegate: TabDropDelegate(
                targetId: tab.id, width: tabWidths[tab.id] ?? 100, stripId: stripId,
                tabs: $tabs, indicator: $indicator, onAccept: onAcceptTab))
    }

    /// The accent-coloured line on the side of a tab where the dragged tab will land.
    @ViewBuilder
    private func insertionMarker(for tab: TabBarView.TabItem) -> some View {
        if let indicator, indicator.tabId == tab.id {
            Rectangle()
                .fill(.tint)
                .frame(width: 2)
                .frame(maxWidth: .infinity, alignment: indicator.placement == .before ? .leading : .trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// What a dragged tab carries (a private type, so nothing is inserted when it is dropped on the editor).
    private func dragProvider(for tab: TabBarView.TabItem) -> NSItemProvider {
        let payload = TabDragPayload(strip: stripId, tabId: tab.id, path: tab.filePath)
        TabTransfer.current = payload
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: TabDropDelegate.typeIdentifier,
                                            visibility: .ownProcess) { completion in
            completion(payload.encoded(), nil)
            return nil
        }
        return provider
    }

    /// Context menu and VoiceOver: moves a tab one place and says where it ended up.
    private func moveTab(_ id: String, left: Bool) {
        let moved = left ? TabOrdering.moveLeft(id, in: tabs) : TabOrdering.moveRight(id, in: tabs)
        guard moved != tabs else { return }
        Motion.animate(.easeOut(duration: 0.15)) { tabs = moved }
        if let message = TabOrdering.positionAnnouncement(of: id, in: moved) {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                                 userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: message])
        }
    }

    /// One document tab: a close button on the leading edge (shown on hover, as in macOS window tabs), then a button
    /// with the file icon and name that selects the tab. Unsaved tabs show a dot where the close button appears.
    @ViewBuilder
    private func tabButton(_ tab: TabBarView.TabItem) -> some View {
        let isActive = activeTabId == tab.id
        let isHovered = hoveredTabId == tab.id
        HStack(spacing: 2) {
            ZStack {
                if isHovered {
                    Button { onCloseTab(tab.id) } label: {
                        Label("Close Tab", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                            .imageScale(.small)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Close Tab (⌘W)")
                } else if tab.isDirty {
                    Circle()
                        .fill(.secondary)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 16, height: 16)

            Button { onSelectTab(tab.id) } label: {
                HStack(spacing: 5) {
                    Image(systemName: FileIcons.symbol(forFileNamed: tab.title))
                        .imageScale(.small)
                        .foregroundStyle(FileIcons.color(forFileNamed: tab.title))
                        .accessibilityHidden(true)
                    Text(tab.title)
                        .font(compact ? .subheadline : .callout)
                        .foregroundStyle(isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 160)
                }
                .padding(.trailing, 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tab.title)
            .accessibilityValue(tab.isDirty ? "Edited" : "")
            .accessibilityAddTraits(isActive ? [.isSelected] : [])
            .accessibilityAction(named: "Close Tab") { onCloseTab(tab.id) }
            .modifier(TabMoveActions(
                canMoveLeft: TabOrdering.canMoveLeft(tab.id, in: tabs),
                canMoveRight: TabOrdering.canMoveRight(tab.id, in: tabs),
                moveLeft: { moveTab(tab.id, left: true) },
                moveRight: { moveTab(tab.id, left: false) }))
            .help(tab.filePath.hasPrefix(MacOSEditorView.untitledPrefix) ? tab.title : tab.filePath)
        }
        .padding(.leading, 6)
        .frame(maxHeight: .infinity)
        .background(isActive ? AnyShapeStyle(Color(nsColor: .textBackgroundColor))
                    : (isHovered ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(Color.clear)))
        .overlay(alignment: .trailing) { Divider() }
        .onHover { hovering in hoveredTabId = hovering ? tab.id : (hoveredTabId == tab.id ? nil : hoveredTabId) }
        .contextMenu { tabMenu(tab) }
    }

    /// The tab's context menu (everything here is also reachable from the menu bar or the keyboard).
    @ViewBuilder
    private func tabMenu(_ tab: TabBarView.TabItem) -> some View {
        Button("Close Tab") { onCloseTab(tab.id) }
        Button("Close Other Tabs") { onCloseOthers(tab.id) }
            .disabled(tabs.count < 2)
        Button("Close Tabs to the Right") { onCloseToRight(tab.id) }
            .disabled(tabs.last?.id == tab.id)
        Button("Close All Tabs") { onCloseAll() }
        Divider()
        Button("Move Tab Left") { moveTab(tab.id, left: true) }
            .disabled(!TabOrdering.canMoveLeft(tab.id, in: tabs))
        Button("Move Tab Right") { moveTab(tab.id, left: false) }
            .disabled(!TabOrdering.canMoveRight(tab.id, in: tabs))
        if !tab.filePath.hasPrefix(MacOSEditorView.untitledPrefix) {
            Divider()
            Button("Move to New Window") { onMoveToNewWindow(tab) }
            Button("Copy Path") { onCopyPath(tab) }
            Button("Show in Finder") { onReveal(tab) }
        }
    }
}

/// Shown in the editor area when no document is open (HIG: never show an empty window; say what to do next).
struct NoDocumentView: View {
    var hasProject: Bool
    var onNewFile: () -> Void
    var onOpenFile: () -> Void
    var onOpenFolder: () -> Void
    var onQuickOpen: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No Document Open", systemImage: "doc.text")
        } description: {
            Text(hasProject ? "Choose a file in the sidebar, or create a new one." : "Create a new document or open a file or folder.")
        } actions: {
            Button("New File", action: onNewFile)
                .buttonStyle(.borderedProminent)
            Button("Open File…", action: onOpenFile)
            if hasProject {
                Button("Open Quickly…", action: onQuickOpen)
            } else {
                Button("Open Folder…", action: onOpenFolder)
            }
        }
    }
}

#endif
