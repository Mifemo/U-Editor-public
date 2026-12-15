import SwiftUI
import TextEngineLib
import LanguageKit
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

#if os(macOS)

// File handling: new/open/save/duplicate, loading projects and files, auto-save and external change watching.
extension MacOSEditorView {
    /// Opens a new untitled document in its own tab (the current document's unsaved text is kept in its tab).
    func createNewDocument() {
        createNewDocument(template: nil)
    }

    /// Opens a new untitled document, prefilled from `template` (its extension sets the language and the name
    /// proposed on the first save).
    func createNewDocument(template: NewFileTemplate?) {
        guard confirmDiscardUnsavedChanges(opening: nil) else { return }
        let numbers = tabItems.compactMap { tab -> Int? in
            guard Self.isUntitled(tab.filePath), tab.title.hasPrefix("Untitled-") else { return nil }
            return Int(tab.title.dropFirst("Untitled-".count))
        }
        let tabId = UUID().uuidString
        let tab = TabBarView.TabItem(id: tabId, title: "Untitled-\((numbers.max() ?? 0) + 1)",
                                     filePath: Self.untitledPrefix + tabId, isDirty: false)
        if let template {
            untitledExtensions[tab.filePath] = template.fileExtension
            if !template.contents.isEmpty { tabBuffers[tab.filePath] = template.contents }
        }
        tabItems.append(tab)
        activeTabId = tabId
        showUntitled(tab)
    }

    /// The extension of an untitled document (its template's, else the "New file extension" setting).
    func untitledExtension(for path: String) -> String {
        untitledExtensions[path] ?? EditorSettings.newFileExtension
    }

