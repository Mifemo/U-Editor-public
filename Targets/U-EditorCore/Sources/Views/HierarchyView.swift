import SwiftUI
#if os(macOS)
import AppKit

/// The tree behind Show Call Hierarchy and Show Type Hierarchy. Branches load from the language server when they are
/// opened; the tree is shown as a flat list of rows (`rows`) with a depth, so it needs no custom outline view.
@MainActor
final class HierarchyModel: ObservableObject {
    /// One visible line of the tree.
    struct Row: Identifiable {
        let id: String
        let item: HierarchyItem
        let depth: Int
        let isExpanded: Bool
        let isLoading: Bool
        /// Loaded and without children: nothing to open.
        let isLeaf: Bool
    }

    private struct Entry {
        let item: HierarchyItem
        let depth: Int
        var children: [String]?
        var isExpanded = false
        var isLoading = false
    }

    let title: String
    @Published private(set) var direction: HierarchyKind
    @Published private(set) var rows: [Row] = []

    private let rootItems: [HierarchyItem]
    private let fetch: (HierarchyKind, HierarchyItem) async -> [HierarchyItem]
    private var entries: [String: Entry] = [:]
    private var rootIDs: [String] = []
    /// Bumped when the direction changes, so answers for the old direction are dropped.
    private var generation = 0

    init(title: String, direction: HierarchyKind, roots: [HierarchyItem],
         fetch: @escaping (HierarchyKind, HierarchyItem) async -> [HierarchyItem]) {
        self.title = title
        self.direction = direction
        self.rootItems = roots
        self.fetch = fetch
        reset()
    }

    /// Opens the first root so the panel shows something right away.
    func start() async {
        if let first = rootIDs.first { await expand(first) }
    }

    /// Opens or closes the branch `id`.
    func toggle(_ id: String) async {
        guard let entry = entries[id] else { return }
        if entry.isExpanded {
            entries[id]?.isExpanded = false
            rebuild()
        } else {
            await expand(id)
        }
    }

    /// Switches between callers and callees (or supertypes and subtypes) of the same roots.
    func setDirection(_ newDirection: HierarchyKind) async {
        guard newDirection != direction else { return }
        direction = newDirection
        generation += 1
        reset()
        await start()
    }

    private func reset() {
        entries = [:]
        rootIDs = []
        for (index, item) in rootItems.enumerated() {
            let id = "root\(index):\(item.id)"
            entries[id] = Entry(item: item, depth: 0)
            rootIDs.append(id)
        }
        rebuild()
    }

    private func expand(_ id: String) async {
        guard var entry = entries[id] else { return }
        entry.isExpanded = true
        if entry.children != nil {
            entries[id] = entry
            rebuild()
            return
        }
        entry.isLoading = true
        entries[id] = entry
        rebuild()
        let token = generation
        let items = await fetch(direction, entry.item)
        guard token == generation, var loaded = entries[id] else { return }
        var childIDs: [String] = []
        for (index, item) in items.enumerated() {
            let childID = "\(id)>\(index):\(item.id)"
            entries[childID] = Entry(item: item, depth: loaded.depth + 1)
            childIDs.append(childID)
        }
        loaded.children = childIDs
        loaded.isLoading = false
        entries[id] = loaded
        rebuild()
    }

    private func rebuild() {
        var result: [Row] = []
        func visit(_ id: String) {
            guard let entry = entries[id] else { return }
            result.append(Row(id: id, item: entry.item, depth: entry.depth, isExpanded: entry.isExpanded,
                              isLoading: entry.isLoading, isLeaf: entry.children?.isEmpty == true))
            if entry.isExpanded, let children = entry.children {
                for child in children { visit(child) }
            }
        }
        for id in rootIDs { visit(id) }
        rows = result
    }
}

/// Show Call Hierarchy (callers and callees of a function) and Show Type Hierarchy (supertypes and subtypes of a
/// type) as a tree. Choosing a name opens its place in the editor.
struct HierarchyView: View {
    @ObservedObject var model: HierarchyModel
    var onOpen: (_ path: String, _ line: Int) -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(model.title, systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Picker("Direction", selection: Binding(get: { model.direction },
                                                       set: { newValue in Task { await model.setDirection(newValue) } })) {
                    ForEach(model.direction.directions) { direction in
                        Text(direction.title).tag(direction)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 200)
            }
            .padding(HIGMetrics.barPadding)
            Divider()
            if model.rows.isEmpty {
                ContentUnavailableView("Nothing Found", systemImage: "point.3.connected.trianglepath.dotted")
                    .frame(height: 200)
            } else {
                List(model.rows) { row in
                    rowView(row)
                }
                .listStyle(.inset)
                .frame(height: 320)
            }
        }
        .onExitCommand(perform: onClose)
    }

    private func rowView(_ row: HierarchyModel.Row) -> some View {
        HStack(spacing: HIGMetrics.tightSpacing) {
            Color.clear
                .frame(width: CGFloat(row.depth) * 16, height: 1)
                .accessibilityHidden(true)
            if row.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 16)
            } else if row.isLeaf {
                Color.clear.frame(width: 16, height: 1)
                    .accessibilityHidden(true)
            } else {
                Button {
                    Task { await model.toggle(row.id) }
                } label: {
                    Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                        .frame(width: 16)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(row.isExpanded ? "Collapse \(row.item.name)" : "Expand \(row.item.name)")
            }
            Button {
                onOpen(row.item.path, row.item.line)
            } label: {
                HStack(spacing: HIGMetrics.controlSpacing) {
                    Image(systemName: row.item.systemImage)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.item.name)
                            .font(.body.monospaced())
                            .lineLimit(1)
                        Text(row.item.detail.map { "\($0) · \(row.item.locationText)" } ?? row.item.locationText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(row.item.name), \(row.item.locationText)")
        }
    }
}
#endif
