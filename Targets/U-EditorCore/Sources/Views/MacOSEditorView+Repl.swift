import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Send to REPL (Editor menu, ⌘↩), the Environment pane and scratch files. The REPL is a terminal tab running the
/// language pack's `repl` program; R and Python also load a helper script that reports variables and plots.
extension MacOSEditorView {
    enum ReplSendMode { case line, chunk, file }

    /// The pack of the active document: its language id, else its path.
    var replPack: LanguagePack? {
        let store = LanguagePackStore.shared
        if let id = editorLanguageId, let pack = store.pack(forLanguageId: id) { return pack }
        return selectedFile.flatMap { store.pack(forPath: $0) }
    }

    var replEnvironmentPane: some View {
        ReplPanesView(bridge: replBridge, projectRoot: currentProjectPath) { startReplFromMenu() }
    }

    // MARK: Commands

    /// Editor ▸ Send to REPL, File ▸ New Scratch File (the `ueReplCommand` notification) and the command palette.
    func replCommand(_ raw: String) {
        switch raw {
        case "sendLine": if !runDataToolFromEditor() { sendToRepl(.line) }
        case "sendChunk": if !runDataToolFromEditor() { sendToRepl(.chunk) }
        case "sendFile": sendToRepl(.file)
        case "start": startReplFromMenu()
        case "show": showBottomPanel(.repl)
        default:
            if raw.hasPrefix("scratch:") { newScratchFile(languageId: String(raw.dropFirst("scratch:".count))) }
            if raw.hasPrefix("notebook:") { notebookCommand(String(raw.dropFirst("notebook:".count))) }
        }
    }

    var replPaletteCommands: [PaletteCommand] {
        var commands = [
            PaletteCommand(id: "repl.sendLine", title: "Send Line or Selection to REPL", category: "Editor", shortcut: "⌘↩") { replCommand("sendLine") },
            PaletteCommand(id: "repl.sendChunk", title: "Send Chunk to REPL", category: "Editor", shortcut: "⇧⌘↩") { replCommand("sendChunk") },
            PaletteCommand(id: "repl.sendFile", title: "Send File to REPL", category: "Editor") { replCommand("sendFile") },
            PaletteCommand(id: "repl.start", title: "Start REPL", category: "Editor") { replCommand("start") },
            PaletteCommand(id: "view.environment", title: "Show Environment", category: "View") { replCommand("show") },
        ]
        for id in ScratchFile.languageIds {
            guard let pack = LanguagePackStore.shared.pack(id: id) else { continue }
            commands.append(PaletteCommand(id: "file.scratch.\(id)", title: "New \(pack.name) Scratch File", category: "File") {
                replCommand("scratch:\(id)")
            })
        }
        return commands
    }

    func startReplFromMenu() {
        guard let pack = replPack else {
            showErrorAlert("No REPL for this file", detail: "Open a file whose language has a REPL, such as Python or R.")
            return
        }
        _ = replSession(for: pack)
        showBottomPanel(.terminal)
    }

    /// Sends the selection, else the current line or chunk, else the whole file, to the REPL of the document's
    /// language, starting one when needed.
    func sendToRepl(_ mode: ReplSendMode) {
        guard let pack = replPack, pack.repl != nil else {
            showErrorAlert("No REPL for this file", detail: "Open a file whose language has a REPL, such as Python or R.")
            return
        }
        let text: String
        switch mode {
        case .file:
            text = editorContent
        case .line:
            text = selectedText.isEmpty ? (ReplChunker.lineText(in: editorContent, line: cursorLine) ?? "") : selectedText
        case .chunk:
            if !selectedText.isEmpty {
                text = selectedText
            } else if let span = ReplChunker.chunk(in: editorContent, line: cursorLine) {
                text = ReplChunker.text(in: editorContent, span: span)
            } else {
                text = ""
            }
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let existing = terminalSessions.sessions.contains { $0.replLanguageId == pack.id && $0.isRunning }
        guard let session = replSession(for: pack), let launch = session.replLaunch else { return }
        let payload = ReplPayload.make(text, bracketedPaste: launch.bracketedPaste,
                                       collapseBlankLines: launch.collapseBlankLines)
        guard !payload.isEmpty else { return }
        showBottomPanel(.terminal)
        if existing {
            session.send(payload)
        } else {
            // A fresh REPL needs a moment to start before it reads input.
            Task {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                session.send(payload)
            }
        }
    }

    /// The running REPL tab of `pack`, or a new one.
    func replSession(for pack: LanguagePack) -> TerminalSession? {
        if let session = terminalSessions.sessions.first(where: { $0.replLanguageId == pack.id && $0.isRunning }) {
            terminalSessions.selection = session.id
            return session
        }
        var interpreter: PythonInterpreter?
        if pack.id == "python" {
            replBridge.refreshInterpreters(projectRoot: currentProjectPath)
            interpreter = replBridge.interpreter
        }
        guard let launch = ReplLauncher.resolve(pack: pack, interpreter: interpreter, isInstalled: Self.isReplToolInstalled) else {
            let tool = pack.repl?.cmd ?? pack.name
            showErrorAlert("\(pack.name) REPL is not installed",
                           detail: ToolProbe.installHint(tool: tool, install: pack.lsp?.install))
            return nil
        }
        showBottomPanel(.terminal)
        let session = terminalSessions.add(workingDirectory: terminalWorkingDirectory, fontSize: consoleFontSize)
        session.pinTitle("\(pack.name) REPL")
        session.replLanguageId = pack.id
        session.replLaunch = launch
        let environment = replBridge.prepare(languageId: pack.id)
        // Julia and Octave load their helper through an argument, not an environment variable.
        var shellLaunch = launch
        if let script = replBridge.helperPath(languageId: pack.id) {
            shellLaunch.arguments += ReplBridgeLayout.startupArguments(languageId: pack.id, scriptPath: script)
        }
        session.send(ReplLauncher.shellLine(shellLaunch, environment: environment) + "\n")
        return session
    }

    private static func isReplToolInstalled(_ program: String) -> Bool {
        if program.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: program) }
        return ToolProbe.shared.isInstalled(program)
    }

    // MARK: Scratch files

    /// File ▸ New Scratch File: an empty `scratch.<ext>` in Application Support, opened as a document. The REPL
    /// commands work on it like on any file.
    func newScratchFile(languageId: String) {
        guard let pack = LanguagePackStore.shared.pack(id: languageId), let ext = pack.extensions.first else { return }
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("U-Editor/Scratches", isDirectory: true)
        do {
            try fm.createDirectory(at: base, withIntermediateDirectories: true)
            let existing = Set((try? fm.contentsOfDirectory(atPath: base.path)) ?? [])
            let url = base.appendingPathComponent(ScratchFile.fileName(fileExtension: ext, existing: existing))
            try Data().write(to: url)
            openFile(url.path, atLine: 0)
        } catch {
            showErrorAlert("Couldn’t create a scratch file", detail: error.localizedDescription)
        }
    }
}
#endif
