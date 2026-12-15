import SwiftUI
#if os(macOS)

/// A diff shown before a change is applied (AI edits, Local History, Compare): the changes side by side, Cancel and
/// an optional primary action ("Replace Selection", "Restore").
struct DiffReview: Identifiable {
    let id = UUID()
    let title: String
    var subtitle: String? = nil
    let diff: FileDiff
    /// nil: a read-only comparison with a Done button.
    var primaryTitle: String? = nil
    var onPrimary: () -> Void = {}
}

struct DiffReviewSheet: View {
    let review: DiffReview
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.title).font(.headline)
                    if let subtitle = review.subtitle {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("^[\(review.diff.addedLineCount) line](inflect: true) added, ^[\(review.diff.removedLineCount) line](inflect: true) removed")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(HIGMetrics.barPadding)
            Divider()
            if review.diff.hunks.isEmpty {
                ContentUnavailableView("No Differences", systemImage: "equal.circle",
                                       description: Text("Both versions have the same text."))
            } else {
                SideBySideDiffView(fileDiff: review.diff)
            }
            Divider()
            HStack {
                Spacer()
                if let primary = review.primaryTitle {
                    Button("Cancel", action: onClose)
                        .keyboardShortcut(.cancelAction)
                    Button(primary) {
                        review.onPrimary()
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done", action: onClose)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(HIGMetrics.barPadding)
        }
        .frame(minWidth: 760, idealWidth: 900, minHeight: 480, idealHeight: 620)
    }
}

/// The prompt of Edit Selection with AI: a floating field that runs the request and stays open while it works.
struct AIPromptView: View {
    let title: String
    let prompt: String
    var perform: (String) async throws -> Void
    var onClose: () -> Void

    @State private var text = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaletteField(prompt: prompt, systemImage: "sparkles", text: $text, focused: $focused,
                         onSubmit: run, onMove: { _ in }, onEscape: onClose)
                .disabled(isWorking)
            HStack(spacing: HIGMetrics.controlSpacing) {
                if isWorking {
                    ProgressView().controlSize(.small)
                    Text("Working with \(AIActions.defaultProvider.shortName)…")
                } else if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .lineLimit(2)
                } else {
                    Text("\(title) · \(AIActions.defaultProvider.shortName) · Return to run")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, HIGMetrics.barPadding)
            .padding(.bottom, HIGMetrics.controlSpacing)
        }
        .onAppear { focused = true }
    }

    private func run() {
        let instruction = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty, !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            do {
                try await perform(instruction)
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
