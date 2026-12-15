import SwiftUI
#if os(macOS)
import AppKit
import Translation

/// macOS services on the document: Translate Selection, Share, Transcribe Audio File and Handoff.
extension MacOSEditorView {
    /// The AI prompt, diff review, Local History, references, rename, transcription progress, translation and Handoff.
    func withServiceSheets<Content: View>(_ content: Content) -> some View {
        content
        .floatingPalette(isPresented: $showAIEditPrompt) {
            AIPromptView(title: "Edit Selection", prompt: "Describe the change",
                         perform: { instruction in try await runAIEdit(instruction: instruction) },
                         onClose: { showAIEditPrompt = false })
        }
        .sheet(item: $editingBreakpoint) { target in
            BreakpointEditorSheet(target: target, onSave: { saveBreakpointOptions(target, $0) },
                                  onClose: { editingBreakpoint = nil })
        }
        .sheet(item: $diffReview) { review in
            DiffReviewSheet(review: review) { diffReview = nil }
        }
        .sheet(isPresented: Binding(get: { localHistoryPath != nil }, set: { if !$0 { localHistoryPath = nil } })) {
            if let path = localHistoryPath {
                LocalHistorySheet(path: path, currentText: editorContent,
                                  onRestore: { postToEditor(.ueReplaceDocument, $0) },
                                  onClose: { localHistoryPath = nil })
            }
        }
        .sheet(isPresented: Binding(get: { fileHistoryPath != nil }, set: { if !$0 { fileHistoryPath = nil } })) {
            if let path = fileHistoryPath {
                FileHistorySheet(path: path, currentText: editorContent,
                                 onRestore: { postToEditor(.ueReplaceDocument, $0) },
                                 onClose: { fileHistoryPath = nil })
            }
        }
        .sheet(isPresented: Binding(get: { threeWayMerge != nil }, set: { if !$0 { threeWayMerge = nil } })) {
            if let merge = threeWayMerge {
                ThreeWayMergeSheet(merge: merge, onApply: { postToEditor(.ueReplaceDocument, $0) },
                                   onClose: { threeWayMerge = nil })
            }
        }
        .floatingPalette(isPresented: Binding(get: { referenceResults != nil }, set: { if !$0 { referenceResults = nil } }),
                         width: 640) {
            if let results = referenceResults {
                ReferencesView(results: results, onOpen: { path, line in openFile(path, atLine: line) },
                               onClose: { referenceResults = nil })
            }
        }
        .floatingPalette(isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            if let target = renameTarget {
                PromptPaletteView(systemImage: "pencil", prompt: "New name", initialText: target.name,
                                  hint: "Rename “\(target.name)” everywhere · Return to rename",
                                  perform: { try await performRename(target, to: $0) },
                                  onClose: { renameTarget = nil })
            }
        }
        .floatingPalette(isPresented: $isTranscribing, width: 360) {
            TranscriptionProgressView { transcriptionTask?.cancel() }
        }
        .translationPresentation(isPresented: $showTranslation, text: translationText) { translated in
            postToEditor(.ueInsertText, translated)
        }
        // Handoff: another Mac signed in to the same account can continue with this document.
        .userActivity(HandoffActivity.editing, isActive: selectedFile.map { !Self.isUntitled($0) } ?? false) { activity in
            guard let selectedFile else { return }
            activity.title = (selectedFile as NSString).lastPathComponent
            activity.userInfo = [HandoffActivity.pathKey: selectedFile]
            activity.requiredUserInfoKeys = [HandoffActivity.pathKey]
            activity.isEligibleForHandoff = true
        }
    }

    /// Edit ▸ Translate Selection…: the system translation popover; "Replace with Translation" replaces the selection.
    func translateSelection() {
        let text = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            Alerts.showError("Select the text to translate first.", in: windowReference.window)
            return
        }
        translationText = selectedText
        showTranslation = true
    }

    /// File ▸ Share…: the system share picker with the saved file, or the text of an untitled document.
    func shareDocument() {
        guard hasOpenDocument, let view = windowReference.window?.contentView else { NSSound.beep(); return }
        let item: Any
        if let selectedFile, FileManager.default.fileExists(atPath: selectedFile) {
            item = URL(fileURLWithPath: selectedFile)
        } else {
            item = editorContent
        }
        let picker = NSSharingServicePicker(items: [item])
        // Anchored at the trailing end of the toolbar area, where a Share button would be.
        let anchor = NSRect(x: view.bounds.maxX - 60, y: view.bounds.maxY - 8, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }

    /// Edit ▸ Transcribe Audio File…: chooses a recording and inserts its transcript at the caret.
    func transcribeAudioFile() {
        guard hasOpenDocument, !isTranscribing else { NSSound.beep(); return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = AudioTranscriber.contentTypes
        panel.allowsMultipleSelection = false
        panel.message = "Choose a recording to transcribe into the document."
        panel.prompt = "Transcribe"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isTranscribing = true
        transcriptionTask = Task { @MainActor in
            defer { isTranscribing = false; transcriptionTask = nil }
            do {
                let transcript = try await AudioTranscriber.transcribe(url)
                guard !Task.isCancelled else { return }
                if transcript.isEmpty {
                    Alerts.showError("No speech was recognized.", message: url.lastPathComponent, in: windowReference.window)
                } else {
                    postToEditor(.ueInsertText, transcript)
                }
            } catch is CancellationError {
            } catch {
                Alerts.showError("The recording couldn’t be transcribed.", message: error.localizedDescription,
                                 in: windowReference.window)
            }
        }
    }
}

/// Shown while a recording is transcribed: progress and Cancel (HIG Progress indicators).
struct TranscriptionProgressView: View {
    var onCancel: () -> Void

    var body: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            ProgressView().controlSize(.small)
            Text("Transcribing…")
            Spacer()
            Button("Cancel", action: onCancel)
                .keyboardShortcut(.cancelAction)
        }
        .padding(HIGMetrics.barPadding)
    }
}
#endif
