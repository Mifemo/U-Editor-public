import SwiftUI
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// File tree operations: new file/folder, rename, duplicate, move to trash, reveal, copy path, refresh.
extension MacOSEditorView {
    /// Closures handed to `SimpleFileTreeView` for its rows and context menus.
    var fileTreeActions: FileTreeActions {
        FileTreeActions(
            open: { file in openFromTree(file) },
            newFile: { folder in createFileInProject(inFolder: folder) },
            newFolder: { folder in createFolderInProject(inFolder: folder) },
            rename: { node in renameNode(node) },
            duplicate: { node in duplicateFile(atPath: absolutePath(of: node.path)) },
            delete: { node in moveNodeToTrash(node) },
            copyPath: { node, relative in
                copyToPasteboard(relative ? (node.path == "." ? "." : node.path) : absolutePath(of: node.path))
            },
            reveal: { node in revealInFinder(path: absolutePath(of: node.path)) },
            openInTerminal: { node in openInTerminal(node) },
            copyReference: { node in copyToPasteboard(embedReference(to: node)) },
            insertReference: { node in
                postToEditor(.ueInsertText, embedReference(to: node))
            }
        )
    }

    /// `![[path]]` for a tree file, relative to the open document (or to the project root).
    func embedReference(to node: ProjectNode) -> String {
        let target = URL(fileURLWithPath: absolutePath(of: node.path))
        let host = selectedFile.map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: currentProjectPath).appendingPathComponent("document.md")
        return EmbedExpander.reference(to: target, fromDocument: host)
    }

    /// Absolute path of a project-relative tree path ("." is the project root).
    func absolutePath(of relativePath: String) -> String {
        if relativePath == "." || relativePath.isEmpty { return currentProjectPath }
        return (currentProjectPath as NSString).appendingPathComponent(relativePath)
    }

    /// Project-relative path of an absolute path ("." for the root).
    func relativePath(of absolutePath: String) -> String {
        if absolutePath == currentProjectPath { return "." }
        if absolutePath.hasPrefix(currentProjectPath + "/") {
            return String(absolutePath.dropFirst(currentProjectPath.count + 1))
        }
        return absolutePath
    }

    /// Opens text files in the editor; images, PDFs, archives and the like in their default app.
    func openFromTree(_ file: ProjectFile) {
        let binaryExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "ico", "icns",
                                             "pdf", "zip", "gz", "tgz", "xz", "7z", "rar", "dmg", "pkg", "app",
                                             "mp3", "wav", "aiff", "m4a", "mp4", "mov", "m4v", "xlsx", "docx", "pptx",
                                             "numbers", "pages", "key", "sqlite", "db", "o", "a", "dylib", "so"]
        let ext = (file.name as NSString).pathExtension.lowercased()
        let path = absolutePath(of: file.path)
        // Images, PDFs and Office files open in a viewer tab, as with File ▸ Open.
        if FileViewer.isViewerFile(path) {
            loadFile(at: path)
            return
        }
        if binaryExtensions.contains(ext) {
            NSWorkspace.shared.open(URL(fileURLWithPath: absolutePath(of: file.path)))
            return
        }
        Task { await loadFileContent(file) }
    }

    /// The folder the header buttons create items in: the selected folder, the selected file's folder, or the root.
    var targetFolderForNewItems: String {
        guard let selection = fileTreeSelection else { return "." }
        let absolute = absolutePath(of: selection)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: absolute, isDirectory: &isDirectory), isDirectory.boolValue {
            return selection
        }
        let parent = (selection as NSString).deletingLastPathComponent
        return parent.isEmpty ? "." : parent
    }

    /// Explorer header "New File": a file in the project, or an untitled document when no folder is open.
    func newFileFromSidebar() {
        if projectRoot == nil {
            createNewDocument()
        } else {
            createFileInProject(inFolder: targetFolderForNewItems)
        }
    }

    /// Explorer header "New Folder": a folder in the project, or the folder picker when no folder is open.
    func newFolderFromSidebar() {
        if projectRoot == nil {
            openFolderDialog()
        } else {
            createFolderInProject(inFolder: targetFolderForNewItems)
        }
    }

    /// Asks for a name (with a text field). Returns nil when cancelled. The name is validated: not empty, no "/",
    /// and nothing with that name may exist in `folder` (unless it is `allowExisting`, the item being renamed).
    func promptForName(title: String, message: String, defaultName: String, confirmTitle: String,
                       inFolder folder: String, allowExisting: String? = nil) -> String? {
        var suggestion = defaultName
        while true {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.stringValue = suggestion
            alert.accessoryView = field
            alert.addButton(withTitle: confirmTitle)
            alert.addButton(withTitle: "Cancel")
            alert.window.initialFirstResponder = field
            // Select the base name (without the extension) like Finder does.
            DispatchQueue.main.async {
                let base = (suggestion as NSString).deletingPathExtension
                field.currentEditor()?.selectedRange = NSRange(location: 0, length: (base as NSString).length)
            }
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }

            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            suggestion = name
            var problem: String?
            if name.isEmpty || name == "." || name == ".." {
                problem = "Please enter a name."
            } else if name.contains("/") || name.contains(":") {
                problem = "Names cannot contain “/” or “:”."
            } else if name != allowExisting,
                      FileManager.default.fileExists(atPath: (absolutePath(of: folder) as NSString).appendingPathComponent(name)) {
                problem = "“\(name)” already exists in this folder."
            }
            guard let problem else { return name }
            let error = NSAlert()
            error.messageText = "“\(name)” can’t be used."
            error.informativeText = problem
            error.alertStyle = .warning
            error.runModal()
        }
    }

    /// Creates an empty file in `folder` (project-relative), refreshes the tree and opens the file.
    func createFileInProject(inFolder folder: String) {
        guard projectRoot != nil else { return createNewDocument() }
        let folderName = folder == "." ? (currentProjectPath as NSString).lastPathComponent : folder
        guard let name = promptForName(
            title: "New File",
            message: "Create a file in “\(folderName)”. Include the extension (for example main.swift).",
            defaultName: "untitled.\(EditorSettings.newFileExtension)",
            confirmTitle: "Create",
            inFolder: folder
        ) else { return }
        let path = (absolutePath(of: folder) as NSString).appendingPathComponent(name)
        do {
            try Data().write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        } catch {
            consoleOutput.append("❌ Could not create \(name): \(error.localizedDescription)")
            return
        }
        consoleOutput.append("✓ Created \(relativePath(of: path))")
        fileTreeExpanded.insert(folder)
        fileTreeSelection = relativePath(of: path)
        reloadFileTree()
        loadFile(at: path)
    }

    /// Creates a folder in `folder` (project-relative), refreshes the tree and selects the new folder.
    func createFolderInProject(inFolder folder: String) {
        guard projectRoot != nil else { return openFolderDialog() }
        let folderName = folder == "." ? (currentProjectPath as NSString).lastPathComponent : folder
        guard let name = promptForName(
            title: "New Folder",
            message: "Create a folder in “\(folderName)”.",
            defaultName: "New Folder",
            confirmTitle: "Create",
            inFolder: folder
        ) else { return }
        let path = (absolutePath(of: folder) as NSString).appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false)
        } catch {
            consoleOutput.append("❌ Could not create folder \(name): \(error.localizedDescription)")
            return
        }
        consoleOutput.append("✓ Created folder \(relativePath(of: path))")
        let relative = relativePath(of: path)
        fileTreeExpanded.insert(folder)
        fileTreeExpanded.insert(relative)
        fileTreeSelection = relative
        reloadFileTree()
    }

    /// Renames a file or folder; open tabs (and stashed edits) follow the new path.
    func renameNode(_ node: ProjectNode) {
        guard node.path != "." else { return }
        let parent = (node.path as NSString).deletingLastPathComponent
        let folder = parent.isEmpty ? "." : parent
        guard let newName = promptForName(
            title: "Rename",
            message: "Enter a new name for “\(node.name)”.",
            defaultName: node.name,
            confirmTitle: "Rename",
            inFolder: folder,
            allowExisting: node.name
        ), newName != node.name else { return }

        let oldPath = absolutePath(of: node.path)
        let newPath = ((oldPath as NSString).deletingLastPathComponent as NSString).appendingPathComponent(newName)
        do {
            try FileManager.default.moveItem(atPath: oldPath, toPath: newPath)
        } catch {
            consoleOutput.append("❌ Could not rename \(node.name): \(error.localizedDescription)")
            return
        }
        consoleOutput.append("✓ Renamed \(node.name) → \(newName)")
        updateOpenPaths(from: oldPath, to: newPath)
        if node.isFolder, fileTreeExpanded.remove(node.path) != nil {
            fileTreeExpanded.insert(relativePath(of: newPath))
        }
        fileTreeSelection = relativePath(of: newPath)
        reloadFileTree()
    }

    /// Re-points tabs, stashed buffers, breakpoints and the open document from `oldPath` (a file, or a folder and
    /// everything below it) to `newPath`.
    func updateOpenPaths(from oldPath: String, to newPath: String) {
        func mapped(_ path: String) -> String? {
            if path == oldPath { return newPath }
            if path.hasPrefix(oldPath + "/") { return newPath + path.dropFirst(oldPath.count) }
            return nil
        }
        tabItems = tabItems.map { tab in
            guard let path = mapped(tab.filePath) else { return tab }
            return TabBarView.TabItem(id: tab.id, title: URL(fileURLWithPath: path).lastPathComponent, filePath: path, isDirty: tab.isDirty)
        }
        for (key, text) in tabBuffers {
            if let path = mapped(key) {
                tabBuffers.removeValue(forKey: key)
                tabBuffers[path] = text
            }
        }
        for (key, lines) in breakpointLines {
            if let path = mapped(key) {
                breakpointLines.removeValue(forKey: key)
                breakpointLines[path] = lines
            }
        }
        if let current = selectedFile, let path = mapped(current) {
            selectedFile = path
            editorLanguageId = getLanguageId(for: path, fallbackName: URL(fileURLWithPath: path).lastPathComponent)
            startWatchingActiveFile(path)
            let content = editorContent
            let language = editorLanguageId
            Task { await lspBridge.openFile(path: path, content: content, language: language) }
        }
    }

    /// Moves a file or folder to the Trash (after confirming, see Settings > General) and closes its tabs.
    func moveNodeToTrash(_ node: ProjectNode) {
        guard node.path != "." else { return }
        let path = absolutePath(of: node.path)
        if EditorSettings.confirmDelete {
            let message = node.isFolder
                ? "The folder and everything in it move to the Trash. You can put them back from the Trash."
                : "You can put it back from the Trash."
            guard Alerts.confirmDestructiveNow("Move “\(node.name)” to the Trash?", message: message,
                                               actionTitle: "Move to Trash") else { return }
        }
        NSWorkspace.shared.recycle([URL(fileURLWithPath: path)]) { _, error in
            DispatchQueue.main.async {
                if let error {
                    consoleOutput.append("❌ Could not move \(node.name) to the Trash: \(error.localizedDescription)")
                    return
                }
                consoleOutput.append("🗑 Moved \(node.name) to the Trash")
                // Close the tabs of the removed file(s) without asking: the files are gone.
                let affected = tabItems.filter { $0.filePath == path || $0.filePath.hasPrefix(path + "/") }
                for tab in affected { tabBuffers.removeValue(forKey: tab.filePath) }
                if let current = selectedFile, current == path || current.hasPrefix(path + "/") {
                    isSaved = true
                }
                closeTabs(withIds: Set(affected.map(\.id)))
                if fileTreeSelection == node.path { fileTreeSelection = nil }
                reloadFileTree()
            }
        }
    }

    /// Opens the Terminal tab of the bottom panel in the folder of `node`.
    func openInTerminal(_ node: ProjectNode) {
        var path = absolutePath(of: node.path)
        if !node.isFolder { path = (path as NSString).deletingLastPathComponent }
        terminalDirectory = path
        bottomPanelTab = .terminal
        if !store.layoutState.bottomPanelVisible { store.send(.layout(.toggleBottomPanel)) }
    }

    /// Re-reads the project folder (keeps expanded folders).
    /// Starts watching `path` so the tree follows changes made outside the editor (Git, builds, the Finder).
    func watchProjectTree(_ path: String) {
        treeWatcher.excludedNames = EditorSettings.excludedNames
        treeWatcher.onChange = { paths in
            reloadFileTree()
            if paths.contains(where: { NoteLinks.noteExtensions.contains(($0 as NSString).pathExtension.lowercased()) }) {
                refreshNoteIndex()
            }
        }
        treeWatcher.start(path: path)
    }

    func reloadFileTree() {
        guard !currentProjectPath.isEmpty, projectRoot != nil else { return }
        loadProjectFromPath(currentProjectPath, isReload: true)
    }

    /// Collapses every folder except the project root.
    func collapseFileTree() {
        fileTreeExpanded = ["."]
    }

    func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    func revealInFinder(path: String) {
        guard !path.isEmpty, !Self.isUntitled(path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

#endif