    /// Shows an open panel and loads the chosen file.
    func openFileDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            loadFile(at: url.path)
        }
    }

    /// Shows a folder picker and loads the chosen folder as the project.
    func openFolderDialog() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            currentProjectPath = url.path
            loadProjectFromPath(url.path)
        }
    }

    /// Scans a folder into the file tree and makes it the current project. `isReload` keeps the tree's expanded
    /// folders and does not log (used after file operations and by the Refresh button).
    func loadProjectFromPath(_ path: String, isReload: Bool = false) {
        if !isReload {
            isProjectOpen = true
            workspaceMode = .project
            RecentItemsStore.shared.addProject(path)
            isLoading = true
            consoleOutput.append("Loading project from: \(path)")
            lspBridge.setProjectRoot(path)
            watchProjectTree(path)
            DispatchQueue.main.async { refreshNoteIndex() }
            fileTreeExpanded = ["."]
            fileTreeSelection = nil
            fileTreeFilter = ""
            terminalDirectory = nil
        }
        let options = FileSystemManager.LoadOptions(
            excludedNames: EditorSettings.excludedNames,
            showHidden: EditorSettings.showHiddenFiles
        )
        Task {
            do {
                let fsManager = FileSystemManager()
                let node = try await fsManager.loadProjectFromPath(path, options: options)
                await MainActor.run {
                    // A different folder may have been opened while this one was loading.
                    guard currentProjectPath == path else { return }
                    projectRoot = node
                    isLoading = false
                    if !isReload { consoleOutput.append("✓ Project loaded: \((path as NSString).lastPathComponent)") }
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    consoleOutput.append("❌ Error loading project: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Reads a project file into the editor, opens a tab, starts watching it for external changes and informs the language server.
    func loadFileContent(_ file: ProjectFile) async {
        let fullPath = URL(fileURLWithPath: currentProjectPath)
            .appendingPathComponent(file.path)
            .path
        if await MainActor.run(body: { opensInViewer(fullPath) }) {
            await MainActor.run {
                if fullPath != selectedFile { openViewer(fullPath) } else { addTabForFile(fullPath) }
            }
            return
        }
        let alreadyOpen = await MainActor.run { () -> Bool in
            guard fullPath == selectedFile else { return false }
            addTabForFile(fullPath)
            return true
        }
        guard !alreadyOpen else { return }
        let proceed = await MainActor.run { confirmDiscardUnsavedChanges(opening: fullPath) && confirmOpeningLargeFile(fullPath) }
        guard proceed else { return }
        do {

            consoleOutput.append("Reading file: \(file.path)")
            let fsManager = FileSystemManager()
            let content = try await fsManager.readFile(at: fullPath, encoding: file.encoding)
            await MainActor.run {
                showLoaded(content, forPath: fullPath)
                editorLanguageId = Self.isLargeFile(fullPath) ? "text" : getLanguageId(for: fullPath, fallbackName: file.name)
                selectedFile = fullPath
                consoleOutput.append("✓ File loaded: \(file.name) (\(content.utf8.count) bytes)")

                // Add tab for this file
                addTabForFile(fullPath)
                updateActiveTabStatus()
                startWatchingActiveFile(fullPath)
                noteOpenedFile(fullPath)
            }
            await lspBridge.openFile(path: fullPath, content: content, language: editorLanguageId)
            await refreshDiffMarkers()
        } catch {
            await MainActor.run {
                consoleOutput.append("❌ Error reading file: \(error.localizedDescription)")
            }
        }
    }

    /// Writes the active document and every stashed (unsaved) tab buffer to disk.
    func saveAllFiles() {
        saveCurrentFile()
        // Untitled documents have no path; they are saved one by one with a save panel.
        let pending = tabBuffers.filter { !Self.isUntitled($0.key) }.mapValues(Self.cleanedForSave)
        guard !pending.isEmpty else { return }
        Task {
            let fsManager = FileSystemManager()
            for (path, text) in pending {
                do {
                    try await fsManager.writeFile(at: path, content: text)
                    await MainActor.run {
                        if let stashed = tabBuffers[path], Self.cleanedForSave(stashed) == text { tabBuffers.removeValue(forKey: path) }
                        if let index = tabItems.firstIndex(where: { $0.filePath == path }) { tabItems[index].isDirty = false }
                        consoleOutput.append("✓ Saved \((path as NSString).lastPathComponent)")
                    }
                } catch {
                    await MainActor.run { showErrorAlert("Couldn't save \((path as NSString).lastPathComponent): \(error.localizedDescription)") }
                }
            }
        }
    }

    /// Marks the current editor text as identical to the file on disk.
    func markClean() {
        isSaved = true
        savedContent = editorContent
    }

    /// Saves the open file a moment after the last edit when "Auto-save" is on (Settings > General).
    /// Untitled documents are never auto-saved (that would need a save panel).
    func scheduleAutoSave() {
        autoSaveTask?.cancel()
        guard EditorSettings.autoSaveEnabled, selectedFile != nil, !isSaved else { return }
        let delay = EditorSettings.autoSaveDelay
        autoSaveTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // Auto-save writes the text as it is: whitespace cleanups and formatting would change the text under
                // the caret while the user is typing (they run on ⌘S).
                if !isSaved, let selectedFile { saveCurrentFile(at: selectedFile, applyCleanups: false) }
            }
        }
    }

    /// Saves to the current path, or asks for a path if the document is untitled. When Settings asks for it, the
    /// language server fixes all problems and organizes imports first (see `runCodeActionsThenSave`).
    func saveCurrentFile() {
        if runsCodeActionsOnSave {
            runCodeActionsThenSave()
            return
        }
        saveCurrentFileNow()
    }

    /// The save of ⌘S after the language server's source actions: formats first when "Format the document on ⌘S" is on.
    func saveCurrentFileNow() {
        if let file = selectedFile, UserDefaults.standard.bool(forKey: SettingsKey.fixOnSave),
           let pack = LanguagePackStore.shared.pack(forPath: file), pack.fix != nil {
            fixDocument(file: file, pack: pack) { saveCurrentFileAfterFix() }
            return
        }
        saveCurrentFileAfterFix()
    }

    /// Runs the pack's `fix` command on the document and puts the result in the editor, then calls `completion` on
    /// the main queue (or saves the stashed buffer when the user switched documents meanwhile). A missing or failing
    /// tool is reported in the console and never blocks the save.
    func fixDocument(file: String, pack: LanguagePack, then completion: @escaping () -> Void) {
        let text = editorContent
        let tabId = activeTabId
        let workspace = currentProjectPath.isEmpty ? nil : currentProjectPath
        Task {
            let outcome = await Task.detached {
                PackTooling.fix(text: text, file: file, pack: pack, workspace: workspace)
            }.value
            await MainActor.run {
                switch outcome {
                case .formatted(let tool, let fixed):
                    if fixed != text, editorContent == text, activeTabId == tabId {
                        postToEditor(.ueReplaceDocument, fixed)
                        consoleOutput.append("✓ Fixed with \(tool)")
                    }
                case .failed(let tool, let message):
                    consoleOutput.append("❌ \(tool): \(message)")
                case .missingTool(_, let hint):
                    consoleOutput.append(hint)
                case .noFormatter:
                    break
                }
                // Saved after the fixed text has reached the editor binding.
                DispatchQueue.main.async {
                    if activeTabId == tabId, selectedFile == file {
                        completion()
                    } else {
                        saveStashedBuffer(forPath: file)
                    }
                }
            }
        }
    }

    /// The rest of the save: formats first when "Format the document on ⌘S" is on, then writes the file.
    func saveCurrentFileAfterFix() {
        if let selectedFile {
            if UserDefaults.standard.bool(forKey: SettingsKey.formatOnSave),
               UserDefaults.standard.bool(forKey: SettingsKey.externalFormatter),
               ExternalFormatter.installedFormatter(forLanguage: editorLanguageId,
                                                    fileName: (selectedFile as NSString).lastPathComponent) != nil {
                let tabId = activeTabId
                formatDocument {
                    // Saved after the formatted text has reached the editor binding, unless the user switched to
                    // another document meanwhile: then that file's stashed text is saved as it is.
                    DispatchQueue.main.async {
                        if activeTabId == tabId, self.selectedFile == selectedFile {
                            saveCurrentFile(at: selectedFile)
                        } else {
                            saveStashedBuffer(forPath: selectedFile)
                        }
                    }
                }
                return
            }
            saveCurrentFile(at: selectedFile)
        } else if hasOpenDocument {
            saveCurrentFileAs()
        }
    }

    /// Shows a save panel and writes the document to the chosen path.
    func saveCurrentFileAs() {
        guard hasOpenDocument else { return }
        guard !isViewerDocument else {
            // A viewer tab has no text; writing it would create an empty file.
            showErrorAlert("Images, PDFs and Office files can't be saved as text. Use Edit as Markdown to convert them first.")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save File"
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        if selectedFile == nil {
            let untitledPath = tabItems.first(where: { $0.id == activeTabId })?.filePath ?? ""
            panel.nameFieldStringValue = documentTitle + "." + untitledExtension(for: untitledPath)
            if !currentProjectPath.isEmpty {
                panel.directoryURL = URL(fileURLWithPath: currentProjectPath, isDirectory: true)
            }
        } else {
            panel.nameFieldStringValue = documentTitle
            if let selectedFile {
                panel.directoryURL = URL(fileURLWithPath: selectedFile).deletingLastPathComponent()
            }
        }

        // A sheet keeps the window (and its active tab) fixed until the panel is closed.
        let tabId = activeTabId
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url, activeTabId == tabId else { return }
            saveCurrentFile(at: url.path)
        }
        if let window = windowReference.window {
            panel.beginSheetModal(for: window, completionHandler: completion)
        } else {
            panel.begin(completionHandler: completion)
        }
    }

    /// Applies the on-save cleanups chosen in Settings > Editor (trailing whitespace, final newline).
    static func cleanedForSave(_ text: String) -> String {
        var result = text
        if EditorSettings.trimTrailingWhitespace {
            result = result
                .components(separatedBy: "\n")
                .map { line -> String in
                    let hasCR = line.hasSuffix("\r")
                    var body = hasCR ? String(line.dropLast()) : line
                    while let last = body.last, last == " " || last == "\t" { body.removeLast() }
                    return hasCR ? body + "\r" : body
                }
                .joined(separator: "\n")
        }
        if EditorSettings.ensureFinalNewline, !result.isEmpty, !result.hasSuffix("\n") {
            result += "\n"
        }
        return result
    }

    /// Writes the editor text to `path`, updates dirty/watch state and notifies the language server (`didSave`) and git gutter.
    func saveCurrentFile(at path: String, applyCleanups: Bool = true) {
        // A viewer tab (image, PDF, …) has no text: writing it would destroy the file.
        if isViewerDocument { return }
        let cleaned = applyCleanups ? Self.cleanedForSave(editorContent) : editorContent
        if cleaned != editorContent { editorContent = cleaned }
        let snapshot = cleaned
        let wasUntitled = selectedFile == nil
        let isNewPath = selectedFile != path
        let tabIdAtStart = activeTabId
        Task {
            do {
                let fsManager = FileSystemManager()
                try await fsManager.writeFile(at: path, content: snapshot)
                Task.detached(priority: .utility) { LocalHistory.shared.record(snapshot, for: path) }
                await MainActor.run {
                    guard activeTabId == tabIdAtStart else {
                        // The user switched documents while the file was written: only that tab's state changes.
                        finishBackgroundSave(path: path, snapshot: snapshot, tabId: tabIdAtStart)
                        return
                    }
                    if isNewPath {
                        RecentItemsStore.shared.addFile(path)
                        // Untitled document or "Save As": the tab now belongs to the new file.
                        if let activeId = activeTabId, let tab = tabItems.first(where: { $0.id == activeId }) {
                            tabBuffers.removeValue(forKey: tab.filePath)
                        }
                        retargetActiveTab(to: path)
                        editorLanguageId = getLanguageId(for: path, fallbackName: URL(fileURLWithPath: path).lastPathComponent)
                    }
                    selectedFile = path
                    // Only adopt the file's folder as the working folder when no project is open (or loading): tree paths are relative to the project
                    // root, and overwriting it broke every later click in the file tree.
                    if !isProjectOpen { currentProjectPath = URL(fileURLWithPath: path).deletingLastPathComponent().path }
                    savedContent = snapshot
                    tabBuffers.removeValue(forKey: path)
                    isSaved = (editorContent == snapshot) // edits made while the save was running stay dirty
                    updateActiveTabStatus()
                    lastInAppSaveAt = Date()
                    packLintRevision += 1
                    if latexmkOnSave, path.lowercased().hasSuffix(".tex") { runLatexmkOnSave() }
                    consoleOutput.append("✓ Saved \(URL(fileURLWithPath: path).lastPathComponent)")
                    if watchedFilePath != path {
                        startWatchingActiveFile(path)
                    }
                    if isNewPath, projectRoot != nil, path.hasPrefix(currentProjectPath + "/") {
                        reloadFileTree()
                    }
                }
                if wasUntitled || isNewPath {
                    let language = await MainActor.run { editorLanguageId }
                    await lspBridge.openFile(path: path, content: snapshot, language: language)
                } else {
                    await lspBridge.didSave(content: snapshot)
                }
                await refreshDiffMarkers()
            } catch {
                await MainActor.run {
                    showErrorAlert("Couldn't save \((path as NSString).lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    /// A save that finished after the user switched to another tab: updates that tab (and its stashed text) instead
    /// of the editor, which now shows a different document.
    func finishBackgroundSave(path: String, snapshot: String, tabId: String?) {
        guard let tabId, let index = tabItems.firstIndex(where: { $0.id == tabId }) else { return }
        let oldPath = tabItems[index].filePath
        if oldPath != path {
            // Untitled document or Save As: the tab now belongs to the new file.
            if let stash = tabBuffers.removeValue(forKey: oldPath), stash != snapshot { tabBuffers[path] = stash }
            untitledExtensions.removeValue(forKey: oldPath)
            tabItems[index] = TabBarView.TabItem(id: tabId, title: URL(fileURLWithPath: path).lastPathComponent,
                                                 filePath: path, isDirty: tabBuffers[path] != nil)
        } else {
            if let stash = tabBuffers[path], stash == snapshot { tabBuffers.removeValue(forKey: path) }
            tabItems[index].isDirty = tabBuffers[path] != nil
        }
        lastInAppSaveAt = Date()
        consoleOutput.append("✓ Saved \(URL(fileURLWithPath: path).lastPathComponent)")
    }

    /// Writes the stashed (unsaved) text of a file that is not shown in the editor.
    func saveStashedBuffer(forPath path: String) {
        guard let text = tabBuffers[path] else { return }
        Task {
            do {
                try await FileSystemManager().writeFile(at: path, content: text)
                await MainActor.run {
                    if tabBuffers[path] == text { tabBuffers.removeValue(forKey: path) }
                    if let index = tabItems.firstIndex(where: { $0.filePath == path }) {
                        tabItems[index].isDirty = tabBuffers[path] != nil
                    }
                    lastInAppSaveAt = Date()
                }
            } catch {
                await MainActor.run { showErrorAlert("Couldn't save \((path as NSString).lastPathComponent): \(error.localizedDescription)") }
            }
        }
    }

    /// Copies the current file (as saved on disk) next to the original and opens the copy.
    func duplicateCurrentFile() {
        guard let selectedFile else {
            consoleOutput.append("❌ Save the document first: only files can be duplicated")
            return
        }
        duplicateFile(atPath: selectedFile)
    }

    /// Copies a file to "name copy N.ext" in the same folder and opens it.
    func duplicateFile(atPath path: String) {
        Task {
            do {
                let duplicatedPath = try await FileSystemManager().duplicateFile(at: path)
                await MainActor.run {
                    consoleOutput.append("✓ Duplicated to \(URL(fileURLWithPath: duplicatedPath).lastPathComponent)")
                    if projectRoot != nil { reloadFileTree() }
                    loadFile(at: duplicatedPath)
                }
            } catch {
                await MainActor.run {
                    consoleOutput.append("❌ Error duplicating file: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Loads a file from an absolute path into the editor (used for files outside the project tree).
    func loadFile(at path: String, confirmed: Bool = false) {
        if opensInViewer(path) {
            if path != selectedFile { openViewer(path) } else { addTabForFile(path) }
            return
        }
        // The file is already in the editor: reloading it from disk would drop unsaved edits.
        if path == selectedFile {
            addTabForFile(path)
            return
        }
        Task {
            if !confirmed {
                let proceed = await MainActor.run { confirmDiscardUnsavedChanges(opening: path) }
                guard proceed else { return }
            }
            do {
                let fsManager = FileSystemManager()
                let content = try await fsManager.readFile(at: path)
                await MainActor.run {
                    selectedFile = path
                    // Only adopt the file's folder as the working folder when no project is open (or loading): tree paths are relative to the project
                    // root, and overwriting it broke every later click in the file tree.
                    if !isProjectOpen { currentProjectPath = URL(fileURLWithPath: path).deletingLastPathComponent().path }
                    showLoaded(content, forPath: path)
                    editorLanguageId = getLanguageId(for: path, fallbackName: URL(fileURLWithPath: path).lastPathComponent)
                    consoleOutput.append("✓ File loaded: \(URL(fileURLWithPath: path).lastPathComponent)")

                    // Add tab for this file
                    addTabForFile(path)
                    updateActiveTabStatus()
                    startWatchingActiveFile(path)
                    noteOpenedFile(path)
                }
                await lspBridge.openFile(path: path, content: content, language: editorLanguageId)
                await refreshDiffMarkers()
            } catch {
                await MainActor.run {
                    showErrorAlert("Couldn't open \(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    /// Language id for the language server, derived from the file extension (falls back to the display name).
    func getLanguageId(for path: String, fallbackName: String) -> String? {
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.isEmpty ? (fallbackName as NSString).pathExtension : url.pathExtension
        guard !ext.isEmpty else { return nil }
        return LanguageRegistry.languageIdForExtension(ext) ?? ext.lowercased()
    }

    /// Async version of loadFile so we can await its completion.
    func loadFileAsync(at path: String) async {
        if await MainActor.run(body: { opensInViewer(path) }) {
            await MainActor.run {
                if path != selectedFile { openViewer(path) } else { addTabForFile(path) }
            }
            return
        }
        let alreadyOpen = await MainActor.run { () -> Bool in
            guard path == selectedFile else { return false }
            addTabForFile(path)
            if let line = pendingScrollLine {
                scrollEditorToLine(line)
                pendingScrollLine = nil
            }
            return true
        }
        guard !alreadyOpen else { return }
        let proceed = await MainActor.run { confirmDiscardUnsavedChanges(opening: path) && confirmOpeningLargeFile(path) }
        guard proceed else { return }
        do {
            let fsManager = FileSystemManager()
            let content = try await fsManager.readFile(at: path)
            await MainActor.run {
                selectedFile = path
                // Only adopt the file's folder as the working folder when no project is open (or loading): tree paths are relative to the project
                // root, and overwriting it broke every later click in the file tree.
                if !isProjectOpen { currentProjectPath = URL(fileURLWithPath: path).deletingLastPathComponent().path }
                showLoaded(content, forPath: path)
                editorLanguageId = Self.isLargeFile(path)
                    ? "text" : getLanguageId(for: path, fallbackName: URL(fileURLWithPath: path).lastPathComponent)
                consoleOutput.append("✓ File loaded: \(URL(fileURLWithPath: path).lastPathComponent)")
                addTabForFile(path)
                updateActiveTabStatus()
                startWatchingActiveFile(path)
                noteOpenedFile(path)
            }
            await lspBridge.openFile(path: path, content: content, language: editorLanguageId)
            await refreshDiffMarkers()
            // Apply any pending scroll once the new content is mounted.
            if let line = await MainActor.run(body: { pendingScrollLine }) {
                // Small delay so SwiftUI renders the new text first.
                try? await Task.sleep(nanoseconds: 50_000_000)
                await MainActor.run {
                    scrollEditorToLine(line)
                    pendingScrollLine = nil
                }
            }
        } catch {
            await MainActor.run {
                showErrorAlert("Couldn't open \(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    /// Start watching `path` for external modifications. Replaces any
    /// previously-watched path. Events fired within ~1s of an in-app
    /// save are suppressed as self-echoes.
    func startWatchingActiveFile(_ path: String) {
        let watcher = fileWatcher
        let previous = watchedFilePath
        watchedFilePath = path
        Task {
            if let previous {
                await watcher.stopWatching(path: previous)
            }
            do {
                try await watcher.startWatching(path: path) { event in
                    Task { @MainActor in
                        handleExternalFileEvent(path: path, event: event)
                    }
                }
            } catch {
                // Watcher failed (e.g., file doesn't exist yet) — fail
                // silently; reload still works on user request.
            }
        }
    }

    /// Stops the file-system watcher of the previously active file.
    func stopWatchingActiveFile() {
        guard let previous = watchedFilePath else { return }
        watchedFilePath = nil
        let watcher = fileWatcher
        Task { await watcher.stopWatching(path: previous) }
    }

    /// Reacts to a change on disk: reloads silently when there are no unsaved edits, otherwise asks the user. Events within one second of an in-app save are ignored.
    @MainActor
    func handleExternalFileEvent(path: String, event: FileSystemWatcher.FileSystemEvent) {
        // Ignore our own writes.
        if let saved = lastInAppSaveAt, Date().timeIntervalSince(saved) < 1.0 {
            return
        }
        guard path == selectedFile else { return }

        switch event {
        case .deleted, .renamed:
            consoleOutput.append("⚠️ \(URL(fileURLWithPath: path).lastPathComponent) was removed on disk")
            return
        case .modified, .metadataChanged, .unknown:
            break
        }

        Task {
            let diskContent: String
            do {
                diskContent = try await FileSystemManager().readFile(at: path)
            } catch {
                await MainActor.run {
                    consoleOutput.append("⚠️ Couldn't re-read \(URL(fileURLWithPath: path).lastPathComponent): \(error.localizedDescription)")
                }
                return
            }
            await MainActor.run {
                // The user may have switched documents while the file was read.
                guard selectedFile == path, diskContent != editorContent else { return }
                if isSaved {
                    // Clean buffer — adopt disk content silently (it stays clean: it is what is on disk).
                    savedContent = diskContent
                    editorContent = diskContent
                    consoleOutput.append("↻ \(URL(fileURLWithPath: path).lastPathComponent) reloaded from disk")
                } else {
                    pendingExternalContent = diskContent
                    showExternalChangeAlert = true
                }
            }
        }
    }
}

extension MacOSEditorView {
    /// Files above this size open as plain text after asking (highlighting and checks would make editing slow).
    static let largeFileLimit = 20 * 1024 * 1024

    static func isLargeFile(_ path: String) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.intValue ?? 0
        return size > largeFileLimit
    }

    /// Asks before opening a very large file; true to open it.
    func confirmOpeningLargeFile(_ path: String) -> Bool {
        guard Self.isLargeFile(path) else { return true }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
        let alert = NSAlert()
        alert.messageText = "“\((path as NSString).lastPathComponent)” is \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))."
        alert.informativeText = "Large files open as plain text without syntax highlighting, and editing them can be slow."
        alert.addButton(withTitle: "Open")
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
}
#endif
