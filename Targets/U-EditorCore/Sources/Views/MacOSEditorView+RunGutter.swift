import SwiftUI
import LanguageKit

#if os(macOS)

// Run gutter: a ▶ next to `main` functions and single tests (see `RunnableLines`). The ▶ occupies the leading edge of
// the gutter; clicking the line number still toggles a breakpoint (see `LineNumberRulerView.mouseDown`).
extension MacOSEditorView {
    /// Runnable lines of the open file by 0-based line. Empty for unsupported languages and very large files.
    var runnableLines: [Int: RunnableLine] {
        guard let language = editorLanguageId, RunnableLines.supports(language), editorContent.utf8.count < 400_000 else {
            return [:]
        }
        var map: [Int: RunnableLine] = [:]
        for item in RunnableLines.find(in: editorContent, languageID: language) { map[item.line] = item }
        return map
    }

    /// Runs the program (for `main`) or the single test on the 0-based `line`, streaming output to the console.
    func runRunnable(atLine line: Int) {
        guard !isRunning, !isBuilding, let item = runnableLines[line], let file = selectedFile else { return }
        guard saveNamedDocuments() else { return }
        let workDir = effectiveWorkingDirectory()
        var plan: RunPlan?
        switch item.kind {
        case .main:
            plan = RunPlan.runPlan(workingDirectory: workDir, activeFile: file,
                                   custom: RunConfigurationStore.commands(for: workDir).run)
        case .test:
            let prefix = workDir.hasSuffix("/") ? workDir : workDir + "/"
            let relative = file.hasPrefix(prefix) ? String(file.dropFirst(prefix.count)) : file
            if let language = editorLanguageId,
               let command = RunnableLines.testCommand(languageID: language, name: item.name, relativeFile: relative) {
                plan = RunPlan.shell(command, in: workDir)
            }
        }
        guard let plan else {
            showBottomPanel(.console)
            consoleOutput.append("❌ Don't know how to run \(item.name) here. Set a command in Product ▸ Run Configuration…")
            return
        }
        isRunning = true
        prepareConsoleForProcess()
        consoleOutput.append("▶️ \(plan.summary)")
        launchProcess(command: plan.command,
                      args: plan.arguments,
                      cwd: plan.workingDirectory,
                      finishedLabel: item.kind == .main ? "Run" : "Test") { [self] in
            isRunning = false
        }
    }
}

#endif
