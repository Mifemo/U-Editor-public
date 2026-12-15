import SwiftUI
import TextEngineLib
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// Tab handling: opening tabs, per-tab unsaved buffers, untitled documents and the discard/close confirmations.
extension MacOSEditorView {
    /// Untitled documents have a tab whose `filePath` is this prefix plus the tab id; their text is kept in
    /// `tabBuffers` under that pseudo path while another tab is active.
    static let untitledPrefix = "untitled:"

    static func isUntitled(_ path: String) -> Bool { path.hasPrefix(untitledPrefix) }

    var activeTab: TabBarView.TabItem? {
        tabItems.first(where: { $0.id == activeTabId })
    }

    /// The tab strip above the editor: select, close, reorder by dragging and take over tabs from other windows.
    var tabStrip: some View {
        TabBarForEditor(
            tabs: $tabItems,
            activeTabId: $activeTabId,
            compact: compactTabs,
            onSelectTab: handleTabSelection,
            onCloseTab: handleTabClose,
            onCloseOthers: { closeOtherTabs(keeping: $0) },
            onCloseToRight: { closeTabsToTheRight(of: $0) },
            onCloseAll: closeAllTabs,
            onReveal: { tab in revealInFinder(path: tab.filePath) },
            onCopyPath: { tab in copyToPasteboard(tab.filePath) },
            onMoveToNewWindow: moveTabToNewWindow,
            onDetachTab: detachTab,
            onAcceptTab: acceptDroppedTab
        )
    }

    /// A tab dragged here from another window (dropped at position `index` of the strip): the other window saves and
    /// closes it, and the file opens here as the active tab. Returns false when it can't move (untitled document, file
    /// gone); later failures (a save error) show an alert in the window the tab came from and leave the tab there.
    func acceptDroppedTab(_ payload: TabDragPayload, at index: Int) -> Bool {
        guard !Self.isUntitled(payload.path), FileManager.default.fileExists(atPath: payload.path) else { return false }
        // Not inside the drop callback: the source tab disappears from the window the drag started in.
        Task { @MainActor in takeOverTab(payload, at: index) }
        return true
    }

    private func takeOverTab(_ payload: TabDragPayload, at index: Int) {
        if let existing = tabItems.first(where: { $0.filePath == payload.path }) {
            guard TabTransfer.detach(payload) else { return }
            handleTabSelection(existing.id)
            return
        }
        guard confirmDiscardUnsavedChanges(opening: payload.path), TabTransfer.detach(payload) else { return }
        let tab = TabBarView.TabItem(id: UUID().uuidString,
                                     title: URL(fileURLWithPath: payload.path).lastPathComponent,
                                     filePath: payload.path, isDirty: false)
        Motion.animate(.easeOut(duration: 0.15)) {
            tabItems = TabOrdering.inserting(tab, at: index, in: tabItems)
        }
        activeTabId = tab.id
        showTab(tab)
    }

