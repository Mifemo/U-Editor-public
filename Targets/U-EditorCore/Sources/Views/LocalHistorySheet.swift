import SwiftUI
#if os(macOS)

/// File ▸ Local History…: the saved versions of the document (newest first) with the changes from each version to
/// the current text, and Restore.
struct LocalHistorySheet: View {
    let path: String
    let currentText: String
    var onRestore: (String) -> Void
    var onClose: () -> Void

    @State private var versions: [LocalHistory.Version] = []
    @State private var selection: LocalHistory.Version.ID?
    @State private var selectedText: String?

    private var selectedDiff: FileDiff? {
        guard let selectedText else { return nil }
        return LineDiff.fileDiff(old: selectedText, new: currentText, path: (path as NSString).lastPathComponent)
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                List(versions, selection: $selection) { version in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(version.date, format: .dateTime.day().month().year().hour().minute().second())
                        Text(version.date, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(version.id)
                }
                .listStyle(.sidebar)
                .frame(minWidth: 200, idealWidth: 230, maxWidth: 300)
                .overlay {
                    if versions.isEmpty {
                        ContentUnavailableView("No Saved Versions", systemImage: "clock.arrow.circlepath",
                                               description: Text("A version is kept every time you save this document."))
                    }
                }

                Group {
                    if let diff = selectedDiff {
                        if diff.hunks.isEmpty {
                            ContentUnavailableView("Same as Current Text", systemImage: "equal.circle")
                        } else {
                            SideBySideDiffView(fileDiff: diff)
                        }
                    } else {
                        ContentUnavailableView("Select a Version", systemImage: "clock",
                                               description: Text("The changes from that version to the current text appear here."))
                    }
                }
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Text("Left: the saved version. Right: the current text.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Restore This Version") {
                    if let selectedText { onRestore(selectedText) }
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedText == nil || selectedDiff?.hunks.isEmpty == true)
            }
            .padding(HIGMetrics.barPadding)
        }
        .frame(minWidth: 820, idealWidth: 980, minHeight: 520, idealHeight: 640)
        .onAppear {
            versions = LocalHistory.shared.versions(for: path)
            selection = versions.first?.id
        }
        .onChange(of: selection) { id in
            selectedText = id.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
    }
}
#endif
