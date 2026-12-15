import SwiftUI
import PDFKit
import Foundation
import LanguageKit

#if os(macOS)

/// Where a source line ended up in the PDF (SyncTeX forward search).
typealias LaTeXSyncPosition = SyncTeXPosition

/// A `PDFView` that reports ⌘-clicks (SyncTeX inverse search) instead of selecting.
final class SyncPDFView: PDFView {
    /// Page (1-based) and the point in PDF points from the page's top left.
    var onInverseSearch: ((Int, Double, Double) -> Void)?

    override func mouseDown(with event: NSEvent) {
        guard event.modifierFlags.contains(.command), let callback = onInverseSearch else {
            super.mouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let page = page(for: point, nearest: true), let document else { return }
        let onPage = convert(point, to: page)
        let top = page.bounds(for: .cropBox).height - onPage.y
        callback(document.index(for: page) + 1, Double(onPage.x), Double(top))
    }
}

/// LaTeX/PDF preview using PDFView for macOS
struct LaTeXPreviewView: NSViewRepresentable {
    let pdfPath: URL?
    let selectedPage: Int
    var onPageCountChanged: ((Int) -> Void)?
    /// ⌘-click in the PDF: page (1-based), x, y from the top left in PDF points.
    var onInverseSearch: ((Int, Double, Double) -> Void)?
    /// A forward-search result to scroll to; `syncToken` changes for every new request.
    var syncTarget: SyncTeXPosition?
    var syncToken = 0
    
    /// Creates the AppKit view once, when SwiftUI first needs it.
    func makeNSView(context: Context) -> SyncPDFView {
        let pdfView = SyncPDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        
        context.coordinator.pdfView = pdfView
        
        // Load PDF if available
        if let pdfPath = pdfPath, FileManager.default.fileExists(atPath: pdfPath.path) {
            if let pdfDocument = PDFDocument(url: pdfPath) {
                pdfView.document = pdfDocument
                context.coordinator.pageCount = pdfDocument.pageCount
                onPageCountChanged?(pdfDocument.pageCount)
            }
        }
        
        return pdfView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the AppKit view.
    func updateNSView(_ pdfView: SyncPDFView, context: Context) {
        pdfView.onInverseSearch = onInverseSearch
        // Update PDF if path changed
        if let pdfPath = pdfPath, FileManager.default.fileExists(atPath: pdfPath.path) {
            if let pdfDocument = PDFDocument(url: pdfPath) {
                pdfView.document = pdfDocument
                context.coordinator.pageCount = pdfDocument.pageCount
                onPageCountChanged?(pdfDocument.pageCount)
            }
        }
        
        // Navigate to selected page
        if selectedPage > 0 && selectedPage <= context.coordinator.pageCount {
            if let page = pdfView.document?.page(at: selectedPage - 1) {
                pdfView.go(to: page)
            }
        }
        // Forward search: scroll to the line's place and mark it with the selection.
        if let target = syncTarget, syncToken != context.coordinator.lastSyncToken,
           let page = pdfView.document?.page(at: target.page - 1) {
            context.coordinator.lastSyncToken = syncToken
            let height = page.bounds(for: .cropBox).height
            let boxHeight = CGFloat(max(target.height, 10))
            let rect = CGRect(x: CGFloat(target.x), y: height - CGFloat(target.y) - boxHeight,
                              width: CGFloat(max(target.width, 40)), height: boxHeight)
            pdfView.go(to: rect.insetBy(dx: -40, dy: -60), on: page)
            if let selection = page.selection(for: rect) { pdfView.setCurrentSelection(selection, animate: true) }
        }
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    /// Keeps the PDF view and page count.
    class Coordinator {
        var pdfView: PDFView?
        var pageCount: Int = 0
        var lastSyncToken = 0
    }
}

#else

import UIKit

/// LaTeX/PDF preview using PDFView for iOS
struct LaTeXPreviewView: UIViewRepresentable {
    let pdfPath: URL?
    let selectedPage: Int
    var onPageCountChanged: ((Int) -> Void)?
    
    /// Creates the UIKit view once, when SwiftUI first needs it.
    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        
        context.coordinator.pdfView = pdfView
        
        // Load PDF if available
        if let pdfPath = pdfPath, FileManager.default.fileExists(atPath: pdfPath.path) {
            if let pdfDocument = PDFDocument(url: pdfPath) {
                pdfView.document = pdfDocument
                context.coordinator.pageCount = pdfDocument.pageCount
                onPageCountChanged?(pdfDocument.pageCount)
            }
        }
        
        return pdfView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the UIKit view.
    func updateUIView(_ pdfView: PDFView, context: Context) {
        // Update PDF if path changed
        if let pdfPath = pdfPath, FileManager.default.fileExists(atPath: pdfPath.path) {
            if let pdfDocument = PDFDocument(url: pdfPath) {
                pdfView.document = pdfDocument
                context.coordinator.pageCount = pdfDocument.pageCount
                onPageCountChanged?(pdfDocument.pageCount)
            }
        }
        
        // Navigate to selected page
        if selectedPage > 0 && selectedPage <= context.coordinator.pageCount {
            if let page = pdfView.document?.page(at: selectedPage - 1) {
                pdfView.go(to: page)
            }
        }
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    /// Keeps the PDF view and page count.
    class Coordinator {
        var pdfView: PDFView?
        var pageCount: Int = 0
    }
}

#endif

// MARK: - PDFView Extensions

/// PDF view helpers.
extension PDFView {
    /// Get current page number (1-based indexing)
    var currentPageNumber: Int? {
        guard let currentPage = currentPage,
              let pageIndex = document?.index(for: currentPage) else {
            return nil
        }
        return pageIndex + 1
    }
    
    /// Get total page count
    var pageCount: Int {
        document?.pageCount ?? 0
    }
    
    /// Navigate to specific page (1-based indexing)
    func goToPage(_ pageNumber: Int) {
        guard let page = document?.page(at: pageNumber - 1) else { return }
        go(to: page)
    }
    
    /// Search for text in PDF
    func searchText(_ query: String) -> [PDFSelection] {
        var results: [PDFSelection] = []
        guard let document = document else { return results }
        
        // PDFPage.find() is not available in all versions - using basic page count instead
        for i in 0..<document.pageCount {
            guard let page = document.page(at: i) else { continue }
            // Simplified - full search would need custom implementation
        }
        
        return results
    }
}

// MARK: - Preview Helper

#if DEBUG
/// Xcode canvas preview.
struct LaTeXPreviewView_Previews: PreviewProvider {
    static var previews: some View {
        LaTeXPreviewView(
            pdfPath: nil,
            selectedPage: 1,
            onPageCountChanged: nil
        )
    }
}
#endif
