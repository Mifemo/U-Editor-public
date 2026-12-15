import SwiftUI
#if os(macOS)
import AppKit

/// Editor ▸ AI: actions on the selection or document. Explain, Fix, Document and Summarize answer in the AI Chat;
/// Edit Selection with AI shows the proposed change as a diff before it replaces the selection.
enum EditorAIAction: String, CaseIterable {
    case editSelection, explain, fixDiagnostic, document, summarize

    var title: String {
        switch self {
        case .editSelection: return "Edit Selection with AI…"
        case .explain: return "Explain Selection"
        case .fixDiagnostic: return "Fix Problem at Caret"
        case .document: return "Add Documentation"
        case .summarize: return "Summarize Document"
        }
    }

    var systemImage: String {
        switch self {
        case .editSelection: return "wand.and.sparkles"
        case .explain: return "text.bubble"
        case .fixDiagnostic: return "wrench.and.screwdriver"
        case .document: return "text.badge.plus"
        case .summarize: return "list.bullet.rectangle"
        }
    }
}

extension MacOSEditorView {
    func performAIAction(_ action: EditorAIAction) {
        guard hasOpenDocument else { NSSound.beep(); return }
        let language = editorLanguageId
        switch action {
        case .editSelection:
            guard !selectedText.isEmpty else {
                Alerts.showError("Select the text to edit first.",
                                 message: "Edit Selection with AI rewrites the selected text by your instruction.",
                                 in: windowReference.window)
                return
            }
            showAIEditPrompt = true
        case .explain:
            askChat(AIActions.explainPrompt(code: selectionOrCaretLines(), language: language))
        case .document:
            askChat(AIActions.documentPrompt(code: selectionOrCaretLines(), language: language))
        case .fixDiagnostic:
            guard let diagnostic = diagnosticAtCursor else {
                Alerts.showError("There’s no problem on this line.",
                                 message: "Move the caret to a line with an error or warning.", in: windowReference.window)
                return
            }
            askChat(AIActions.fixPrompt(code: caretLines(radius: 8), language: language, diagnostic: diagnostic.message))
        case .summarize:
            askChat(AIActions.summarizePrompt(text: editorContent))
        }
    }

    /// Runs the instruction on the selection, then shows the result as a diff to accept or reject.
    func runAIEdit(instruction: String) async throws {
        let original = selectedText
        let result = try await AIActions.edit(code: original, language: editorLanguageId, instruction: instruction)
        let diff = LineDiff.fileDiff(old: original, new: result, path: documentTitle)
        diffReview = DiffReview(title: "Proposed Change", subtitle: instruction, diff: diff,
                                primaryTitle: "Replace Selection") {
            postToEditor(.ueInsertText, result)
        }
    }

    /// Opens the AI Chat in the inspector and sends `prompt`.
    func askChat(_ prompt: String) {
        rightPanelTab = .chat
        if !store.layoutState.rightPanelVisible { store.send(.layout(.toggleRightPanel)) }
        chatStore.send(.sendMessage(content: prompt, context: nil))
    }

    /// The selection, else the caret line with a few lines around it.
    func selectionOrCaretLines() -> String {
        selectedText.isEmpty ? caretLines(radius: 6) : selectedText
    }

    func caretLines(radius: Int) -> String {
        let lines = editorContent.components(separatedBy: "\n")
        guard !lines.isEmpty else { return "" }
        let low = max(0, cursorLine - radius)
        let high = min(lines.count - 1, cursorLine + radius)
        return low <= high ? lines[low...high].joined(separator: "\n") : ""
    }
}
#endif
