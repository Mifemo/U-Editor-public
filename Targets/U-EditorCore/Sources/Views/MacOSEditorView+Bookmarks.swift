import SwiftUI
#if os(macOS)
import AppKit

/// Navigate ▸ Toggle / Next / Previous Bookmark and Show Bookmarks…
extension MacOSEditorView {
    func bookmarkCommand(_ command: String) {
        switch command {
        case "list":
            if bookmarkStore.all.isEmpty {
                Alerts.showError("There are no bookmarks.",
                                 message: "Navigate ▸ Toggle Bookmark (⌃⌘B) marks the current line.",
                                 in: windowReference.window)
            } else {
                showBookmarkList = true
            }
        case "clear":
            bookmarkStore.removeAll(in: selectedFile)
        case "next", "previous":
            guard let target = BookmarkStore.next(from: cursorLine, in: bookmarkStore.lines(for: selectedFile),
                                                   forward: command == "next") else {
                NSSound.beep()
                return
            }
            scrollEditorToLine(target)
        default:
            guard let file = selectedFile, !Self.isUntitled(file) else {
                Alerts.showError("Save the document first: bookmarks belong to a file.", in: windowReference.window)
                return
            }
            bookmarkStore.toggle(cursorLine, in: file)
        }
    }

    /// Every bookmark as a palette entry ("file.swift:12 — the line's text").
    var bookmarkPaletteCommands: [PaletteCommand] {
        var cache: [String: [String]] = [:]
        if let selectedFile { cache[selectedFile] = editorContent.components(separatedBy: "\n") }
        var commands = bookmarkStore.all.map { entry -> PaletteCommand in
            if cache[entry.path] == nil {
                cache[entry.path] = (try? String(contentsOfFile: entry.path, encoding: .utf8))?
                    .components(separatedBy: "\n") ?? []
            }
            let lines = cache[entry.path] ?? []
            let text = entry.line < lines.count ? lines[entry.line].trimmingCharacters(in: .whitespaces) : ""
            let name = (entry.path as NSString).lastPathComponent
            return PaletteCommand(id: "bookmark.\(entry.path):\(entry.line)", title: "\(name):\(entry.line + 1)  \(text)",
                                  category: "Bookmark") {
                openFile(entry.path, atLine: entry.line)
            }
        }
        commands.append(PaletteCommand(id: "bookmark.clearAll", title: "Remove All Bookmarks", category: "Bookmarks") {
            bookmarkStore.removeAll()
        })
        return commands
    }
}
#endif
