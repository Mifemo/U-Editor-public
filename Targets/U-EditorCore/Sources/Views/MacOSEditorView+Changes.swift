import SwiftUI
#if os(macOS)
import AppKit

/// Click a change marker in the gutter: Show Change…, Stage Change (just this hunk) or Revert Change… .
extension MacOSEditorView {
    private var relativeSelectedPath: String? {
        guard let path = selectedFile, !currentProjectPath.isEmpty, path.hasPrefix(currentProjectPath + "/") else {
            return nil
        }
        return String(path.dropFirst(currentProjectPath.count + 1))
    }

    @MainActor
    func showChangeMenu(line: Int) async {
        guard let relative = relativeSelectedPath else { return }
        let backend = ProcessGitBackend()
        guard let diff = try? await backend.getDiffForFile(repositoryPath: currentProjectPath, filePath: relative,
                                                          oldRevision: nil, newRevision: nil),
              let hunk = HunkPatch.hunk(containing: line, in: diff) else {
            NSSound.beep()
            return
        }
        let menu = NSMenu(title: "Change")
        let actions: [(String, () -> Void)] = [
            ("Show Change…", {
                diffReview = DiffReview(title: "Change in \((relative as NSString).lastPathComponent)",
                                        subtitle: "Lines \(hunk.newStartLine)–\(hunk.newStartLine + max(0, hunk.newLineCount - 1))",
                                        diff: HunkPatch.fileDiff(with: hunk, from: diff))
            }),
            ("Stage Change", {
                Task { await applyHunk(hunk, path: relative, arguments: ["apply", "--cached"], label: "Staged") }
            }),
            ("Revert Change…", {
                guard isSaved else {
                    Alerts.showError("Save the document first.", message: "Revert Change works on the saved file.",
                                     in: windowReference.window)
                    return
                }
                Alerts.confirmDestructive("Revert this change?",
                                          message: "The lines go back to the last commit. You can undo this with Local History.",
                                          actionTitle: "Revert", in: windowReference.window) { confirmed in
                    guard confirmed else { return }
                    Task { await applyHunk(hunk, path: relative, arguments: ["apply", "-R"], label: "Reverted") }
                }
            }),
        ]
        CodeActionMenuTarget.shared.handlers.removeAll()
        for (index, action) in actions.enumerated() {
            let item = NSMenuItem(title: action.0, action: #selector(CodeActionMenuTarget.invoke(_:)), keyEquivalent: "")
            item.tag = index
            item.target = CodeActionMenuTarget.shared
            CodeActionMenuTarget.shared.handlers[index] = action.1
            menu.addItem(item)
            if index == 0 { menu.addItem(.separator()) }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    /// Loads the commit behind the caret line and shows it in the status bar's blame popover.
    func showBlameDetailsPopover() {
        guard let file = selectedFile, isSaved else { return }
        let line = cursorLine
        Task { @MainActor in
            guard let details = await GitBlame.details(forLine: line, of: file) else {
                NSSound.beep()
                return
            }
            blameDetails = details
            showsBlameDetails = true
        }
    }

    /// Runs `git <arguments> <patch file>` for the hunk, then refreshes the markers (and the Git panel on its next
    /// refresh). Reverting changes the file on disk; the editor reloads it.
    @MainActor
    private func applyHunk(_ hunk: DiffHunk, path: String, arguments: [String], label: String) async {
        let patch = HunkPatch.patch(for: hunk, path: path)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ueditor-hunk-\(UUID().uuidString).patch")
        do {
            try patch.write(to: file, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: file) }
            _ = try await ProcessGitBackend().runGitCommand(args: arguments + [file.path], workingDirectory: currentProjectPath)
            consoleOutput.append("✓ \(label) the change at line \(hunk.newStartLine) of \((path as NSString).lastPathComponent)")
        } catch {
            Alerts.showError("Git couldn’t apply the change.", message: error.localizedDescription, in: windowReference.window)
        }
        await refreshDiffMarkers()
    }
}
#endif
