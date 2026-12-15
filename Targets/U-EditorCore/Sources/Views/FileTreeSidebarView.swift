import SwiftUI

/// Main file tree sidebar view using SwiftUI OutlineGroup
public struct FileTreeSidebarView: View {
    @State private var expandedPaths: Set<String> = []
    @State private var selectedPath: String? = nil
    @State private var searchText: String = ""
    @State private var showingContextMenu: String? = nil
    @State private var renamingPath: String? = nil
    @State private var newName: String = ""
    
    private let projectRoot: ProjectNode
    private let onSelectNode: (ProjectNode?) -> Void
    private let onCreateFile: (String, String) -> Void
    private let onDeleteFile: (String) -> Void
    private let onRenameFile: (String, String) -> Void
    private let onDuplicateFile: (String) -> Void
    
    public init(
        projectRoot: ProjectNode,
        onSelectNode: @escaping (ProjectNode?) -> Void = { _ in },
        onCreateFile: @escaping (String, String) -> Void = { _, _ in },
        onDeleteFile: @escaping (String) -> Void = { _ in },
        onRenameFile: @escaping (String, String) -> Void = { _, _ in },
        onDuplicateFile: @escaping (String) -> Void = { _ in }
    ) {
        self.projectRoot = projectRoot
        self.onSelectNode = onSelectNode
        self.onCreateFile = onCreateFile
        self.onDeleteFile = onDeleteFile
        self.onRenameFile = onRenameFile
        self.onDuplicateFile = onDuplicateFile
    }
    
    public var body: some View {
        VStack(spacing: 8) {
            // Search bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search files...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            
            // File tree
            if case .folder = projectRoot {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        FileTreeCellView(
                            node: projectRoot,
                            isExpanded: expandedPaths.contains(projectRoot.path),
                            isSelected: selectedPath == projectRoot.path,
                            searchText: searchText,
                            onToggleExpand: { toggleExpanded(projectRoot.path) },
                            onSelect: { selected(projectRoot) },
                            onShowContextMenu: { showingContextMenu = projectRoot.path },
                            onRename: { startRename(at: projectRoot.path, currentName: projectRoot.name) }
                        )
                        
                        if expandedPaths.contains(projectRoot.path), 
                           case .folder(let folder) = projectRoot {
                            FileTreeChildrenView(
                                nodes: folder.children,
                                expandedPaths: $expandedPaths,
                                selectedPath: $selectedPath,
                                searchText: searchText,
                                onSelect: selected,
                                onShowContextMenu: { showingContextMenu = $0 },
                                onRename: startRename
                            )
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            
            Spacer()
        }
    }
    
    private func toggleExpanded(_ path: String) {
        if expandedPaths.contains(path) {
            expandedPaths.remove(path)
        } else {
            expandedPaths.insert(path)
        }
    }
    
    private func selected(_ node: ProjectNode) {
        selectedPath = node.path
        onSelectNode(node)
    }
    
    private func startRename(at path: String, currentName: String) {
        renamingPath = path
        newName = currentName
    }
    
    @ViewBuilder
    private func contextMenuItems(for path: String) -> some View {
        Button(action: { onCreateFile(path, "New File") }) {
            Label("New File", systemImage: "doc.badge.plus")
        }
        
        Button(action: { onDeleteFile(path) }) {
            Label("Delete", systemImage: "trash")
        }
        
        Button(action: { startRename(at: path, currentName: (path as NSString).lastPathComponent) }) {
            Label("Rename", systemImage: "pencil")
        }
        
        Button(action: { onDuplicateFile(path) }) {
            Label("Duplicate", systemImage: "doc.on.doc")
        }
    }
}

/// Individual file/folder cell in the tree
public struct FileTreeCellView: View {
    let node: ProjectNode
    let isExpanded: Bool
    let isSelected: Bool
    let searchText: String
    let onToggleExpand: () -> Void
    let onSelect: () -> Void
    let onShowContextMenu: () -> Void
    let onRename: () -> Void
    
    private var icon: String {
        switch node {
        case .file:
            return "doc.text"
        case .folder:
            return isExpanded ? "folder.open" : "folder"
        }
    }
    
    private var shouldShow: Bool {
        if searchText.isEmpty { return true }
        return node.name.localizedCaseInsensitiveContains(searchText)
    }
    
    public var body: some View {
        if shouldShow {
            HStack(spacing: 6) {
                // Expand/collapse button (only for folders)
                if node.isFolder {
                    Button(action: onToggleExpand) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .frame(width: 16)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("")
                        .frame(width: 16)
                }
                
                // File icon
                Image(systemName: icon)
                    .foregroundColor(.accentColor)
                
                // File name
                Text(node.name)
                    .lineLimit(1)
                
                Spacer()
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
            .cornerRadius(4)
            .onTapGesture(count: 2, perform: onRename)
            .onTapGesture(perform: onSelect)
            .contextMenu {
                Button(action: onRename) {
                    Label("Rename", systemImage: "pencil")
                }
                Button(action: onShowContextMenu) {
                    Label("More", systemImage: "ellipsis")
                }
            }
        }
    }
}

/// Recursive view for tree children
struct FileTreeChildrenView: View {
    let nodes: [ProjectNode]
    @Binding var expandedPaths: Set<String>
    @Binding var selectedPath: String?
    let searchText: String
    let onSelect: (ProjectNode) -> Void
    let onShowContextMenu: (String) -> Void
    let onRename: (String, String) -> Void
    
    var body: some View {
        ForEach(nodes, id: \.id) { node in
            VStack(alignment: .leading, spacing: 0) {
                FileTreeCellView(
                    node: node,
                    isExpanded: expandedPaths.contains(node.path),
                    isSelected: selectedPath == node.path,
                    searchText: searchText,
                    onToggleExpand: { toggleExpanded(node.path) },
                    onSelect: { onSelect(node) },
                    onShowContextMenu: { onShowContextMenu(node.path) },
                    onRename: { onRename(node.path, node.name) }
                )
                .padding(.leading, 16)
                
                if expandedPaths.contains(node.path),
                   case .folder(let folder) = node {
                    FileTreeChildrenView(
                        nodes: folder.children,
                        expandedPaths: $expandedPaths,
                        selectedPath: $selectedPath,
                        searchText: searchText,
                        onSelect: onSelect,
                        onShowContextMenu: onShowContextMenu,
                        onRename: onRename
                    )
                }
            }
        }
    }
    
    private func toggleExpanded(_ path: String) {
        if expandedPaths.contains(path) {
            expandedPaths.remove(path)
        } else {
            expandedPaths.insert(path)
        }
    }
}

#if DEBUG
/// Xcode canvas preview.
struct FileTreeSidebarView_Previews: PreviewProvider {
    static var previews: some View {
        let root = ProjectFolder(
            path: ".",
            name: "Project",
            modificationDate: Date(),
            isHidden: false,
            children: [
                .file(ProjectFile(
                    path: "README.md",
                    name: "README.md",
                    size: 1024,
                    modificationDate: Date(),
                    type: "public.plain-text",
                    isHidden: false
                )),
                .folder(ProjectFolder(
                    path: "src",
                    name: "src",
                    modificationDate: Date(),
                    isHidden: false,
                    children: [
                        .file(ProjectFile(
                            path: "src/main.swift",
                            name: "main.swift",
                            size: 2048,
                            modificationDate: Date(),
                            type: "com.apple.swift-source",
                            isHidden: false
                        ))
                    ]
                ))
            ]
        )
        
        FileTreeSidebarView(projectRoot: .folder(root))
    }
}
#endif
