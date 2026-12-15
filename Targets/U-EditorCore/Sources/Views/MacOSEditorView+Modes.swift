import SwiftUI
#if os(macOS)
import AppKit

/// Welcome window, Document/Project modes, editor layouts (Source / Split / Preview / Visual), Focus mode and the detached
/// preview window.
extension MacOSEditorView {
    /// What the window shows: a lean writing view for single documents, or the full IDE.
    enum WorkspaceMode: String {
        case document, project
    }

    /// How the active tab is shown: source only, source and preview side by side, preview only, or the visual
    /// (WYSIWYG) Markdown editor.
    enum EditorLayout: String, CaseIterable, Identifiable {
        case source, split, preview, visual
        var id: String { rawValue }
        var title: String {
            switch self {
            case .source: return "Source"
            case .split: return "Split"
            case .preview: return "Preview"
            case .visual: return "Visual"
            }
        }
        var symbol: String {
            switch self {
            case .source: return "doc.plaintext"
            case .split: return "rectangle.split.2x1"
            case .preview: return "eye"
            case .visual: return "textformat"
            }
        }
        /// Whether the rendered preview is part of the layout.
        var showsPreview: Bool { self == .split || self == .preview }
    }

    var isProjectMode: Bool { workspaceMode == .project }

    /// Split editor: the document twice, side by side or one above the other.
    enum EditorSplit: String {
        case none, sideBySide, stacked
    }

    func toggleSplit(_ split: EditorSplit) {
        editorSplit = editorSplit == split ? .none : split
    }

    /// Languages with a real rendered preview.
    var isPreviewableLanguage: Bool {
        let lang = editorLanguageId?.lowercased() ?? ""
        let ext = selectedFile.map { ($0 as NSString).pathExtension } ?? ""
        return ["markdown", "md", "mdown", "mkd", "html", "htm", "latex", "tex"].contains(lang) || isLaTeXFile
            || ToolPreview.handles(ext)
    }

    /// What the menu bar shows for this window (published with `focusedSceneValue`; see `EditorCommands`).
    var commandState: EditorCommandState {
        let language = editorLanguageId?.lowercased() ?? ""
        return EditorCommandState(
            hasDocument: hasOpenDocument,
            isMarkup: hasOpenDocument && (isMarkdownDocument || isLaTeXFile || ["html", "htm"].contains(language)),
            isMarkdown: hasOpenDocument && isMarkdownDocument,
            isProjectMode: isProjectMode,
            isProjectOpen: isProjectOpen,
            layout: currentLayout.rawValue,
            isConsoleVisible: store.layoutState.bottomPanelVisible && isProjectMode,
            isPreviewVisible: isPreviewShown,
            isChatVisible: isRightPanelShown && rightPanelTab == .chat,
            isOutlineVisible: store.layoutState.leftPanelVisible && visibleSidebarTab == .outline,
            isFocusMode: isFocusMode,
            isBuilding: isBuilding,
            isRunning: isRunning,
            isDebugging: debugController != nil,
            canReopenTab: !recentlyClosedPaths.isEmpty,
            canMoveTabLeft: activeTabId.map { TabOrdering.canMoveLeft($0, in: tabItems) } ?? false,
            canMoveTabRight: activeTabId.map { TabOrdering.canMoveRight($0, in: tabItems) } ?? false,
            isDevContainerActive: docker.activeDevContainer != nil
        )
    }

    /// Markdown documents can also be edited visually.
    var isMarkdownDocument: Bool {
        HighlightEngine.markdownLanguages.contains(editorLanguageId?.lowercased() ?? "")
    }

    /// The layouts offered for the active document (Visual only for Markdown).
    var availableLayouts: [EditorLayout] {
        EditorLayout.allCases.filter { $0 != .visual || isMarkdownDocument }
    }

    /// The layout of the active tab (Document mode opens previewable files side by side with their preview).
    var currentLayout: EditorLayout {
        if isFocusMode { return .source }
        if let id = activeTabId, let layout = tabLayouts[id], layout != .visual || isMarkdownDocument { return layout }
        return workspaceMode == .document && isPreviewableLanguage ? .split : .source
    }

    func setLayout(_ layout: EditorLayout) {
        guard let id = activeTabId, layout != .visual || isMarkdownDocument else { return }
        tabLayouts[id] = layout
    }

    // MARK: Modes

