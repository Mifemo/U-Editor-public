import SwiftUI

/// What the file tree's rows and context menus can ask the editor to do. Paths are relative to the project root
/// ("." is the root folder).
struct FileTreeActions {
    var open: (ProjectFile) -> Void = { _ in }
    var newFile: (_ folderPath: String) -> Void = { _ in }
    var newFolder: (_ folderPath: String) -> Void = { _ in }
    var rename: (ProjectNode) -> Void = { _ in }
    var duplicate: (ProjectNode) -> Void = { _ in }
    var delete: (ProjectNode) -> Void = { _ in }
    var copyPath: (_ node: ProjectNode, _ relative: Bool) -> Void = { _, _ in }
    var reveal: (ProjectNode) -> Void = { _ in }
    var openInTerminal: (ProjectNode) -> Void = { _ in }
    /// Copies `![[relative/path]]` (an embed for the open document).
    var copyReference: (ProjectNode) -> Void = { _ in }
    /// Inserts that embed at the caret of the open document.
    var insertReference: (ProjectNode) -> Void = { _ in }
}

/// The project file tree: a native sidebar `List` (HIG Sidebars) with disclosure groups, selection, keyboard
/// navigation and type-select from the system, file icons, diagnostics badges, a name filter and context menus.
struct SimpleFileTreeView<HeaderActions: View>: View {
    let projectRoot: ProjectNode
    @Binding var expandedPaths: Set<String>
    @Binding var selectedPath: String?
    /// Only files whose name contains this text (case-insensitive) are shown, with their folders expanded.
    var filter: String = ""
    /// Project-relative path of the file open in the editor (selected in the list).
    var activePath: String? = nil
    var actions = FileTreeActions()
    /// LSP diagnostic counts keyed by absolute file path. Files whose
    /// absolute path appears here get a badge.
    var diagnosticsByPath: [String: DiagnosticCounts] = [:]
    /// Absolute path of the project root used to resolve relative
    /// node paths into absolute paths for diagnostic lookup.
    var rootBasePath: String = ""
    /// Buttons shown in the project's section header (New, Refresh, Collapse All).
    @ViewBuilder var headerActions: () -> HeaderActions

    private var trimmedFilter: String { filter.trimmingCharacters(in: .whitespaces) }

    /// The tree reduced to matching files (nil if nothing matches).
    private var visibleRoot: ProjectNode? {
        guard !trimmedFilter.isEmpty else { return projectRoot }
        return Self.filtered(projectRoot, by: trimmedFilter.lowercased())
    }

    static func filtered(_ node: ProjectNode, by query: String) -> ProjectNode? {
        switch node {
        case .file(let file):
            return file.name.lowercased().contains(query) ? node : nil
        case .folder(let folder):
            let children = folder.children.compactMap { filtered($0, by: query) }
            if children.isEmpty && folder.path != "." { return nil }
            var copy = folder
            copy.children = children
            return .folder(copy)
        }
    }

    var body: some View {
        Group {
            if let root = visibleRoot, case .folder(let folder) = root, !folder.children.isEmpty || trimmedFilter.isEmpty {
                List(selection: $selectedPath) {
                    Section {
                        FileTreeRows(nodes: folder.children, context: rowContext)
                    } header: {
                        HStack(spacing: HIGMetrics.controlSpacing) {
                            Text(folder.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(rootBasePath)
                            Spacer(minLength: 0)
                            headerActions()
                        }
                        .contextMenu { FileTreeContextMenu(node: root, isExpanded: true, context: rowContext) }
                    }
                }
                .listStyle(.sidebar)
            } else {
                ContentUnavailableView.search(text: trimmedFilter)
            }
        }
        .onAppear {
            // Auto-expand root folder
            expandedPaths.insert(projectRoot.path)
            if selectedPath == nil { selectedPath = activePath }
        }
        // The selection follows the file shown in the editor; selecting a file opens it (as in Xcode).
        .onChange(of: activePath) { path in
            if let path, selectedPath != path { selectedPath = path }
        }
        .onChange(of: selectedPath) { path in
            guard let path, path != activePath, let node = Self.node(at: path, in: projectRoot),
                  case .file(let file) = node else { return }
            actions.open(file)
        }
    }

    private var rowContext: FileTreeRowContext {
        FileTreeRowContext(forceExpanded: !trimmedFilter.isEmpty, expandedPaths: $expandedPaths,
                           selectedPath: $selectedPath, actions: actions, diagnosticsByPath: diagnosticsByPath,
                           rootBasePath: rootBasePath)
    }

    /// The node with the project-relative `path`.
    static func node(at path: String, in node: ProjectNode) -> ProjectNode? {
        if node.path == path { return node }
        guard case .folder(let folder) = node else { return nil }
        for child in folder.children where path == child.path || path.hasPrefix(child.path + "/") {
            if let found = Self.node(at: path, in: child) { return found }
        }
        return nil
    }
}

/// What every row of the tree needs from the list.
struct FileTreeRowContext {
    /// While filtering every folder is shown expanded.
    var forceExpanded: Bool
    @Binding var expandedPaths: Set<String>
    @Binding var selectedPath: String?
    let actions: FileTreeActions
    var diagnosticsByPath: [String: DiagnosticCounts]
    var rootBasePath: String

