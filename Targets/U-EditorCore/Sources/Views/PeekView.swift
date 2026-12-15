import SwiftUI
#if os(macOS)
import AppKit

/// Peek Definition and Peek References: the places the language server found, with the code around the selected one.
/// Return opens the place in the editor, Escape closes the panel.
struct PeekView: View {
    let results: PeekResults
    var onOpen: (_ path: String, _ line: Int) -> Void
    var onClose: () -> Void

    @State private var selection: PeekResults.Item.ID?

    private var selectedItem: PeekResults.Item? {
        results.items.first { $0.id == selection } ?? results.items.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(results.title, systemImage: "eye")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text("^[\(results.items.count) place](inflect: true)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(HIGMetrics.barPadding)
            Divider()
            HStack(spacing: 0) {
                if results.items.count > 1 {
                    placeList
                        .frame(width: 210)
                    Divider()
                }
                snippetPane
            }
            .frame(height: 280)
            Divider()
            HStack {
                Text("Return opens the place. Escape closes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open") { open() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedItem == nil)
            }
            .padding(HIGMetrics.barPadding)
        }
        .onAppear { selection = results.items.first?.id }
        .onExitCommand(perform: onClose)
    }

    private var placeList: some View {
        List(results.items, selection: $selection) { item in
            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .lineLimit(1)
                Text("Line \(item.location.line + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        .listStyle(.inset)
    }

    @ViewBuilder private var snippetPane: some View {
        if let item = selectedItem {
            let snippet = item.snippet
            VStack(alignment: .leading, spacing: 0) {
                Text("\(item.location.path):\(item.location.line + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, HIGMetrics.barPadding)
                    .padding(.vertical, HIGMetrics.tightSpacing)
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(snippet.lines) { line in
                            HStack(alignment: .firstTextBaseline, spacing: HIGMetrics.controlSpacing) {
                                Text("\(line.number + 1)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 32, alignment: .trailing)
                                Text(line.text.isEmpty ? " " : line.text)
                                    .font(.callout.monospaced())
                                    .fixedSize()
                            }
                            .padding(.horizontal, HIGMetrics.controlSpacing)
                            .padding(.vertical, 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(line.number == snippet.focusLine ? AnyShapeStyle(.selection) : AnyShapeStyle(Color.clear),
                                        in: Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Code of \(item.fileName), line \(item.location.line + 1)")
        } else {
            ContentUnavailableView("No Preview", systemImage: "doc")
        }
    }

    private func open() {
        guard let item = selectedItem else { return }
        onOpen(item.location.path, item.location.line)
        onClose()
    }
}
#endif
