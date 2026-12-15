import SwiftUI
import LanguageKit

#if os(macOS)

/// LaTeX workflow: root file, log → Issues, SyncTeX search, symbols, markup and word count (Format ▸ LaTeX).
extension MacOSEditorView {
    /// What to compile for the open file: its own text, or the project's root file (magic comment `% !TEX root`,
    /// or the file that `\input`s this one). A root other than the open file is read from disk, so unsaved
    /// edits of an included file show up after saving.
    func latexCompileTarget() -> (source: String, directory: URL?, rootPath: String?) {
        guard let file = selectedFile else { return (editorContent, nil, nil) }
        let folder = (file as NSString).deletingLastPathComponent
        var candidates: [LaTeXRoot.Candidate] = []
        if !editorContent.contains("\\documentclass"), LaTeXMagicComments.parse(editorContent).root == nil {
            candidates = latexCandidates(in: [folder, (folder as NSString).deletingLastPathComponent], excluding: file)
        }
        let root = LaTeXRoot.detect(path: file, source: editorContent, candidates: candidates)
        let own: (source: String, directory: URL?, rootPath: String?) = (editorContent, URL(fileURLWithPath: folder), Optional(file))
        if root == file { return own }
        guard let text = try? String(contentsOfFile: root, encoding: .utf8) else { return own }
        return (text, URL(fileURLWithPath: (root as NSString).deletingLastPathComponent), root)
    }

    private func latexCandidates(in folders: [String], excluding file: String) -> [LaTeXRoot.Candidate] {
        var result: [LaTeXRoot.Candidate] = []
        for folder in folders where !folder.isEmpty {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for name in names.sorted() where name.hasSuffix(".tex") && result.count < 60 {
                let path = (folder as NSString).appendingPathComponent(name)
                guard path != file, let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
                result.append(LaTeXRoot.Candidate(path: path, text: text))
            }
        }
        return result
    }

    /// Settings ▸ Editor ▸ "Build LaTeX with latexmk on save": a full build (reruns, biber) that replaces the preview PDF.
    func runLatexmkOnSave() {
        guard isLaTeXFile else { return }
        let target = latexCompileTarget()
        Task {
            latexCompiling = true
            defer { latexCompiling = false }
            do {
                let result = try await LaTeXCompiler.compile(source: target.source, in: target.directory, useLatexmk: true)
                latexTexURL = result.texURL
                latexRootPath = target.rootPath
                collectLaTeXIssues(result, rootPath: target.rootPath, directory: target.directory)
                if let pdf = result.pdfURL {
                    latexPDFURL = pdf
                    latexRevision += 1
                    latexLog = ""
                } else {
                    latexLog = result.log
                }
            } catch is CancellationError {
                return
            } catch {
                latexLog = error.localizedDescription
            }
        }
    }

    /// Navigator ▸ Issues: errors, warnings and bad boxes of the engine log, attached to their files.
    func collectLaTeXIssues(_ result: LaTeXCompiler.Result, rootPath: String?, directory: URL?) {
        let temporary = result.texURL?.deletingLastPathComponent().path
        let problems = LaTeXLog.parse(result.log, mainFile: rootPath).map { problem -> Problem in
            var fixed = problem
            if let file = problem.file, let temporary, file.hasPrefix(temporary) { fixed.file = rootPath }
            return fixed
        }
        buildIssues = IssueItem.items(from: problems, workingDirectory: directory?.path ?? "", source: "LaTeX")
    }

    /// Format ▸ LaTeX commands: `symbol:<command>`, `markup:<name>`, `forward`, `wordCount`.
    func handleLaTeXCommand(_ command: String) {
        guard isLaTeXFile else { return }
        if command.hasPrefix("symbol:") {
            postToEditor(.ueInsertText, String(command.dropFirst("symbol:".count)))
        } else if command.hasPrefix("markup:") {
            if let markup = LaTeXTools.Markup(rawValue: String(command.dropFirst("markup:".count))) {
                postToEditor(.ueInsertText, LaTeXTools.wrap(selectedText, as: markup))
            }
        } else if command == "forward" {
            latexForwardSearch()
        } else if command == "wordCount" {
            showLaTeXWordCount()
        }
    }

    /// Scrolls the PDF to the caret's line.
    func latexForwardSearch() {
        guard let pdf = latexPDFURL, let tex = latexTexURL, let file = selectedFile else {
            NSSound.beep()
            return
        }
        guard LaTeXSyncTeX.tool() != nil else {
            Alerts.showError("SyncTeX Not Found", message: "Install MacTeX or BasicTeX to jump between source and PDF.",
                             in: windowReference.window)
            return
        }
        let name = file == latexRootPath ? tex.path : file
        let line = cursorLine + 1
        Task {
            if let position = await LaTeXSyncTeX.forward(line: line, column: 0, file: name, pdf: pdf) {
                latexSyncTarget = position
                latexSyncToken += 1
            } else {
                NSSound.beep()
            }
        }
    }

    /// ⌘-click in the PDF: opens the source place under the click.
    func latexInverseSearch(page: Int, x: Double, y: Double) {
        guard let pdf = latexPDFURL else { return }
        Task {
            guard let source = await LaTeXSyncTeX.inverse(page: page, x: x, y: y, pdf: pdf) else { return }
            var path = source.file
            if let tex = latexTexURL, path.hasPrefix(tex.deletingLastPathComponent().path) {
                path = latexRootPath ?? selectedFile ?? path
            } else if !path.hasPrefix("/") {
                let base = (latexRootPath ?? selectedFile).map { ($0 as NSString).deletingLastPathComponent } ?? ""
                path = PackTooling.absolutePath(path, relativeTo: base)
            }
            openFile(path, atLine: source.line - 1)
        }
    }

    /// Words of the document: `texcount` for a saved file when installed, else the built-in count.
    func showLaTeXWordCount() {
        let builtIn = LaTeXTools.wordCount(editorContent)
        let file = isSaved ? selectedFile : nil
        Task {
            var words = builtIn
            var source = "Built-in count"
            if let file, let counted = await LaTeXSyncTeX.texcountWords(file: file) {
                words = counted
                source = "Counted by texcount"
            }
            let alert = NSAlert()
            alert.messageText = "\(words) Words"
            alert.informativeText = source + " (text only: no comments, math or commands)."
            alert.addButton(withTitle: "OK")
            Alerts.present(alert, in: windowReference.window) { _ in }
        }
    }
}

#endif
