import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// The notebook of the active document (bottom panel ▸ Notebook): `# %%` cells, R Markdown / Quarto chunks or a
/// Jupyter file. Cells run as one interpreter run per language (see `NotebookRunner`); outputs of text notebooks live
/// here, outputs of `.ipynb` files are saved in the file.
@MainActor
final class NotebookModel: ObservableObject {
    enum RunScope { case cell(Int), all, through(Int) }

    @Published private(set) var format: NotebookFormat?
    /// Cells of a text notebook.
    @Published private(set) var cells: [NotebookCell] = []
    /// The parsed `.ipynb`.
    @Published private(set) var ipynb: IpynbDocument?
    /// Outputs of text-notebook cells by cell index.
    @Published private(set) var outputs: [Int: [NotebookOutput]] = [:]
    @Published private(set) var running: Set<Int> = []
    @Published private(set) var isRendering = false
    @Published private(set) var status = ""
    @Published private(set) var failure: String?
    private(set) var path = ""

    /// Writes new `.ipynb` text into the editor.
    var onCommit: ((String) -> Void)?
    /// The Python interpreter chosen for the project, if any.
    var pythonExecutable: String?

    private var lastCommitted: String?
    private var executionCounter = 0
    private static let maxOutputCharacters = 20_000

    var cellCount: Int { ipynb?.cells.count ?? cells.count }

    // MARK: Loading

