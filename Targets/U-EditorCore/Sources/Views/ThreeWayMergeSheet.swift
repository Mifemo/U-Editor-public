import SwiftUI
#if os(macOS)

/// Git ▸ Resolve Conflicts…: ours, theirs and the result side by side for one conflict at a time, with the choice
/// per conflict. Apply replaces the document with the merged text.
struct ThreeWayMergeSheet: View {
    @State private var merge: ThreeWayMerge
    @State private var current = 0
    var onApply: (String) -> Void
    var onClose: () -> Void

    init(merge: ThreeWayMerge, onApply: @escaping (String) -> Void, onClose: @escaping () -> Void) {
        _merge = State(initialValue: merge)
        self.onApply = onApply
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Previous Conflict", systemImage: "chevron.up") { current = max(0, current - 1) }
                    .labelStyle(.iconOnly)
                    .disabled(current == 0)
                Button("Next Conflict", systemImage: "chevron.down") { current = min(merge.conflictCount - 1, current + 1) }
                    .labelStyle(.iconOnly)
                    .disabled(current >= merge.conflictCount - 1)
            }
            .padding(HIGMetrics.barPadding)
            Divider()
            if let conflict = merge.conflict(current) {
                HStack(spacing: 0) {
                    pane("Ours", systemImage: "arrow.down.left.circle", lines: conflict.ours)
                    Divider()
                    if let base = conflict.base {
                        pane("Base", systemImage: "circle.dashed", lines: base)
                        Divider()
                    }
                    pane("Theirs", systemImage: "arrow.up.right.circle", lines: conflict.theirs)
                }
                Divider()
                pane("Result", systemImage: "checkmark.circle", lines: previewLines(conflict), unresolved: conflict.choice == .unresolved)
                    .frame(height: 160)
            } else {
                ContentUnavailableView("No Conflicts", systemImage: "checkmark.circle")
            }
            Divider()
            HStack {
                Button("Accept Ours") { merge.resolve(current, .ours) }
                Button("Accept Theirs") { merge.resolve(current, .theirs) }
                Button("Accept Both") { merge.resolve(current, .both) }
                Menu("More") {
                    Button("Accept Theirs Then Ours") { merge.resolve(current, .bothReversed) }
                    Button("Accept Base") { merge.resolve(current, .base) }
                        .disabled(merge.conflict(current)?.base == nil)
                    Divider()
                    Button("Accept Ours for All Unresolved") { merge.resolveAll(.ours) }
                    Button("Accept Theirs for All Unresolved") { merge.resolveAll(.theirs) }
                }
                .fixedSize()
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Apply Result") {
                    onApply(merge.result)
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!merge.isFullyResolved)
                .help(merge.isFullyResolved ? "Replace the document with the merged text" : "Resolve every conflict first")
            }
            .padding(HIGMetrics.barPadding)
        }
        .frame(minWidth: 760, idealWidth: 940, minHeight: 480, idealHeight: 600)
    }

    private var title: String {
        let state = merge.isFullyResolved ? "All resolved" : "\(merge.unresolvedCount) unresolved"
        return "Conflict \(min(current + 1, max(merge.conflictCount, 1))) of \(merge.conflictCount) · \(state)"
    }

    private func previewLines(_ conflict: ThreeWayMerge.Conflict) -> [String] {
        conflict.choice == .unresolved ? ["Choose a side with the buttons below."] : conflict.resolvedLines
    }

    private func pane(_ name: String, systemImage: String, lines: [String], unresolved: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(name, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .padding(HIGMetrics.barPadding)
            ScrollView([.horizontal, .vertical]) {
                Text(lines.isEmpty ? "(no lines)" : lines.joined(separator: "\n"))
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(unresolved || lines.isEmpty ? .secondary : .primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, HIGMetrics.barPadding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
    }
}
#endif
