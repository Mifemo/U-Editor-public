import SwiftUI
#if os(macOS)
import AppKit
import PDFKit
import UniformTypeIdentifiers

/// Drives the `PDFView` of a PDF tab: annotations (highlight, underline, note), text extraction, saving.
@MainActor
final class PDFController: ObservableObject {
    weak var pdfView: PDFView?
    @Published var hasSelection = false
    @Published var hasChanges = false
    @Published var status = ""

    var document: PDFDocument? { pdfView?.document }

    func refreshSelection() {
        hasSelection = !(pdfView?.currentSelection?.string ?? "").isEmpty
    }

    /// Highlights or underlines the selected text, one annotation per selected line.
    func markup(_ type: PDFAnnotationSubtype) {
        guard let selection = pdfView?.currentSelection else { return }
        var added = 0
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard !bounds.isEmpty else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
                annotation.color = type == .highlight ? NSColor.systemYellow.withAlphaComponent(0.5) : NSColor.systemRed
                annotation.quadrilateralPoints = [
                    NSValue(point: NSPoint(x: 0, y: bounds.height)), NSValue(point: NSPoint(x: bounds.width, y: bounds.height)),
                    NSValue(point: NSPoint(x: 0, y: 0)), NSValue(point: NSPoint(x: bounds.width, y: 0))
                ]
                page.addAnnotation(annotation)
                added += 1
            }
        }
        if added > 0 { hasChanges = true; status = "" }
    }

    /// Adds a sticky note on the selection (or the middle of the current page); asks for the text.
    func addNote() {
        guard let view = pdfView, let page = view.currentPage else { return }
        let alert = NSAlert()
        alert.messageText = "Add Note"
        alert.informativeText = "The note is stored in the PDF."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return }
        var anchor = CGPoint(x: page.bounds(for: .mediaBox).midX, y: page.bounds(for: .mediaBox).midY)
        if let selection = view.currentSelection, let selectionPage = selection.pages.first {
            let box = selection.bounds(for: selectionPage)
            if selectionPage === page { anchor = CGPoint(x: box.minX, y: box.maxY) }
        }
        let note = PDFAnnotation(bounds: CGRect(x: anchor.x, y: anchor.y, width: 24, height: 24), forType: .text, withProperties: nil)
        note.contents = field.stringValue
        page.addAnnotation(note)
        hasChanges = true
    }

    /// Writes the annotations into the PDF file.
    func save() {
        guard let document, let url = document.documentURL else { return }
        if document.write(to: url) {
            hasChanges = false
            status = "Saved"
        } else {
            status = "Could not save \(url.lastPathComponent)"
        }
    }

    func copyText(allPages: Bool) {
        let text = allPages ? document?.string : pdfView?.currentPage?.string
        guard let text, !text.isEmpty else {
            status = "No text found (scanned PDF?)"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status = "Copied \(text.count) characters"
    }

    /// Saves the text of all pages as a .txt file next to a chosen location.
    func saveTextAs() {
        guard let document, let text = document.string, !text.isEmpty else {
            status = "No text found (scanned PDF?)"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let base = document.documentURL?.deletingPathExtension().lastPathComponent ?? "PDF"
        panel.nameFieldStringValue = base + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            status = "Saved \(url.lastPathComponent)"
        } catch {
            status = "Could not save text: \(error.localizedDescription)"
        }
    }
}

/// A PDF tab: toolbar for annotating and extracting text above the `PDFView`.
struct PDFViewerPane: View {
    let url: URL
    @StateObject private var controller = PDFController()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { controller.markup(.highlight) } label: { Label("Highlight", systemImage: "highlighter") }
                    .help("Highlight the selected text")
                    .disabled(!controller.hasSelection)
                Button { controller.markup(.underline) } label: { Label("Underline", systemImage: "underline") }
                    .help("Underline the selected text")
                    .disabled(!controller.hasSelection)
                Button { controller.addNote() } label: { Label("Note", systemImage: "note.text.badge.plus") }
                    .help("Add a note to the PDF")
                Menu {
                    Button("Copy Text of This Page") { controller.copyText(allPages: false) }
                    Button("Copy Text of All Pages") { controller.copyText(allPages: true) }
                    Button("Save Text as…") { controller.saveTextAs() }
                } label: { Label("Extract Text", systemImage: "text.viewfinder") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                Spacer()
                if !controller.status.isEmpty {
                    Text(controller.status).font(.caption).foregroundColor(.secondary)
                }
                // No ⌥⌘S here: the File menu's Save All already owns it (AppShortcuts.saveAll), and the menu wins.
                Button("Save Annotations") { controller.save() }
                    .disabled(!controller.hasChanges)
            }
            .controlSize(.small)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            PDFDocumentView(url: url, controller: controller)
        }
        .onReceive(NotificationCenter.default.publisher(for: .PDFViewSelectionChanged)) { _ in
            controller.refreshSelection()
        }
    }
}
#endif