    /// Parses `text` of the file at `path`. Called whenever the document or its text changes.
    func load(path: String, text: String, defaultLanguageId: String?) {
        if path != self.path {
            outputs = [:]
            running = []
            executionCounter = 0
            status = ""
            failure = nil
            lastCommitted = nil
        }
        self.path = path
        let detected = NotebookFormat.detect(path: path, text: text)
        if format != detected { format = detected }
        switch detected {
        case .ipynb:
            if text == lastCommitted { return }
            cells = []
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ipynb = IpynbDocument.empty(languageId: defaultLanguageId ?? "python")
                failure = nil
            } else if let document = IpynbDocument.parse(Data(text.utf8)) {
                ipynb = document
                failure = nil
            } else {
                ipynb = nil
                failure = "This file is not a valid Jupyter notebook (nbformat 4)."
            }
        case .some(let other):
            ipynb = nil
            failure = nil
            cells = NotebookParser.parse(text, format: other, defaultLanguageId: defaultLanguageId)
        case .none:
            ipynb = nil
            cells = []
            failure = nil
        }
    }

    // MARK: Editing an .ipynb

    func setSource(_ index: Int, _ source: String) {
        mutate { document in
            guard document.cells.indices.contains(index), document.cells[index].source != source else { return false }
            document.cells[index].source = source
            return true
        }
    }

    func addCell(kind: NotebookCellKind, after index: Int?) {
        mutate { document in
            let at = min((index ?? document.cells.count - 1) + 1, document.cells.count)
            document.cells.insert(IpynbCell(kind: kind), at: max(at, 0))
            return true
        }
    }

    func deleteCell(_ index: Int) {
        mutate { document in
            guard document.cells.indices.contains(index) else { return false }
            document.cells.remove(at: index)
            return true
        }
    }

    func moveCell(_ index: Int, by offset: Int) {
        mutate { document in
            let target = index + offset
            guard document.cells.indices.contains(index), document.cells.indices.contains(target) else { return false }
            document.cells.swapAt(index, target)
            return true
        }
    }

    func setKind(_ index: Int, _ kind: NotebookCellKind) {
        mutate { document in
            guard document.cells.indices.contains(index), document.cells[index].kind != kind else { return false }
            document.cells[index].kind = kind
            if kind != .code { document.cells[index].outputs = []; document.cells[index].executionCount = nil }
            return true
        }
    }

    /// Output of text-notebook cells as plain text by cell index (inline display in the editor).
    var inlineText: [Int: String] {
        outputs.compactMapValues { list in
            let text = list.map { $0.text }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }

    /// Stores output captured from a REPL tab (marker capture) for cell `index`.
    func setCapturedOutput(_ index: Int, text: String) {
        var shown = text
        if shown.count > Self.maxOutputCharacters { shown = String(shown.prefix(Self.maxOutputCharacters)) + "\n… output truncated" }
        let list = shown.isEmpty ? [] : [NotebookOutput.stream(name: "stdout", text: shown + "\n")]
        if var document = ipynb {
            guard document.cells.indices.contains(index) else { return }
            executionCounter += 1
            document.cells[index].outputs = list
            document.cells[index].executionCount = executionCounter
            ipynb = document
            commit()
        } else {
            outputs[index] = list
        }
        status = "Output captured from the REPL."
    }

    func clearOutputs() {
        if ipynb != nil {
            mutate { document in
                for i in document.cells.indices {
                    document.cells[i].outputs = []
                    document.cells[i].executionCount = nil
                }
                return true
            }
        } else {
            outputs = [:]
        }
    }

    private func mutate(_ change: (inout IpynbDocument) -> Bool) {
        guard var document = ipynb else { return }
        guard change(&document) else { return }
        ipynb = document
        commit()
    }

    private func commit() {
        guard let ipynb else { return }
        let text = String(decoding: ipynb.serialized(), as: UTF8.self)
        lastCommitted = text
        onCommit?(text)
    }

    // MARK: Running

    /// Runs the cells of `scope`. All cells of one language form one run, so they share variables.
    func run(_ scope: RunScope) {
        guard !path.isEmpty else { return }
        var jobs: [(index: Int, languageId: String, code: String)] = []
        if let ipynb {
            let language = ipynb.languageId
            for (i, cell) in ipynb.cells.enumerated() where cell.kind == .code && include(i, scope) {
                jobs.append((i, language, cell.source))
            }
        } else {
            for cell in cells where cell.kind == .code && include(cell.index, scope) {
                if let language = cell.languageId, NotebookRunner.isSupported(languageId: language) {
                    jobs.append((cell.index, language, cell.source))
                }
            }
        }
        guard !jobs.isEmpty else {
            status = "No runnable cells. Python, R and Julia cells can run."
            return
        }
        var order: [String] = []
        for job in jobs where !order.contains(job.languageId) { order.append(job.languageId) }
        failure = nil
        for language in order {
            let group = jobs.filter { $0.languageId == language }.map { (index: $0.index, code: $0.code) }
            runGroup(languageId: language, cells: group)
        }
    }

    private func include(_ index: Int, _ scope: RunScope) -> Bool {
        switch scope {
        case .all: return true
        case .cell(let i): return index == i
        case .through(let i): return index <= i
        }
    }

    private func resolve(_ program: String, languageId: String) -> String? {
        if program.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: program) ? program : nil }
        return ToolProbe.shared.find(program)
    }

    private func runGroup(languageId: String, cells group: [(index: Int, code: String)]) {
        let token = "UE" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12))
        let script = NotebookRunner.script(languageId: languageId, cells: group, token: token)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("U-Editor-Notebook", isDirectory: true)
        let file = directory.appendingPathComponent("run-\(token).\(NotebookRunner.scriptExtension(languageId: languageId))")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try script.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            failure = "Couldn’t write the cell script: \(error.localizedDescription)"
            return
        }
        guard let command = NotebookRunner.command(languageId: languageId, scriptPath: file.path,
                                                   pythonExecutable: pythonExecutable) else { return }
        guard let executable = resolve(command.executable, languageId: languageId) else {
            let pack = LanguagePackStore.shared.pack(id: languageId)
            failure = ToolProbe.installHint(tool: command.executable, install: pack?.lsp?.install)
            return
        }
        let indices = group.map { $0.index }
        running.formUnion(indices)
        status = "Running…"
        let arguments = command.arguments
        let folder = (path as NSString).deletingLastPathComponent
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                ToolRunner.run(executable: executable, arguments: arguments, workingDirectory: folder, timeout: 300)
            }.value
            try? FileManager.default.removeItem(at: file)
            self.finish(result, token: token, indices: indices)
        }
    }

    private func finish(_ result: ToolResult, token: String, indices: [Int]) {
        running.subtract(indices)
        if let error = result.launchError {
            failure = "Couldn’t start the interpreter: \(error)"
            status = ""
            return
        }
        let split = NotebookRunner.splitOutput(stdout: result.stdout, stderr: result.stderr, token: token, indices: indices)
        var updated: [Int: [NotebookOutput]] = [:]
        for index in indices {
            var text = split[index] ?? ""
            if text.count > Self.maxOutputCharacters { text = String(text.prefix(Self.maxOutputCharacters)) + "\n… output truncated" }
            updated[index] = text.isEmpty ? [] : [NotebookOutput.stream(name: "stdout", text: text + "\n")]
        }
        if var document = ipynb {
            for index in indices where document.cells.indices.contains(index) {
                executionCounter += 1
                document.cells[index].outputs = updated[index] ?? []
                document.cells[index].executionCount = executionCounter
            }
            ipynb = document
            commit()
        } else {
            for (index, value) in updated { outputs[index] = value }
        }
        if result.timedOut {
            status = "Stopped after 5 minutes."
        } else if result.exitCode != 0 {
            status = "Stopped with an error (exit status \(result.exitCode))."
        } else {
            status = "Finished."
        }
    }

    // MARK: Knit / Render

    /// Knit (R Markdown) or Render (Quarto) the saved file; `open` receives the result.
    func render(open: @escaping (String) -> Void) {
        guard let format, let command = NotebookRender.command(format: format, path: path) else { return }
        guard let executable = resolve(command.executable, languageId: format == .quarto ? "quarto" : "r") else {
            let tool = command.executable
            let hint = format == .quarto ? "Install Quarto from https://quarto.org/docs/get-started/." :
                "Install R from https://cran.r-project.org and the rmarkdown package: install.packages(\"rmarkdown\")."
            failure = "\(tool) is not installed. \(hint)"
            return
        }
        isRendering = true
        failure = nil
        status = format == .rmarkdown ? "Knitting…" : "Rendering…"
        let arguments = command.arguments
        let source = path
        let folder = (path as NSString).deletingLastPathComponent
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                ToolRunner.run(executable: executable, arguments: arguments, workingDirectory: folder, timeout: 600)
            }.value
            self.isRendering = false
            let combined = result.stdout + "\n" + result.stderr
            if result.launchError == nil, result.exitCode == 0,
               let output = NotebookRender.outputPath(source: source, toolOutput: combined,
                                                      exists: { FileManager.default.fileExists(atPath: $0) }) {
                self.status = "Created \((output as NSString).lastPathComponent)."
                open(output)
            } else {
                self.status = ""
                let tail = combined.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").suffix(12)
                self.failure = result.launchError ?? (tail.isEmpty ? "The renderer failed." : tail.joined(separator: "\n"))
            }
        }
    }
}
#endif
