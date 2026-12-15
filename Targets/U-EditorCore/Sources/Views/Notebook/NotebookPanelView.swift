import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Bottom panel ▸ Notebook: the cells of the active `# %%` script, R Markdown / Quarto document or Jupyter file, each
/// with a Run button and its output underneath. `.ipynb` cells are editable here and saved into the file.
struct NotebookPanelView: View {
    @ObservedObject var model: NotebookModel
    /// Moves the editor cursor to a 0-based line of a text notebook.
    var onGoToLine: (Int) -> Void
    /// Knit / Render.
    var onRender: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.format != nil { header; Divider() }
            if let failure = model.failure {
                HStack(alignment: .firstTextBaseline, spacing: HIGMetrics.controlSpacing) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).accessibilityHidden(true)
                    Text(failure).font(.callout).textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(HIGMetrics.controlSpacing)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Error: \(failure)")
                Divider()
            }
            content
        }
    }

    // MARK: Header

    private var title: String {
        switch model.format {
        case .ipynb: return "Jupyter Notebook"
        case .rmarkdown: return "R Markdown"
        case .quarto: return "Quarto"
        case .percent: return "Cell Script"
        case nil: return "Notebook"
        }
    }

    private var header: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Text(title).font(.headline)
            Text("\(model.cellCount) cells").font(.caption).foregroundStyle(.secondary)
            if model.isRendering || !model.running.isEmpty { ProgressView().controlSize(.small) }
            if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Spacer()
            if model.format == .ipynb {
                Menu {
                    Button("Code Cell") { model.addCell(kind: .code, after: nil) }
                    Button("Markdown Cell") { model.addCell(kind: .markdown, after: nil) }
                } label: {
                    Label("Add Cell", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            if model.format == .rmarkdown || model.format == .quarto {
                let verb = model.format == .rmarkdown ? "Knit" : "Render"
                Button(action: onRender) { Label(verb, systemImage: "doc.richtext") }
                    .disabled(model.isRendering)
                    .help("\(verb) the document and open the result")
            }
            IconButton("Clear Outputs", systemImage: "eraser") { model.clearOutputs() }
            Button { model.run(.all) } label: { Label("Run All", systemImage: "play.fill") }
                .disabled(!model.running.isEmpty)
                .help("Run all cells")
        }
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, HIGMetrics.controlSpacing)
    }

    // MARK: Cells

    @ViewBuilder private var content: some View {
        if model.format == nil {
            ContentUnavailableView("No Notebook", systemImage: "text.book.closed",
                                   description: Text("Open a .ipynb, .Rmd or .qmd file, or add # %% markers to a Python, R or Julia script."))
        } else if let document = model.ipynb {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: HIGMetrics.barPadding) {
                    ForEach(Array(document.cells.enumerated()), id: \.element.id) { index, cell in
                        ipynbCell(cell, index: index)
                    }
                }
                .padding(HIGMetrics.barPadding)
            }
        } else if model.failure == nil {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: HIGMetrics.barPadding) {
                    ForEach(model.cells) { textCell($0) }
                }
                .padding(HIGMetrics.barPadding)
            }
        } else {
            Spacer()
        }
    }

    private func textCell(_ cell: NotebookCell) -> some View {
        VStack(alignment: .leading, spacing: HIGMetrics.tightSpacing) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Text(cellTitle(cell)).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if cell.kind == .code, NotebookRunner.isSupported(languageId: cell.languageId) {
                    runButton(index: cell.index)
                }
                IconButton("Go to Cell", systemImage: "arrow.right.circle") { onGoToLine(cell.startLine) }
            }
            if cell.kind == .markdown {
                Text(cell.source).font(.body).foregroundStyle(.secondary).lineLimit(6).textSelection(.enabled)
            } else {
                Text(cell.source.isEmpty ? " " : cell.source)
                    .font(.system(.callout, design: .monospaced))
                    .lineLimit(12)
                    .textSelection(.enabled)
                    .padding(HIGMetrics.controlSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 6))
            }
            ForEach(Array((model.outputs[cell.index] ?? []).enumerated()), id: \.offset) { _, output in
                outputView(output)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func cellTitle(_ cell: NotebookCell) -> String {
        var parts = ["Cell \(cell.index + 1)"]
        switch cell.kind {
        case .markdown: parts.append("Markdown")
        case .raw: parts.append("Raw")
        case .code: if let language = cell.languageId { parts.append(language.capitalized) }
        }
        if !cell.title.isEmpty { parts.append(cell.title) }
        return parts.joined(separator: " · ")
    }

    private func ipynbCell(_ cell: IpynbCell, index: Int) -> some View {
        VStack(alignment: .leading, spacing: HIGMetrics.tightSpacing) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                Text(cell.kind == .code ? "In [\(cell.executionCount.map(String.init) ?? " ")]" :
                        (cell.kind == .markdown ? "Markdown" : "Raw"))
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                if cell.kind == .code { runButton(index: index) }
                Menu {
                    Button("Run Cells Through Here") { model.run(.through(index)) }
                        .disabled(cell.kind != .code)
                    Divider()
                    Button("Insert Code Cell Below") { model.addCell(kind: .code, after: index) }
                    Button("Insert Markdown Cell Below") { model.addCell(kind: .markdown, after: index) }
                    Divider()
                    Button("Move Up") { model.moveCell(index, by: -1) }
                    Button("Move Down") { model.moveCell(index, by: 1) }
                    Divider()
                    if cell.kind == .code {
                        Button("Convert to Markdown") { model.setKind(index, .markdown) }
                    } else {
                        Button("Convert to Code") { model.setKind(index, .code) }
                    }
                    Button("Delete Cell", role: .destructive) { model.deleteCell(index) }
                } label: {
                    Label("Cell Actions", systemImage: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .labelStyle(.iconOnly)
                .fixedSize()
            }
            TextEditor(text: Binding(
                get: { model.ipynb?.cells.indices.contains(index) == true ? model.ipynb?.cells[index].source ?? "" : "" },
                set: { model.setSource(index, $0) }))
                .font(cell.kind == .code ? Font.system(.callout, design: .monospaced) : Font.body)
                .scrollContentBackground(.hidden)
                .padding(HIGMetrics.tightSpacing)
                .frame(minHeight: 44, maxHeight: 240)
                .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel("Cell \(index + 1) source")
            ForEach(Array(cell.outputs.enumerated()), id: \.offset) { _, output in
                outputView(output)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func runButton(index: Int) -> some View {
        Group {
            if model.running.contains(index) {
                ProgressView().controlSize(.small).accessibilityLabel("Running")
            } else {
                IconButton("Run Cell", systemImage: "play.fill") { model.run(.cell(index)) }
            }
        }
    }

    @ViewBuilder private func outputView(_ output: NotebookOutput) -> some View {
        VStack(alignment: .leading, spacing: HIGMetrics.tightSpacing) {
            if !output.text.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: HIGMetrics.tightSpacing) {
                    if output.kind == .error {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                            .accessibilityLabel("Error")
                    }
                    Text(output.text)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            if let encoded = output.pngBase64, let data = Data(base64Encoded: encoded), let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 520, alignment: .leading)
                    .accessibilityLabel("Image output")
            }
        }
        .padding(.leading, HIGMetrics.barPadding)
    }
}
#endif