    func isExpanded(_ path: String) -> Bool { forceExpanded || expandedPaths.contains(path) }

    func expansion(of path: String) -> Binding<Bool> {
        Binding(
            get: { isExpanded(path) },
            set: { expanded in
                guard !forceExpanded else { return }
                if expanded { expandedPaths.insert(path) } else { expandedPaths.remove(path) }
            }
        )
    }

    func counts(for node: ProjectNode) -> DiagnosticCounts? {
        let absolute = rootBasePath.isEmpty ? node.path : (rootBasePath as NSString).appendingPathComponent(node.path)
        return diagnosticsByPath[absolute]
    }
}

/// The rows of one folder level; folders are disclosure groups containing the next level.
private struct FileTreeRows: View {
    let nodes: [ProjectNode]
    let context: FileTreeRowContext

    var body: some View {
        ForEach(nodes, id: \.path) { node in
            switch node {
            case .folder(let folder):
                DisclosureGroup(isExpanded: context.expansion(of: node.path)) {
                    FileTreeRows(nodes: folder.children, context: context)
                } label: {
                    FileTreeRow(node: node, context: context)
                }
            case .file:
                FileTreeRow(node: node, context: context)
            }
        }
    }
}

/// One file or folder: icon, name and diagnostics.
private struct FileTreeRow: View {
    let node: ProjectNode
    let context: FileTreeRowContext

    var body: some View {
        Label {
            HStack(spacing: HIGMetrics.tightSpacing) {
                Text(node.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if let counts = context.counts(for: node), counts.total > 0 {
                    DiagnosticsBadge(counts: counts)
                }
            }
        } icon: {
            if node.isFolder {
                Image(systemName: "folder")
            } else {
                Image(systemName: FileIcons.symbol(forFileNamed: node.name))
                    .foregroundStyle(FileIcons.color(forFileNamed: node.name))
            }
        }
        .tag(node.path)
        .help(node.path)
        .contextMenu {
            FileTreeContextMenu(node: node, isExpanded: context.isExpanded(node.path), context: context)
        }
    }
}

/// Error and warning counts of a file: symbol plus number, so they do not rely on color alone.
private struct DiagnosticsBadge: View {
    let counts: DiagnosticCounts

    var body: some View {
        HStack(spacing: HIGMetrics.tightSpacing) {
            if counts.errors > 0 {
                Label("\(counts.errors)", systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
            }
            if counts.warnings > 0 {
                Label("\(counts.warnings)", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.caption)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("^[\(counts.errors) error](inflect: true), ^[\(counts.warnings) warning](inflect: true)"))
    }
}

/// The context menu of a row (and of the project header).
private struct FileTreeContextMenu: View {
    let node: ProjectNode
    let isExpanded: Bool
    let context: FileTreeRowContext

    private var actions: FileTreeActions { context.actions }

    /// Folder that "New File/Folder" in this row's context menu creates the item in.
    private var containingFolderPath: String {
        if node.isFolder { return node.path }
        let parent = (node.path as NSString).deletingLastPathComponent
        return parent.isEmpty ? "." : parent
    }

    var body: some View {
        if case .file(let file) = node {
            Button("Open") {
                context.selectedPath = node.path
                actions.open(file)
            }
            Divider()
        } else if node.path != "." {
            Button(isExpanded ? "Collapse" : "Expand") {
                let expansion = context.expansion(of: node.path)
                expansion.wrappedValue = !expansion.wrappedValue
            }
            Divider()
        }

        Button("New File…") { actions.newFile(containingFolderPath) }
        Button("New Folder…") { actions.newFolder(containingFolderPath) }

        Divider()

        if node.path != "." {
            Button("Rename…") { actions.rename(node) }
            if !node.isFolder {
                Button("Duplicate") { actions.duplicate(node) }
            }
        }
        Button("Copy Path") { actions.copyPath(node, false) }
        Button("Copy Relative Path") { actions.copyPath(node, true) }
        if !node.isFolder {
            Button("Copy Reference ![[…]]") { actions.copyReference(node) }
            Button("Insert Reference in Document") { actions.insertReference(node) }
        }

        Divider()

        Button("Show in Finder") { actions.reveal(node) }
        Button("Open in Terminal") { actions.openInTerminal(node) }

        if node.path != "." {
            Divider()
            Button("Move to Trash", role: .destructive) { actions.delete(node) }
        }
    }
}
