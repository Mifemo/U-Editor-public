import SwiftUI
#if os(macOS)
import AppKit

/// Navigate ▸ Find References and Editor ▸ Rename Symbol, through the language server of the active file.
extension MacOSEditorView {
    /// The identifier at the caret ("" if there is none).
    var symbolAtCaret: String {
        let lines = editorContent.components(separatedBy: "\n")
        guard cursor.line < lines.count else { return "" }
        let line = lines[cursor.line] as NSString
        return line.substring(with: LineTools.wordRange(in: line, at: min(cursor.column, line.length)))
    }

    /// True when a language server is attached (and, for commands that work on a symbol, the caret is on one);
    /// otherwise explains what is missing.
    func requireLanguageServer(_ action: String, needsSymbol: Bool = true) -> Bool {
        guard lspBridge.hasActiveServer else {
            Alerts.showError("\(action) needs a language server.",
                             message: "Open the file in a project and install the language server for it "
                                 + "(for example sourcekit-lsp, typescript-language-server, pyright or rust-analyzer).",
                             in: windowReference.window)
            return false
        }
        guard !needsSymbol || !symbolAtCaret.isEmpty else {
            Alerts.showError("Place the caret on a symbol first.", in: windowReference.window)
            return false
        }
        return true
    }

    func findReferences() {
        guard requireLanguageServer("Find References") else { return }
        let symbol = symbolAtCaret
        let (line, column) = (cursor.line, cursor.column)
        Task { @MainActor in
            let locations = await lspBridge.requestReferences(line: line, character: column)
            guard !locations.isEmpty else {
                Alerts.showError("No references to “\(symbol)” were found.", in: windowReference.window)
                return
            }
            referenceResults = ReferenceResults(symbol: symbol, locations: locations,
                                                activePath: selectedFile, activeText: editorContent)
        }
    }

    func renameSymbol() {
        guard requireLanguageServer("Rename") else { return }
        renameTarget = RenameTarget(name: symbolAtCaret, line: cursor.line, character: cursor.column)
    }

    /// Renames through the server, then applies the edits (see `applyWorkspaceEdit`).
    func performRename(_ target: RenameTarget, to newName: String) async throws {
        guard newName != target.name else { return }
        guard let edit = try await lspBridge.requestRename(line: target.line, character: target.character,
                                                           newName: newName) else {
            throw RenameFailure.notRenamable(target.name)
        }
        let summary = try applyWorkspaceEdit(edit)
        consoleOutput.append("✓ Renamed “\(target.name)” to “\(newName)” in \(summary.places) places in \(summary.files) files")
    }

    /// What `applyWorkspaceEdit` changed.
    struct WorkspaceEditSummary {
        var places = 0
        var files = 0
        /// The text of the open document after the edit; nil when the edit didn't touch it.
        var activeText: String?
    }

    /// Applies a language-server edit (rename, code action, refactoring): the open document and other tabs in memory
    /// (undoable, unsaved), files that aren't open on disk.
    @discardableResult
    func applyWorkspaceEdit(_ edit: WorkspaceEdit) throws -> WorkspaceEditSummary {
        var summary = WorkspaceEditSummary()
        for (uri, edits) in edit.changes {
            guard let path = URL(string: uri)?.path else { continue }
            summary.places += edits.count
            summary.files += 1
            if path == selectedFile {
                let updated = LSPEditApplier.apply(edits: edits, to: editorContent)
                if updated != editorContent {
                    postToEditor(.ueReplaceDocument, updated)
                    summary.activeText = updated
                }
            } else if let buffer = tabBuffers[path] {
                tabBuffers[path] = LSPEditApplier.apply(edits: edits, to: buffer)
                if let index = tabItems.firstIndex(where: { $0.filePath == path }) { tabItems[index].isDirty = true }
            } else if let original = try? String(contentsOfFile: path, encoding: .utf8) {
                try LSPEditApplier.apply(edits: edits, to: original).write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
        return summary
    }

    enum RenameFailure: LocalizedError {
        case notRenamable(String)
        var errorDescription: String? {
            switch self {
            case .notRenamable(let name): return "“\(name)” can’t be renamed here."
            }
        }
    }
}

/// The symbol Rename Symbol works on.
struct RenameTarget: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let line: Int
    let character: Int
}

/// Find References: the places, grouped by file; choosing one opens it.
struct ReferencesView: View {
    let results: ReferenceResults
    var onOpen: (_ path: String, _ line: Int) -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("References to “\(results.symbol)”", systemImage: "arrow.triangle.branch")
                    .font(.headline)
                Spacer()
                Text("^[\(results.items.count) reference](inflect: true)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(HIGMetrics.barPadding)
            Divider()
            List {
                ForEach(results.files) { file in
                    Section((file.path as NSString).lastPathComponent) {
                        ForEach(file.items) { item in
                            Button {
                                onOpen(item.location.path, item.location.line)
                                onClose()
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text("\(item.location.line + 1)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .frame(minWidth: 28, alignment: .trailing)
                                    Text(item.lineText.trimmingCharacters(in: .whitespaces))
                                        .font(.callout.monospaced())
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(height: 320)
        }
        .onExitCommand(perform: onClose)
    }
}

/// A floating text field that runs an action and stays open while it works (Rename Symbol).
struct PromptPaletteView: View {
    let systemImage: String
    let prompt: String
    var initialText = ""
    let hint: String
    var perform: (String) async throws -> Void
    var onClose: () -> Void

    @State private var text = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaletteField(prompt: prompt, systemImage: systemImage, text: $text, focused: $focused,
                         onSubmit: run, onMove: { _ in }, onEscape: onClose)
                .disabled(isWorking)
            HStack(spacing: HIGMetrics.controlSpacing) {
                if isWorking {
                    ProgressView().controlSize(.small)
                    Text("Working…")
                } else if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .lineLimit(2)
                } else {
                    Text(hint)
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, HIGMetrics.barPadding)
            .padding(.bottom, HIGMetrics.controlSpacing)
        }
        .onAppear {
            text = initialText
            focused = true
        }
    }

    private func run() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            do {
                try await perform(value)
                isWorking = false
                onClose()
            } catch {
                isWorking = false
                self.error = error.localizedDescription
            }
        }
    }
}
#endif
