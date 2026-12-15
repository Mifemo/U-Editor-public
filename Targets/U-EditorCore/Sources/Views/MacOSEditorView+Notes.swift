import SwiftUI
#if os(macOS)
import AppKit

/// Notes: wiki-links (⌘-click opens or creates the note), the note index behind `[[` completion, backlinks and tags.
extension MacOSEditorView {
    /// The folder whose notes link to each other: the project, else the open file's folder.
    var notesRoot: String {
        if isProjectOpen, !currentProjectPath.isEmpty { return currentProjectPath }
        guard let selectedFile, !Self.isUntitled(selectedFile) else { return "" }
        return (selectedFile as NSString).deletingLastPathComponent
    }

    /// Note names for `[[` completion (file names without extension).
    var noteNames: [String] {
        guard let noteIndex else { return [] }
        return noteIndex.files.map(NoteLinks.title(of:)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Rebuilds the note index in the background (after loading a project, saving, or opening the Notes tab).
    func refreshNoteIndex() {
        let root = notesRoot
        guard !root.isEmpty else {
            noteIndex = nil
            return
        }
        let excluded = EditorSettings.excludedNames
        Task {
            let index = await Task.detached(priority: .utility) {
                NoteLinks.buildIndex(root: root, excludedNames: excluded)
            }.value
            if notesRoot == root { noteIndex = index }
        }
    }

    /// The UTF-16 offset of (line, character) in the editor text.
    func offset(line: Int, character: Int) -> Int {
        var currentLine = 0
        var offset = 0
        for unit in editorContent.utf16 {
            if currentLine == line { break }
            offset += 1
            if unit == 10 { currentLine += 1 }
        }
        return offset + character
    }

    /// ⌘-click on `[[Note]]`: opens the note (at its heading for `[[Note#Heading]]`) or offers to create it.
    /// Returns false when there is no wiki-link at the position (the click then goes to the language server).
    func openWikiLink(line: Int, character: Int) -> Bool {
        guard TextEditing.DocumentKind.from(languageId: editorLanguageId) == .markdown,
              let link = NoteLinks.wikiLink(at: offset(line: line, character: character), in: editorContent) else {
            return false
        }
        openNote(target: link.target, heading: link.heading)
        return true
    }

    /// Opens the note a link names, or offers to create it next to the open document.
    func openNote(target: String, heading: String?) {
        let root = notesRoot
        let files = noteIndex?.files ?? NoteLinks.buildIndex(root: root, excludedNames: EditorSettings.excludedNames).files
        if let path = NoteLinks.resolve(target, in: files, relativeTo: root) {
            openFile(path, atLine: headingLine(heading, in: path) ?? 0)
            return
        }
        let folder = selectedFile.map { ($0 as NSString).deletingLastPathComponent } ?? root
        guard !folder.isEmpty else { return }
        let name = target.hasSuffix(".md") ? target : target + ".md"
        let path = (folder as NSString).appendingPathComponent(name)
        Alerts.confirm("Create the note “\(target)”?",
                       message: "There is no note with this name yet. It will be created in “\((folder as NSString).lastPathComponent)”.",
                       actionTitle: "Create Note", in: windowReference.window) { confirmed in
            guard confirmed else { return }
            do {
                try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                        withIntermediateDirectories: true)
                try "# \(target)\n\n".write(toFile: path, atomically: true, encoding: .utf8)
                refreshNoteIndex()
                openPath(path)
            } catch {
                Alerts.showError("The note couldn’t be created.", message: error.localizedDescription,
                                 in: windowReference.window)
            }
        }
    }

    /// The 0-based line of the Markdown heading `heading` in the file at `path`.
    private func headingLine(_ heading: String?, in path: String) -> Int? {
        guard let heading, let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let wanted = heading.lowercased()
        return HeadingExtractor.extract(from: text).first { $0.title.lowercased() == wanted }?.lineIndex
    }

    // MARK: Daily notes

    /// The folder for daily notes (Settings › Notes), else `Daily` in the notes folder or the Documents folder.
    var dailyNotesFolder: String {
        if let folder = UserDefaults.standard.string(forKey: SettingsKey.dailyNotesFolder), !folder.isEmpty {
            return (folder as NSString).expandingTildeInPath
        }
        let base = notesRoot.isEmpty
            ? (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path as NSString)
                .appendingPathComponent("Notes")
            : notesRoot
        return (base as NSString).appendingPathComponent("Daily")
    }

    /// File ▸ Open Today's Note: opens (creating from the template) `<daily folder>/<yyyy-MM-dd>.md`.
    func openTodaysNote() {
        let path = NoteTemplates.dailyNotePath(folder: dailyNotesFolder, date: Date())
        if !FileManager.default.fileExists(atPath: path) {
            let template = UserDefaults.standard.string(forKey: SettingsKey.dailyNoteTemplate)
                .flatMap { $0.isEmpty ? nil : $0 } ?? NoteTemplates.defaultDailyTemplate
            let title = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            do {
                try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                        withIntermediateDirectories: true)
                try NoteTemplates.expand(template, title: title, date: Date())
                    .write(toFile: path, atomically: true, encoding: .utf8)
            } catch {
                Alerts.showError("Today’s note couldn’t be created.", message: error.localizedDescription,
                                 in: windowReference.window)
                return
            }
        }
        openPath(path)
    }
}
#endif
