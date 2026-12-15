import SwiftUI
#if os(macOS)
import AppKit
import Quartz
import PDFKit

/// Files shown with Quick Look instead of the text editor: images, PDF, Office and iWork documents, media.
enum FileViewer {
    static let viewerExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "tif", "tiff", "bmp", "heic", "heif", "webp", "ico", "icns", "psd", "raw",
        "pdf", "doc", "docx", "rtf", "rtfd", "odt", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx",
        "mp3", "m4a", "wav", "aiff", "aac", "flac", "mp4", "mov", "m4v", "avi", "zip", "dmg", "ttf", "otf", "woff", "woff2",
        "sqlite", "sqlite3", "db3", "parquet"
    ]
    /// Viewer files shown as a table (SQLite via `sqlite3`, Parquet via `duckdb`) instead of with Quick Look.
    static let tableExtensions: Set<String> = ["sqlite", "sqlite3", "db3", "parquet"]
    /// Viewer files that can be turned into an editable Markdown document.
    static let convertibleExtensions: Set<String> = ["docx", "rtf", "pages"]
    /// Viewer files whose source can also be edited as text.
    static let textSourceExtensions: Set<String> = ["rtf"]

    static func isViewerFile(_ path: String) -> Bool {
        viewerExtensions.contains((path as NSString).pathExtension.lowercased())
    }
}

/// A Quick Look preview of a file with "Edit as Markdown" / "Open as Text" where they apply.
struct FileViewerView: View {
    let path: String
    var onEditAsMarkdown: () -> Void
    var onOpenAsText: () -> Void

    private var fileExtension: String { (path as NSString).pathExtension.lowercased() }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: FileIcons.symbol(forFileNamed: (path as NSString).lastPathComponent))
                    .foregroundColor(.secondary)
                Text(details)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if FileViewer.convertibleExtensions.contains(fileExtension) {
                    Button("Edit as Markdown", action: onEditAsMarkdown)
                        .controlSize(.small)
                }
                if FileViewer.textSourceExtensions.contains(fileExtension) {
                    Button("Open as Text", action: onOpenAsText)
                        .controlSize(.small)
                }
                Button("Open in Default App") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color(nsColor: .controlBackgroundColor))
            Divider()
            if fileExtension == "pdf" {
                PDFViewerPane(url: URL(fileURLWithPath: path))
            } else if FileViewer.tableExtensions.contains(fileExtension) {
                TableFileView(path: path)
            } else {
                QuickLookView(url: URL(fileURLWithPath: path))
            }
        }
    }

    private var details: String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        var parts = [ByteCountFormatter.string(fromByteCount: size, countStyle: .file)]
        if !FileViewer.tableExtensions.contains(fileExtension), let image = NSImage(contentsOfFile: path), let rep = image.representations.first, rep.pixelsWide > 0 {
            parts.append("\(rep.pixelsWide) × \(rep.pixelsHigh) px")
        }
        return parts.joined(separator: " · ")
    }
}

/// `QLPreviewView` in SwiftUI.
struct QuickLookView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? NSURL) as URL? != url {
            view.previewItem = url as NSURL
        }
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        view.close()
    }
}

/// `PDFView` in SwiftUI — supports text selection and copy (Cmd+C).
struct PDFDocumentView: NSViewRepresentable {
    let url: URL
    var controller: PDFController?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        controller?.pdfView = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}
#endif
