import SwiftUI
#if os(macOS)

/// File ▸ File History…: Git commits that touched the file (`git log --follow`) merged with Local History versions,
/// newest first, with the changes from the selected entry to the current text and Restore.
struct FileHistorySheet: View {
    let path: String
    let currentText: String
    var onRestore: (String) -> Void
    var onClose: () -> Void

    @State private var items: [TimelineItem] = []
    @State private var isLoading = true
    @State private var selection: TimelineItem.ID?
    @State private var selectedText: String?

    private var selectedItem: TimelineItem? { items.first { $0.id == selection } }

    private var selectedDiff: FileDiff? {
        guard let selectedText else { return nil }
        return LineDiff.fileDiff(old: selectedText, new: currentText, path: (path as NSString).lastPathComponent)
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                List(items, selection: $selection) { item in
                    row(item).tag(item.id)
                }
                .listStyle(.sidebar)
                .frame(minWidth: 240, idealWidth: 280, maxWidth: 380)
                .overlay {
                    if isLoading {
                        ProgressView()
                    } else if items.isEmpty {
                        ContentUnavailableView("No History", systemImage: "clock.arrow.circlepath",
                                               description: Text("Commits and saved versions of this file appear here."))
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
                        ContentUnavailableView("Select an Entry", systemImage: "clock",
                                               description: Text("The changes from that entry to the current text appear here."))
                    }
                }
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Text("Left: the selected entry. Right: the current text.")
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
        .frame(minWidth: 860, idealWidth: 1000, minHeight: 520, idealHeight: 640)
        .task { await load() }
        .task(id: selection) { await loadSelectedText() }
    }

    @ViewBuilder
    private func row(_ item: TimelineItem) -> some View {
        switch item.kind {
        case .commit(let commit):
            VStack(alignment: .leading, spacing: 2) {
                Label(commit.subject, systemImage: "arrow.triangle.branch").lineLimit(1)
                Text("\(commit.author) · \(commit.shortSHA) · \(GitBlame.relativeDate(commit.date))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Commit \(commit.subject) by \(commit.author), \(GitBlame.relativeDate(commit.date))")
            .help("\(commit.sha)\n\(commit.author)\n\(commit.subject)")
        case .saved(let version):
            VStack(alignment: .leading, spacing: 2) {
                Label("Saved Version", systemImage: "clock").lineLimit(1)
                Text(version.date, format: .dateTime.day().month().year().hour().minute().second())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func load() async {
        let versions = LocalHistory.shared.versions(for: path)
        let commits = await FileHistory.commits(of: path)
        items = FileHistory.timeline(commits: commits, versions: versions)
        selection = items.first?.id
        isLoading = false
    }

    private func loadSelectedText() async {
        guard let item = selectedItem else { selectedText = nil; return }
        switch item.kind {
        case .commit(let commit): selectedText = await FileHistory.contents(of: commit, file: path)
        case .saved(let version): selectedText = try? String(contentsOf: version.url, encoding: .utf8)
        }
    }
}
#endif
