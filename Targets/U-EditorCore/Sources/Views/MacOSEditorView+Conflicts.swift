import SwiftUI
#if os(macOS)
import AppKit

/// The merge-conflict bar above the editor: shown while the document has `<<<<<<<` blocks; resolves the block at the
/// caret (or the next one).
extension MacOSEditorView {
    var mergeConflictBlocks: [MergeConflicts.Block] {
        guard hasOpenDocument, !isViewerDocument, MergeConflicts.hasMarkers(editorContent) else { return [] }
        return MergeConflicts.blocks(in: editorContent)
    }

    /// The UTF-16 offset of the caret in `editorContent`.
    var caretOffset: Int {
        var line = 0
        var offset = 0
        for unit in editorContent.utf16 {
            if line == cursor.line { break }
            offset += 1
            if unit == 10 { line += 1 }
        }
        return offset + cursor.column
    }

    func resolveConflict(_ resolution: MergeConflicts.Resolution) {
        let blocks = mergeConflictBlocks
        guard let block = MergeConflicts.block(near: caretOffset, in: blocks) else { return }
        postToEditor(.ueReplaceDocument, MergeConflicts.resolve(block, resolution, in: editorContent))
        let caret = block.range.location
        DispatchQueue.main.async { postToEditor(.ueSelectRange, NSRange(location: caret, length: 0)) }
    }

    func showConflict(next: Bool) {
        let blocks = mergeConflictBlocks
        guard !blocks.isEmpty else { return }
        let caret = caretOffset
        let target = next
            ? blocks.first { $0.range.location > caret } ?? blocks.first!
            : blocks.last { NSMaxRange($0.range) <= caret && !NSLocationInRange(caret, $0.range) } ?? blocks.last!
        postToEditor(.ueSelectRange, NSRange(location: target.range.location, length: 0))
    }
}

/// "Merge conflict 1 of 3 · ‹ › · Accept Current · Accept Incoming · Accept Both" (HIG: a bar in the content area,
/// like Xcode's issue bars; the actions are buttons, not hidden gestures).
struct MergeConflictBar: View {
    let blocks: [MergeConflicts.Block]
    let caret: Int
    var onResolve: (MergeConflicts.Resolution) -> Void
    var onNavigate: (_ next: Bool) -> Void

    private var current: MergeConflicts.Block? { MergeConflicts.block(near: caret, in: blocks) }
    private var index: Int { current.flatMap { block in blocks.firstIndex(of: block) }.map { $0 + 1 } ?? 1 }

    var body: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Image(systemName: "arrow.triangle.merge")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Merge conflict \(index) of \(blocks.count)")
                .monospacedDigit()
            ControlGroup {
                Button { onNavigate(false) } label: { Label("Previous Conflict", systemImage: "chevron.up") }
                Button { onNavigate(true) } label: { Label("Next Conflict", systemImage: "chevron.down") }
            }
            .controlGroupStyle(.navigation)
            .labelStyle(.iconOnly)
            .fixedSize()
            Spacer(minLength: HIGMetrics.controlSpacing)
            Button("Accept Current") { onResolve(.current) }
                .help(current.map { "Keep “\($0.currentLabel.isEmpty ? "current" : $0.currentLabel)”" } ?? "")
            Button("Accept Incoming") { onResolve(.incoming) }
                .help(current.map { "Keep “\($0.incomingLabel.isEmpty ? "incoming" : $0.incomingLabel)”" } ?? "")
            Button("Accept Both") { onResolve(.both) }
        }
        .controlSize(.small)
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Merge Conflicts")
    }
}
#endif