    /// Window ▸ Move Tab Left / Move Tab Right: moves the active tab one place.
    func moveActiveTab(left: Bool) {
        guard let id = activeTabId else { return }
        let moved = left ? TabOrdering.moveLeft(id, in: tabItems) : TabOrdering.moveRight(id, in: tabItems)
        guard moved != tabItems else { NSSound.beep(); return }
        Motion.animate(.easeOut(duration: 0.15)) { tabItems = moved }
        if let message = TabOrdering.positionAnnouncement(of: id, in: moved) {
            NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                                 userInfo: [NSAccessibility.NotificationUserInfoKey.announcement: message])
        }
    }

    /// Adds a tab for the file unless one already exists, and selects it.
    func addTabForFile(_ path: String) {
        if let existingTab = tabItems.first(where: { $0.filePath == path }) {
            activeTabId = existingTab.id
            return
        }
        let tab = TabBarView.TabItem(id: UUID().uuidString, title: URL(fileURLWithPath: path).lastPathComponent, filePath: path, isDirty: false)
        tabItems.append(tab)
        activeTabId = tab.id
    }

    /// Called before the editor text is replaced by another document. Returns true if it is safe to go on.
    ///
    /// Unsaved edits are kept in `tabBuffers` (files by path, untitled documents by their pseudo path) and come back
    /// when the tab is selected again, so switching tabs never loses work. Opening the active file does nothing.
    func confirmDiscardUnsavedChanges(opening path: String?) -> Bool {
        guard !isSaved else { return true }
        if let path, path == selectedFile { return true }
        if let current = selectedFile {
            tabBuffers[current] = editorContent
            return true
        }
        if let tab = activeTab, Self.isUntitled(tab.filePath) {
            tabBuffers[tab.filePath] = editorContent
            return true
        }

        return Alerts.confirmDestructiveNow("Discard the untitled document?",
                                            message: "It has never been saved. To keep it, choose Cancel and save it first.",
                                            actionTitle: "Don’t Save")
    }

    /// Asks whether tabs with unsaved changes may be closed.
    func confirmCloseDirtyTabs(_ titles: [String]) -> Bool {
        let title = titles.count == 1
            ? "Close “\(titles[0])” without saving?"
            : "Close \(titles.count) tabs without saving?"
        var message = titles.count == 1 ? "" : titles.joined(separator: ", ") + "\n\n"
        message += "Your changes will be lost. To keep them, choose Cancel and save first."
        return Alerts.confirmDestructiveNow(title, message: message, actionTitle: "Don’t Save")
    }

    /// Makes the tab active and shows its document (stashing unsaved edits of the document being left).
    func handleTabSelection(_ tabId: String) {
        // Re-selecting the active tab must not reload it from disk (that dropped unsaved edits).
        guard tabId != activeTabId, let tab = tabItems.first(where: { $0.id == tabId }) else { return }
        guard confirmDiscardUnsavedChanges(opening: tab.filePath) else { return }
        activeTabId = tabId
        showTab(tab)
    }

    /// Loads the document of `tab` into the editor (no confirmation).
    func showTab(_ tab: TabBarView.TabItem) {
        if Self.isUntitled(tab.filePath) {
            showUntitled(tab)
        } else {
            loadFile(at: tab.filePath, confirmed: true)
        }
    }

    /// Shows an untitled document (its stashed text, or empty).
    func showUntitled(_ tab: TabBarView.TabItem) {
        stopWatchingActiveFile()
        Task { await lspBridge.closeCurrentFile() }
        selectedFile = nil
        let text = tabBuffers.removeValue(forKey: tab.filePath) ?? ""
        savedContent = ""
        editorContent = text
        isSaved = text.isEmpty
        editorLanguageId = getLanguageId(for: "untitled.\(untitledExtension(for: tab.filePath))", fallbackName: tab.title) ?? "markdown"
        diffMarkers = [:]
        updateActiveTabStatus()
    }

    /// Clears the editor when the last tab was closed (the welcome screen is shown).
    func closeDocument() {
        stopWatchingActiveFile()
        Task { await lspBridge.closeCurrentFile() }
        selectedFile = nil
        savedContent = ""
        editorContent = ""
        isSaved = true
        editorLanguageId = nil
        diffMarkers = [:]
        cursor = EditorCursor()
        cursorLine = 0
        selectedText = ""
    }

    /// Closes a tab (asking first if it has unsaved changes); if it was active, its neighbour becomes active.
    func handleTabClose(_ tabId: String) {
        closeTabs(withIds: [tabId])
    }

    func closeOtherTabs(keeping tabId: String) {
        closeTabs(withIds: Set(tabItems.map(\.id)).subtracting([tabId]))
    }

    func closeTabsToTheRight(of tabId: String) {
        guard let index = tabItems.firstIndex(where: { $0.id == tabId }) else { return }
        closeTabs(withIds: Set(tabItems[(index + 1)...].map(\.id)))
    }

    func closeAllTabs() {
        closeTabs(withIds: Set(tabItems.map(\.id)))
    }

    /// Closes the active tab (File > Close Tab).
    /// File ▸ Close Tab (⌘W): closes the active tab, or the window when no tab is open (as in Safari and Xcode).
    func closeActiveTab() {
        if let id = activeTabId {
            handleTabClose(id)
        } else {
            windowReference.window?.performClose(nil)
        }
    }

    /// Closes the given tabs after one confirmation for all of those with unsaved changes.
    func closeTabs(withIds ids: Set<String>) {
        let closing = tabItems.filter { ids.contains($0.id) }
        guard !closing.isEmpty else { return }
        let dirty = closing.filter { tab in
            (tab.id == activeTabId && !isSaved) || (tab.id != activeTabId && tabBuffers[tab.filePath] != nil)
        }
        if !dirty.isEmpty, !confirmCloseDirtyTabs(dirty.map(\.title)) { return }

        for tab in closing {
            if !Self.isUntitled(tab.filePath) {
                recentlyClosedPaths.removeAll { $0 == tab.filePath }
                recentlyClosedPaths.append(tab.filePath)
                if recentlyClosedPaths.count > 20 { recentlyClosedPaths.removeFirst() }
            }
            tabBuffers.removeValue(forKey: tab.filePath)
            untitledExtensions.removeValue(forKey: tab.filePath)
            tabLayouts.removeValue(forKey: tab.id)
        }
        let activeIndex = tabItems.firstIndex(where: { $0.id == activeTabId })
        let activeClosed = activeTabId.map { ids.contains($0) } ?? false
        tabItems.removeAll { ids.contains($0.id) }

        guard activeClosed else { return }
        if tabItems.isEmpty {
            activeTabId = nil
            closeDocument()
        } else {
            let next = tabItems[min(activeIndex ?? 0, tabItems.count - 1)]
            activeTabId = next.id
            // The closed document's edits were discarded above; show the neighbour without stashing anything.
            isSaved = true
            showTab(next)
        }
    }

    /// ⌃Tab / ⌃⇧Tab, ⌘1…⌘9 (⌘9 = last tab), ⇧⌘T (reopen the last closed tab) and Window ▸ Move Tab Left/Right.
    func runTabCommand(_ command: String) {
        switch command {
        case "moveLeft", "moveRight":
            moveActiveTab(left: command == "moveLeft")
        case "reopen":
            while let path = recentlyClosedPaths.popLast() {
                if FileManager.default.fileExists(atPath: path) {
                    loadFile(at: path)
                    return
                }
            }
            NSSound.beep()
        case "next", "previous":
            guard tabItems.count > 1, let index = tabItems.firstIndex(where: { $0.id == activeTabId }) else { return }
            let step = command == "next" ? 1 : -1
            handleTabSelection(tabItems[(index + step + tabItems.count) % tabItems.count].id)
        default:
            guard let number = Int(command), number >= 1, !tabItems.isEmpty else { return }
            let index = number == 9 ? tabItems.count - 1 : number - 1
            guard tabItems.indices.contains(index) else { return }
            handleTabSelection(tabItems[index].id)
        }
    }

    /// Copies the document dirty state (`!isSaved`) onto the active tab.
    func updateActiveTabStatus() {
        if let activeId = activeTabId, let tabIndex = tabItems.firstIndex(where: { $0.id == activeId }),
           tabItems[tabIndex].isDirty != !isSaved {
            tabItems[tabIndex].isDirty = !isSaved
        }
    }

    /// Points the active tab at `path` after "Save As" (or the first save of an untitled document).
    func retargetActiveTab(to path: String) {
        guard let index = tabItems.firstIndex(where: { $0.id == activeTabId }) else {
            addTabForFile(path)
            return
        }
        guard tabItems[index].filePath != path else { return }
        untitledExtensions.removeValue(forKey: tabItems[index].filePath)
        let id = tabItems[index].id
        tabItems[index] = TabBarView.TabItem(id: id, title: URL(fileURLWithPath: path).lastPathComponent, filePath: path, isDirty: false)
        // Another tab of the same file would now be a duplicate.
        tabItems.removeAll { $0.filePath == path && $0.id != id }
    }

    /// Shows a file that was read from disk. If unsaved edits of that file were stashed, they are shown instead
    /// (and the document stays dirty); `savedContent` always remains the text on disk.
    func showLoaded(_ diskContent: String, forPath path: String) {
        let text = tabBuffers.removeValue(forKey: path) ?? diskContent
        savedContent = diskContent
        editorContent = text
        isSaved = (text == diskContent)
    }
}

#endif