    /// Called after a file was loaded into the editor: remembers files opened on their own (files of the open
    /// project are reachable through the project).
    func noteOpenedFile(_ path: String) {
        if !isProjectOpen || !path.hasPrefix(currentProjectPath + "/") {
            RecentItemsStore.shared.addFile(path)
        }
        // A note outside the indexed folder: index its folder for [[links]] and backlinks.
        if NoteLinks.noteExtensions.contains((path as NSString).pathExtension.lowercased()), noteIndex?.root != notesRoot {
            DispatchQueue.main.async { refreshNoteIndex() }
        }
        // Back to where the caret was the last time (unless a jump to a definition is pending).
        if pendingScrollLine == nil, let line = CaretMemory.line(for: path), line > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if selectedFile == path { scrollEditorToLine(line) }
            }
        }
    }

    /// Window ▸ Welcome to U-Editor (⇧⌘1).
    func showStartScreen() {
        openWindow(id: EditorWindows.welcomeId)
    }

    /// Lets the Welcome window hand requests to this window while it is empty (see `EditorWindows.dispatch`).
    func registerWindowRequestHandler() {
        EditorWindows.openWindowAction = openWindow
        EditorWindows.register(EditorWindows.Handler(
            reference: windowReference,
            isEmpty: { !hasOpenDocument && !isProjectOpen },
            perform: { performWindowRequest($0) }
        ))
    }

    func performWindowRequest(_ request: WindowRequest) {
        switch request {
        case .open(let path): openPath(path)
        case .newDocument(let template): createNewDocument(template: template)
        case .newProject: createNewProject()
        case .todaysNote: openTodaysNote()
        case .newText(let text):
            createNewDocument(template: NewFileTemplate(
                id: "text", title: "Text", subtitle: "", fileExtension: EditorSettings.newFileExtension,
                symbol: "doc.text", category: .documents, contents: text))
        }
    }

    /// Document ↔ Project. Project mode needs a folder: the open file's folder, or one picked by the user.
    func switchMode(to mode: WorkspaceMode) {
        switch mode {
        case .document:
            workspaceMode = .document
        case .project:
            if isProjectOpen {
                workspaceMode = .project
            } else if let file = selectedFile {
                let folder = (file as NSString).deletingLastPathComponent
                currentProjectPath = folder
                loadProjectFromPath(folder)
            } else {
                openFolderDialog()
            }
        }
    }

    /// File ▸ Close Project: closes the folder but keeps the open documents (in Document mode).
    func closeProject() {
        guard isProjectOpen else { return }
        // What the project runs would continue invisibly (the console is hidden in Document mode).
        if let runner = activeRunner {
            runner.terminateImmediately()
            stopBuild()
        }
        if debugController != nil { stopDebugging() }
        isProjectOpen = false
        treeWatcher.stop()
        projectRoot = nil
        isLoading = false
        fileTreeExpanded = []
        fileTreeSelection = nil
        terminalDirectory = nil
        currentProjectPath = selectedFile.map { ($0 as NSString).deletingLastPathComponent } ?? ""
        workspaceMode = .document
        saveSession()
    }

    // MARK: Opening

    /// Opens a file (as a document) or a folder (as a project).
    func openPath(_ path: String) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            RecentItemsStore.shared.remove(path)
            consoleOutput.append("❌ \(path) no longer exists")
            return
        }
        if isDirectory.boolValue {
            currentProjectPath = path
            loadProjectFromPath(path)
        } else {
            loadFile(at: path)
        }
    }

    func openURLs(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            openPath(url.path)
        }
    }

    /// File ▸ New Project…: asks for a name and location, creates the folder with a README and opens it.
    func createNewProject() {
        let panel = NSSavePanel()
        panel.title = "New Project"
        panel.prompt = "Create"
        panel.nameFieldLabel = "Project name:"
        panel.nameFieldStringValue = "My Project"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                let readme = url.appendingPathComponent("README.md")
                if !FileManager.default.fileExists(atPath: readme.path) {
                    let name = url.lastPathComponent
                    try "# \(name)\n\nDescribe your project here.\n".write(to: readme, atomically: true, encoding: .utf8)
                }
                currentProjectPath = url.path
                loadProjectFromPath(url.path)
                loadFile(at: readme.path)
            } catch {
                consoleOutput.append("❌ Could not create the project: \(error.localizedDescription)")
            }
        }
    }

    /// The window's first appearance: a request from the Welcome window or files opened from Finder before the
    /// window existed win over restoring the previous session; with neither, the window starts empty.
    func openInitialContent() {
        // The first window restores the last session; windows opened later start empty or with what they were
        // opened for (New Window, Move to New Window).
        if !EditorWindows.sessionOwnerClaimed {
            EditorWindows.sessionOwnerClaimed = true
            ownsSession = true
        }
        if !EditorWindows.pendingRequests.isEmpty {
            performWindowRequest(EditorWindows.pendingRequests.removeFirst())
            return
        }
        if !EditorWindows.pendingPaths.isEmpty {
            let path = EditorWindows.pendingPaths.removeFirst()
            if let path { openPath(path) }
            return
        }
        let pending = AppDelegate.takePendingURLs()
        if !pending.isEmpty {
            openURLs(pending)
        } else if ownsSession {
            restoreSessionIfEnabled()
        }
    }

    /// Opens a new editor window, optionally showing `path` (a file or a folder).
    func openNewWindow(showing path: String? = nil) {
        EditorWindows.pendingPaths.append(path)
        openWindow(id: EditorWindows.sceneId)
    }

    /// Tab context menu ▸ Move to New Window: saves the tab's changes, closes it here and opens it in a new window.
    func moveTabToNewWindow(_ tab: TabBarView.TabItem) {
        if detachTab(tab) { openNewWindow(showing: tab.filePath) }
    }

    /// Saves the tab's unsaved changes to disk and closes it, so that another window can open the file (new window or
    /// a tab dropped on another window). Untitled documents can't move. False if the tab stays (after an alert).
    func detachTab(_ tab: TabBarView.TabItem) -> Bool {
        guard !Self.isUntitled(tab.filePath) else { return false }
        if tab.id == activeTabId, !isSaved, let selectedFile, selectedFile == tab.filePath {
            let text = Self.cleanedForSave(editorContent)
            guard (try? text.write(toFile: selectedFile, atomically: true, encoding: .utf8)) != nil else {
                showErrorAlert("Couldn't save \(tab.title) before moving it")
                return false
            }
            markClean()
        } else if let stash = tabBuffers[tab.filePath] {
            guard (try? Self.cleanedForSave(stash).write(toFile: tab.filePath, atomically: true, encoding: .utf8)) != nil else {
                showErrorAlert("Couldn't save \(tab.title) before moving it")
                return false
            }
            tabBuffers.removeValue(forKey: tab.filePath)
        }
        if let index = tabItems.firstIndex(where: { $0.id == tab.id }) { tabItems[index].isDirty = false }
        closeTabs(withIds: [tab.id])
        return true
    }

    /// Navigator tabs of the sidebar (Document mode has no Files and Search).
    enum SidebarTab: String, CaseIterable, Identifiable {
        case files = "Files"
        case search = "Search"
        case outline = "Outline"
        case issues = "Issues"
        case todos = "TODOs"
        case tests = "Tests"
        case notes = "Notes"
        case docker = "Docker"
        case data = "Data"
        case dependencies = "Dependencies"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .files: return "folder"
            case .search: return "magnifyingglass"
            case .outline: return "list.bullet.indent"
            case .issues: return "exclamationmark.triangle"
            case .todos: return "checklist"
            case .tests: return "checkmark.diamond"
            case .notes: return "link"
            case .docker: return "shippingbox"
            case .data: return "cylinder.split.1x2"
            case .dependencies: return "square.stack.3d.up"
            }
        }
        var needsProject: Bool { self == .files || self == .search || self == .tests || self == .dependencies }
    }

    /// The tabs offered in the current mode.
    var availableSidebarTabs: [SidebarTab] {
        isProjectMode ? SidebarTab.allCases : SidebarTab.allCases.filter { !$0.needsProject }
    }

    /// The tab shown (falls back to the outline when the chosen tab is not available in Document mode).
    var visibleSidebarTab: SidebarTab {
        availableSidebarTabs.contains(sidebarTab) ? sidebarTab : .outline
    }

    /// Shows a navigator tab (opening the sidebar if needed).
    func showSidebarTab(_ tab: SidebarTab) {
        sidebarTab = tab
        if !store.layoutState.leftPanelVisible { store.send(.layout(.toggleLeftPanel)) }
        if tab == .search { searchFocusToken += 1 }
    }

    /// Edit ▸ Find in Project (⇧⌘F).
    func findInProject() {
        guard isProjectOpen else {
            isFindBarVisible = true
            return
        }
        if !isProjectMode { workspaceMode = .project }
        showSidebarTab(.search)
    }

    /// Opens `path` at `line` (0-based) from a navigator list.
    func openFile(_ path: String, atLine line: Int) {
        if path == selectedFile || path.isEmpty {
            scrollEditorToLine(line)
            return
        }
        pendingScrollLine = line
        Task { await loadFileAsync(at: path) }
    }

    /// Open files with unsaved edits (Replace All skips them).
    var dirtyFilePaths: Set<String> {
        var paths = Set(tabBuffers.keys.filter { !Self.isUntitled($0) })
        if let selectedFile, !isSaved { paths.insert(selectedFile) }
        return paths
    }

    /// Shows or hides the outline (in Project mode it shares the sidebar with the file tree).
    func toggleOutline() {
        if store.layoutState.leftPanelVisible && visibleSidebarTab == .outline {
            store.send(.layout(.toggleLeftPanel))
        } else {
            showSidebarTab(.outline)
        }
    }

    // MARK: Focus mode and detached preview

    /// Focus mode hides everything but the text (toolbar, panels, tabs, status bar).
    func toggleFocusMode() {
        Motion.animate(.easeInOut(duration: 0.2)) { isFocusMode.toggle() }
    }

    func toggleDetachedPreview() {
        if let controller = detachedPreview {
            controller.close()
            detachedPreview = nil
            return
        }
        let controller = DetachedPreviewWindowController()
        controller.onClose = { detachedPreview = nil }
        detachedPreview = controller
        controller.showWindow(nil)
        updateDetachedPreview()
    }

    func updateDetachedPreview() {
        detachedPreview?.update(html: previewHTML, isDark: isDarkAppearance, title: documentTitle)
    }
}
#endif
