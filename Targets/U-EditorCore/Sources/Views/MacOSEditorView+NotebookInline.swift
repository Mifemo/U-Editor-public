import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit
import SwiftTerm

extension TerminalSession {
    /// The text of the terminal's active buffer (screen and scrollback), for REPL output capture.
    func bufferText() -> String {
        String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self)
    }
}

/// Inline output of notebook cells and REPL output capture (Editor ▸ Run Notebook Cell in REPL).
extension MacOSEditorView {
    /// One-line output summaries after the last line of each cell that has output (drawn like inlay hints).
    var notebookInlineLines: [Int: String] {
        let outputs = notebookModel.inlineText
        guard !outputs.isEmpty, notebookModel.ipynb == nil, let format = notebookModel.format,
              notebookModel.path == (selectedFile ?? "") else { return [:] }
        let cells = NotebookParser.parse(editorContent, format: format, defaultLanguageId: editorLanguageId)
        return NotebookInline.lines(cells: cells, outputs: outputs, text: editorContent)
    }

    /// Sends the cell at the cursor to the language's REPL tab between two marker lines, then reads its output
    /// from the terminal text and shows it under the cell. The variables stay in the REPL session.
    func notebookRunCellInRepl() {
        notebookSync()
        guard notebookModel.ipynb == nil,
              let cell = NotebookParser.cell(at: cursorLine, in: notebookModel.cells), cell.kind == .code,
              let languageId = cell.languageId ?? replPack?.id, ReplCapture.isSupported(languageId: languageId),
              let pack = LanguagePackStore.shared.pack(id: languageId), pack.repl != nil else {
            showErrorAlert("No REPL output to capture",
                           detail: "Put the cursor in a Python, R, Julia or Octave cell of a notebook script, R Markdown or Quarto file.")
            return
        }
        let existing = terminalSessions.sessions.contains { $0.replLanguageId == pack.id && $0.isRunning }
        guard let session = replSession(for: pack), let launch = session.replLaunch else { return }
        let token = ReplCapture.newToken()
        guard let payload = ReplCapture.payload(code: cell.source, token: token, languageId: languageId,
                                                bracketedPaste: launch.bracketedPaste,
                                                collapseBlankLines: launch.collapseBlankLines) else { return }
        let model = notebookModel
        let index = cell.index
        let code = cell.source
        showBottomPanel(.terminal)
        Task {
            // A fresh REPL needs a moment to start before it reads input.
            if !existing { try? await Task.sleep(nanoseconds: 1_200_000_000) }
            session.send(payload)
            // Poll the terminal for up to two minutes.
            for _ in 0..<240 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard session.isRunning else { return }
                if let output = ReplCapture.extract(terminal: session.bufferText(), token: token,
                                                    languageId: languageId, code: code) {
                    model.setCapturedOutput(index, text: output)
                    return
                }
            }
        }
    }
}
#endif
