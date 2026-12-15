import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Notebook panel (cells of `# %%` scripts, R Markdown, Quarto and Jupyter files) and its commands.
extension MacOSEditorView {
    var notebookPane: some View {
        NotebookPanelView(model: notebookModel, onGoToLine: { line in
            if let file = selectedFile { openFile(file, atLine: line) }
        }, onRender: { notebookRender() })
        .onAppear { notebookSync() }
        .onChange(of: editorContent) { notebookSync() }
        .onChange(of: selectedFile) { notebookSync() }
    }

    /// Hands the active document to the notebook model.
    func notebookSync() {
        notebookModel.onCommit = { text in editorContent = text }
        notebookModel.pythonExecutable = replBridge.interpreter?.path
        notebookModel.load(path: selectedFile ?? "", text: editorContent, defaultLanguageId: editorLanguageId ?? replPack?.id)
    }

    func notebookRender() {
        guard selectedFile != nil else { return }
        saveCurrentFileNow()
        notebookSync()
        notebookModel.render { path in NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
    }

    /// Editor menu and palette: "show", "runCell", "runAll", "render" (the `ueReplCommand` notification, `notebook:` prefix).
    func notebookCommand(_ raw: String) {
        notebookSync()
        switch raw {
        case "show":
            showBottomPanel(.notebook)
        case "runCell":
            showBottomPanel(.notebook)
            // Text notebooks: the cell at the cursor. A Jupyter file has its Run buttons in the panel.
            if notebookModel.ipynb == nil, let cell = NotebookParser.cell(at: cursorLine, in: notebookModel.cells) {
                notebookModel.run(.cell(cell.index))
            }
        case "runAll":
            showBottomPanel(.notebook)
            notebookModel.run(.all)
        case "render":
            showBottomPanel(.notebook)
            notebookRender()
        case "runCellRepl":
            notebookRunCellInRepl()
        default:
            break
        }
    }

    var notebookPaletteCommands: [PaletteCommand] {
        [
            PaletteCommand(id: "notebook.show", title: "Show Notebook", category: "View") { notebookCommand("show") },
            PaletteCommand(id: "notebook.runCell", title: "Run Notebook Cell", category: "Editor") { notebookCommand("runCell") },
            PaletteCommand(id: "notebook.runAll", title: "Run All Notebook Cells", category: "Editor") { notebookCommand("runAll") },
            PaletteCommand(id: "notebook.runCellRepl", title: "Run Notebook Cell in REPL", category: "Editor") { notebookCommand("runCellRepl") },
            PaletteCommand(id: "notebook.render", title: "Knit or Render Document", category: "Editor") { notebookCommand("render") },
        ]
    }
}
#endif
