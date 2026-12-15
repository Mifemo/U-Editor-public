import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Data tools: SQL client (Navigator ▸ Data, ⌘↩ in a `.sql` file) and HTTP client (`.http` / `.rest` files). Results
/// appear in the bottom area's Results tab.
extension MacOSEditorView {
    // MARK: Panels

    var dataPanel: some View {
        DataPanelView(sql: sqlTools, http: httpTools, filePath: selectedFile, fileText: editorContent,
                      onShowResults: { showBottomPanel(.results) })
    }

    var resultsPane: some View {
        ResultsPaneView(sql: sqlTools, http: httpTools)
    }

    // MARK: Commands

    private var isSQLFile: Bool {
        guard let path = selectedFile else { return false }
        return (path as NSString).pathExtension.lowercased() == "sql"
    }

    private var isHTTPFile: Bool {
        guard let path = selectedFile else { return false }
        return HTTPFile.isHTTPFile(path)
    }

    /// ⌘↩ and ⇧⌘↩: runs the selection or the statement at the cursor in a `.sql` file with an active connection, or
    /// sends the request at the cursor in a `.http` file. Returns false when the file is neither (the REPL handles it).
    func runDataToolFromEditor() -> Bool {
        if isHTTPFile {
            sendHTTPRequest()
            return true
        }
        if isSQLFile, sqlTools.hasActiveConnection {
            runSQL(explain: false)
            return true
        }
        return false
    }

    /// The text to run: the selection, else the statement around the cursor.
    private var sqlToRun: String? {
        if !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return selectedText }
        return SQLCLI.statement(in: editorContent, line: cursorLine)?.text
    }

    func runSQL(explain: Bool) {
        guard sqlTools.hasActiveConnection else {
            showSidebarTab(.data)
            showErrorAlert("No database connection", detail: "Choose a connection in Navigator ▸ Data first.")
            return
        }
        guard let sql = sqlToRun else {
            showErrorAlert("There is no statement to run", detail: "Put the cursor in a statement or select the text to run.")
            return
        }
        showBottomPanel(.results)
        Task { await sqlTools.run(sql, explain: explain) }
    }

    func sendHTTPRequest() {
        let document = HTTPFile.parse(editorContent)
        guard let request = document.request(atLine: cursorLine) else {
            showErrorAlert("There is no request to send", detail: "Put the cursor in a request of this file, such as GET https://example.org.")
            return
        }
        if let path = selectedFile { httpTools.loadEnvironments(besides: path) }
        showBottomPanel(.results)
        httpTools.send(request, fileVariables: document.variables)
    }

    /// Product ▸ Data (the `ueDataCommand` notification) and the command palette.
    func dataCommand(_ raw: String) {
        switch raw {
        case "show": showSidebarTab(.data)
        case "runSQL": runSQL(explain: false)
        case "explainSQL": runSQL(explain: true)
        case "sendHTTP": sendHTTPRequest()
        case "results": showBottomPanel(.results)
        default: break
        }
    }

    var dataPaletteCommands: [PaletteCommand] {
        [
            PaletteCommand(id: "view.data", title: "Show Data", category: "View") { dataCommand("show") },
            PaletteCommand(id: "data.runSQL", title: "Run SQL Statement", category: "Data") { dataCommand("runSQL") },
            PaletteCommand(id: "data.explainSQL", title: "Explain SQL Statement", category: "Data") { dataCommand("explainSQL") },
            PaletteCommand(id: "data.sendHTTP", title: "Send HTTP Request", category: "Data") { dataCommand("sendHTTP") },
            PaletteCommand(id: "view.results", title: "Show Results", category: "View") { dataCommand("results") },
        ]
    }
}
#endif
