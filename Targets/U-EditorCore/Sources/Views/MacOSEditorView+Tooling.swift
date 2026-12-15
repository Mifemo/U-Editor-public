import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// The work the language packs drive besides Run, Build and Test: problems from build output, the pack's linter on
/// the saved file, and the bar that offers to install missing tools.
extension MacOSEditorView {
    /// What the linter task depends on: the file, a counter bumped by every save, and the setting.
    struct PackLintKey: Equatable {
        var file: String?
        var revision: Int
        var enabled: Bool
    }

    /// What the missing-tools task depends on.
    struct ToolPromptKey: Equatable {
        var file: String?
        var enabled: Bool
    }

    /// Adds the tooling tasks to the window content. Split off `body` to keep its modifier chain small for the type
    /// checker.
    func withToolingWork<Content: View>(_ content: Content) -> some View {
        content
            .task(id: PackLintKey(file: selectedFile, revision: packLintRevision, enabled: packLintEnabled)) {
                await refreshPackLint()
            }
            .task(id: ToolPromptKey(file: selectedFile, enabled: missingToolPromptEnabled)) {
                await refreshMissingToolsPrompt()
            }
    }

    // MARK: Build output

    /// Reads the problems out of what the last Build, Run or Test printed (Navigator ▸ Issues).
    func collectBuildIssues() {
        guard processOutputStart <= consoleOutput.count else { return }
        let output = consoleOutput[processOutputStart...].joined(separator: "\n")
        let problems = BuildOutput.parse(output)
        buildIssues = IssueItem.items(from: problems, workingDirectory: effectiveWorkingDirectory())
    }

    // MARK: Linter

    /// Runs the language pack's linter on the saved file, a moment after the file opened or was saved. The linter reads
    /// the file on disk, so a file with unsaved edits is not checked; the old results stay until the next save.
    @MainActor
    func refreshPackLint() async {
        if packLintFile != selectedFile {
            packLintFile = selectedFile
            if !packLintDiagnostics.isEmpty { packLintDiagnostics = [] }
        }
        guard packLintEnabled, let file = selectedFile, !Self.isUntitled(file), !isViewerDocument, isSaved,
              FileManager.default.fileExists(atPath: file) else {
            if !packLintDiagnostics.isEmpty { packLintDiagnostics = [] }
            return
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        if Task.isCancelled { return }
        let probe = await ToolchainEnvironment.probe()
        let workspace = currentProjectPath.isEmpty ? nil : currentProjectPath
        let outcome = await Task.detached(priority: .utility) {
            PackLintService.lint(file: file, workspace: workspace, probe: probe)
        }.value
        // The user may have switched files while the linter ran.
        if Task.isCancelled || selectedFile != file { return }
        switch outcome {
        case .diagnostics(let found, _):
            // New ids would re-highlight the editor; only publish real changes.
            if found.map(\.message) != packLintDiagnostics.map(\.message)
                || found.map(\.range) != packLintDiagnostics.map(\.range) {
                packLintDiagnostics = found
            }
        case .missingTool, .notApplicable:
            if !packLintDiagnostics.isEmpty { packLintDiagnostics = [] }
        case .failed(_, let message):
            if !packLintDiagnostics.isEmpty { packLintDiagnostics = [] }
            consoleOutput.append("⚠️ \(message)")
        }
    }

    // MARK: Missing tools

    /// Looks for the tools of the open file's language and shows the bar when some are missing.
    @MainActor
    func refreshMissingToolsPrompt() async {
        guard missingToolPromptEnabled, let file = selectedFile, !Self.isUntitled(file), !isViewerDocument else {
            if toolPrompt != nil { toolPrompt = nil }
            return
        }
        let probe = await ToolchainEnvironment.probe()
        let dismissed = MissingToolsPromptStore.dismissed().union(MissingToolsPromptStore.dismissedForNow())
        let prompt = await Task.detached(priority: .utility) {
            MissingToolsAdvisor.prompt(forFile: file, store: LanguagePackStore.shared,
                                       doctor: ToolchainDoctor(probe: probe), dismissed: dismissed)
        }.value
        if Task.isCancelled || selectedFile != file { return }
        if toolPrompt != prompt { toolPrompt = prompt }
    }

    /// The bar above the editor for `prompt`.
    func missingToolsBar(for prompt: MissingToolsPrompt) -> some View {
        MissingToolsBar(
            prompt: prompt,
            onCopy: {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(prompt.copyText, forType: .string)
            },
            onNotNow: {
                MissingToolsPromptStore.dismissForNow(prompt.packId)
                toolPrompt = nil
            },
            onDontAskAgain: {
                MissingToolsPromptStore.dismiss(prompt.packId)
                toolPrompt = nil
            })
    }
}
#endif
