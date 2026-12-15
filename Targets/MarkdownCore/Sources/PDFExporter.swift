#if canImport(AppKit) && canImport(WebKit)
// These frameworks are main-actor-isolated but not yet fully concurrency-annotated;
// the WKNavigationDelegate callbacks below already run on the main thread. A
// @preconcurrency import keeps their isolation from being reported as Swift 6
// errors here without restructuring the (correct) main-thread call sites.
@preconcurrency import AppKit
@preconcurrency import WebKit

/// Exports Markdown content to PDF using WebKit rendering.
///
/// This exporter renders Markdown to HTML, loads it in a WKWebView,
/// and uses the system print infrastructure to produce a PDF.
/// Requires macOS 12.0 (Monterey) or newer.
public class PDFExporter {

    private let renderer: HTMLRenderer
    private static let retentionLock = NSLock()
    // Guarded by `retentionLock` (see withRetentionLock), so this shared mutable
    // state is safe to mark `nonisolated(unsafe)` under Swift 6.
    private nonisolated(unsafe) static var retainedWebViews: [UUID: WKWebView] = [:]
    private static let minimumPDFDimension: CGFloat = 72
    
    private static func withRetentionLock<T>(_ body: () -> T) -> T {
        retentionLock.lock()
        defer { retentionLock.unlock() }
        return body()
    }

    private static func retainWebView(_ webView: WKWebView) -> UUID {
        let id = UUID()
        withRetentionLock {
            retainedWebViews[id] = webView
        }
        return id
    }

    fileprivate static func releaseWebView(id: UUID) {
        _ = withRetentionLock {
            retainedWebViews.removeValue(forKey: id)
        }
    }

    fileprivate static func handleFailure<T>(
        sessionID: UUID,
        completion: (Result<T, Error>) -> Void,
        error: Error
    ) {
        releaseWebView(id: sessionID)
        completion(.failure(error))
    }

    @available(macOS 12.0, *)
    fileprivate static func createSinglePagePDFData(
        from webView: WKWebView,
        sessionID: UUID,
        completion: @escaping (Result<Data, Error>) -> Void
    ) {
        measureContentSize(of: webView) { result in
            switch result {
            case .success(let size):
                let config = WKPDFConfiguration()
                config.rect = CGRect(origin: .zero, size: size)
                webView.createPDF(configuration: config) { result in
                    releaseWebView(id: sessionID)
                    completion(result)
                }
            case .failure(let error):
                handleFailure(sessionID: sessionID, completion: completion, error: error)
            }
        }
    }

    @available(macOS 12.0, *)
    fileprivate static func createPaginatedPDFData(
        from webView: WKWebView,
        sessionID: UUID,
        completion: @escaping (Result<Data, Error>) -> Void
    ) {
        // Use default WKPDFConfiguration which respects @page CSS rules
        // This allows proper multi-page PDF generation with pagination
        let config = WKPDFConfiguration()
        // Don't set config.rect - let the browser paginate based on @page CSS

        webView.createPDF(configuration: config) { result in
            releaseWebView(id: sessionID)
            completion(result)
        }
    }

    @available(macOS 12.0, *)
    private static func measureContentSize(
        of webView: WKWebView,
        completion: @escaping (Result<CGSize, Error>) -> Void
    ) {
        let script = """
        (() => {
            const root = document.documentElement;
            const body = document.body;
            const width = Math.max(
                root ? root.scrollWidth : 0,
                root ? root.offsetWidth : 0,
                root ? root.clientWidth : 0,
                body ? body.scrollWidth : 0,
                body ? body.offsetWidth : 0,
                body ? body.clientWidth : 0
            );
            const height = Math.max(
                root ? root.scrollHeight : 0,
                root ? root.offsetHeight : 0,
                root ? root.clientHeight : 0,
                body ? body.scrollHeight : 0,
                body ? body.offsetHeight : 0,
                body ? body.clientHeight : 0
            );
            return { width, height };
        })();
        """

        webView.evaluateJavaScript(script) { value, error in
            if let error {
                completion(.failure(error))
                return
            }

            guard
                let dictionary = value as? [String: Any],
                let widthNumber = dictionary["width"] as? NSNumber,
                let heightNumber = dictionary["height"] as? NSNumber
            else {
                completion(.failure(PDFExportError.renderingFailed))
                return
            }

            let width = max(CGFloat(widthNumber.doubleValue), minimumPDFDimension)
            let height = max(CGFloat(heightNumber.doubleValue), minimumPDFDimension)
            completion(.success(CGSize(width: width, height: height)))
        }
    }

    /// Initialize with an optional HTML rendering theme.
    ///
    /// - Parameter theme: The visual theme for the PDF output.
    public init(theme: HTMLRenderer.Theme = .light) {
        self.renderer = HTMLRenderer(theme: theme)
    }

    /// Export Markdown text to a PDF file.
    ///
    /// - Parameters:
    ///   - markdown: The Markdown source text.
    ///   - outputURL: The file URL where the PDF should be saved.
    ///   - completion: Called with the result of the export operation.
    public func export(
        markdown: String,
        to outputURL: URL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        let html = renderer.render(markdown: markdown)
        exportHTML(html, to: outputURL, completion: completion)
    }

    /// Export A4-formatted HTML to a paginated A4 PDF file.
    ///
    /// Renders the HTML in a WKWebView sized to A4 CSS pixels (794 × 1123 px,
    /// matching 210 mm × 297 mm at 96 dpi) and produces a multi-page PDF using
    /// `WKWebView.createPDF`. The WebView is attached to an offscreen window so
    /// that CSS media queries and print layouts apply correctly.
    ///
    /// Page dimensions and margins are controlled by the CSS `@page { size: 210mm 297mm; }`
    /// rule embedded in the HTML so the output is exactly DIN A4.
    ///
    /// - Parameters:
    ///   - html: The complete A4-formatted HTML document string.
    ///   - outputURL: The file URL where the PDF should be saved.
    ///   - completion: Called with the result of the export operation.
    public func exportA4HTML(
        _ html: String,
        to outputURL: URL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        DispatchQueue.main.async {
            let config = WKWebViewConfiguration()
            // A4 dimensions in CSS pixels: 210 mm × 297 mm at 96 dpi ≈ 794 × 1123 px
            let a4Frame = NSRect(x: 0, y: 0, width: 794, height: 1123)
            let webView = WKWebView(frame: a4Frame, configuration: config)
            let sessionID = Self.retainWebView(webView)

            // Attach to an offscreen window so that CSS (including @media print and
            // @page) is fully evaluated during layout.
            let offscreenWindow = NSWindow(
                contentRect: NSRect(x: -9999, y: -9999, width: 794, height: 1123),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            offscreenWindow.contentView?.addSubview(webView)
            // Retain the window alongside the webView so it lives long enough.
            objc_setAssociatedObject(webView, "a4ExportWindow", offscreenWindow, .OBJC_ASSOCIATION_RETAIN)

            let delegate = A4PDFNavigationDelegate(
                outputURL: outputURL,
                sessionID: sessionID,
                completion: completion
            )
            webView.navigationDelegate = delegate
            objc_setAssociatedObject(webView, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN)

            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    /// Export pre-rendered HTML to a PDF file.
    ///
    /// - Parameters:
    ///   - html: The complete HTML document string.
    ///   - outputURL: The file URL where the PDF should be saved.
    ///   - completion: Called with the result of the export operation.
    public func exportHTML(
        _ html: String,
        to outputURL: URL,
        baseURL: URL? = nil,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        exportHTML(html, to: outputURL, paginated: false, baseURL: baseURL, completion: completion)
    }

    /// Export pre-rendered HTML to a paginated PDF file (for A4 or multi-page exports).
    ///
    /// - Parameters:
    ///   - html: The complete HTML document string with @page CSS rules.
    ///   - outputURL: The file URL where the PDF should be saved.
    ///   - completion: Called with the result of the export operation.
    public func exportPaginatedHTML(
        _ html: String,
        to outputURL: URL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        exportHTML(html, to: outputURL, paginated: true, completion: completion)
    }

    private func exportHTML(
        _ html: String,
        to outputURL: URL,
        paginated: Bool,
        baseURL: URL? = nil,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        DispatchQueue.main.async {
            let config = WKWebViewConfiguration()
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
            let sessionID = Self.retainWebView(webView)

            let delegate = PDFNavigationDelegate(
                outputURL: outputURL,
                sessionID: sessionID,
                paginated: paginated,
                completion: completion
            )
            webView.navigationDelegate = delegate

            // Prevent the delegate from being deallocated
            objc_setAssociatedObject(webView, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN)

            // A `baseURL` (the document's directory) lets relative <img src="…">
            // references resolve so images render into the exported PDF.
            webView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    /// Export Markdown text to PDF data synchronously.
    /// Must NOT be called from the main thread.
    ///
    /// - Parameter markdown: The Markdown source text.
    /// - Returns: The PDF data.
    /// - Throws: An error if PDF generation fails.
    public func exportToData(markdown: String) throws -> Data {
        precondition(!Thread.isMainThread, "exportToData must not be called from the main thread")
        let html = renderer.render(markdown: markdown)
        return try exportHTMLToData(html)
    }

    /// Export HTML to PDF data synchronously.
    /// Must NOT be called from the main thread.
    ///
    /// - Parameter html: The complete HTML document string.
    /// - Returns: The PDF data.
    /// - Throws: An error if PDF generation fails.
    public func exportHTMLToData(_ html: String) throws -> Data {
        precondition(!Thread.isMainThread, "exportHTMLToData must not be called from the main thread")
        // The web view work happens on the main thread; publish its result back to
        // this (background) thread through a reference box. The semaphore provides
        // the happens-before edge, so `@unchecked Sendable` is sound here.
        final class ResultBox: @unchecked Sendable {
            var data: Data?
            var error: Error?
        }
        let box = ResultBox()
        let semaphore = DispatchSemaphore(value: 0)

        DispatchQueue.main.async {
            let config = WKWebViewConfiguration()
            let webView = WKWebView(
                frame: NSRect(x: 0, y: 0, width: 800, height: 600),
                configuration: config
            )
            let sessionID = Self.retainWebView(webView)

            let delegate = PDFDataNavigationDelegate(sessionID: sessionID) { result in
                switch result {
                case .success(let data):
                    box.data = data
                case .failure(let error):
                    box.error = error
                }
                semaphore.signal()
            }

            webView.navigationDelegate = delegate
            objc_setAssociatedObject(webView, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN)
            webView.loadHTMLString(html, baseURL: nil)
        }

        semaphore.wait()

        if let error = box.error {
            throw error
        }
        guard let data = box.data else {
            throw PDFExportError.unknown
        }
        return data
    }
}

// MARK: - Errors

/// Errors that can occur during PDF export.
public enum PDFExportError: Error, LocalizedError {
    case renderingFailed
    case writeFailed(URL)
    case unknown

    public var errorDescription: String? {
        switch self {
        case .renderingFailed:
            return "Failed to render the Markdown content to PDF."
        case .writeFailed(let url):
            return "Failed to write PDF to \(url.path)."
        case .unknown:
            return "An unknown error occurred during PDF export."
        }
    }
}

// MARK: - Print Operation Completion Handler

/// Bridges an `NSPrintOperation.runModal(for:delegate:didRun:contextInfo:)` Objective-C
/// callback into a Swift closure so callers can use the non-blocking `runModal` API.
private class PrintOperationHandler: NSObject {
    let handler: (Bool) -> Void

    init(handler: @escaping (Bool) -> Void) {
        self.handler = handler
    }

    /// Called by AppKit when the print operation finishes.
    /// The selector expected by `runModal(for:delegate:didRun:contextInfo:)` is
    /// `printOperationDidRun:success:contextInfo:`.
    @objc func printOperationDidRun(
        _ operation: NSPrintOperation,
        success: Bool,
        contextInfo: UnsafeMutableRawPointer?
    ) {
        handler(success)
    }
}

// MARK: - Navigation Delegates

/// WKNavigationDelegate that creates a PDF file after the HTML finishes loading.
private class PDFNavigationDelegate: NSObject, WKNavigationDelegate {
    private static let offscreenWindowKey = "paginateExportWindow"
    let outputURL: URL
    let sessionID: UUID
    let paginated: Bool
    let completion: (Result<URL, Error>) -> Void

    init(outputURL: URL, sessionID: UUID, paginated: Bool = false, completion: @escaping (Result<URL, Error>) -> Void) {
        self.outputURL = outputURL
        self.sessionID = sessionID
        self.paginated = paginated
        self.completion = completion
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if paginated {
            // For paginated output, use NSPrintOperation so that CSS @page rules
            // (size, margins, margin boxes) are fully respected by WebKit.
            // Attach to an offscreen window so CSS print media is properly applied.
            if objc_getAssociatedObject(webView, Self.offscreenWindowKey) == nil {
                let offscreenWindow = NSWindow(
                    contentRect: NSRect(x: -9999, y: -9999, width: 800, height: 600),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                offscreenWindow.contentView?.addSubview(webView)
                objc_setAssociatedObject(webView, Self.offscreenWindowKey, offscreenWindow, .OBJC_ASSOCIATION_RETAIN)
            }

            let printInfo = NSPrintInfo()
            printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4 in points
            printInfo.topMargin    = 0
            printInfo.bottomMargin = 0
            printInfo.leftMargin   = 0
            printInfo.rightMargin  = 0
            printInfo.isHorizontallyCentered = false
            printInfo.isVerticallyCentered   = false
            printInfo.orientation    = .portrait
            printInfo.jobDisposition = .save
            printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outputURL

            let printOp = webView.printOperation(with: printInfo)
            printOp.showsPrintPanel   = false
            printOp.showsProgressPanel = false

            let savedURL   = outputURL
            let savedID    = sessionID
            let savedCompl = completion
            let windowKey  = Self.offscreenWindowKey
            DispatchQueue.main.async { [webView] in
                // Use runModal(for:delegate:didRun:contextInfo:) instead of run() so that
                // the main run loop keeps processing events during printing.  WebKit's
                // print-rendering pipeline dispatches completion signals back onto the main
                // queue; blocking the main thread with run() deadlocks that pipeline and
                // causes a crash.
                let handler = PrintOperationHandler { succeeded in
                    // Release the offscreen window now that printing is complete.
                    objc_setAssociatedObject(webView, windowKey, nil, .OBJC_ASSOCIATION_RETAIN)
                    PDFExporter.releaseWebView(id: savedID)
                    if succeeded && FileManager.default.fileExists(atPath: savedURL.path) {
                        savedCompl(.success(savedURL))
                    } else {
                        savedCompl(.failure(PDFExportError.writeFailed(savedURL)))
                    }
                }
                // Retain the handler for the lifetime of the print operation.
                objc_setAssociatedObject(printOp, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
                let contextWindow = webView.window ?? NSApp.keyWindow ?? NSApp.mainWindow
                if let contextWindow = contextWindow {
                    printOp.runModal(
                        for: contextWindow,
                        delegate: handler,
                        didRun: #selector(PrintOperationHandler.printOperationDidRun(_:success:contextInfo:)),
                        contextInfo: nil
                    )
                } else {
                    let succeeded = printOp.run()
                    objc_setAssociatedObject(webView, windowKey, nil, .OBJC_ASSOCIATION_RETAIN)
                    PDFExporter.releaseWebView(id: savedID)
                    if succeeded && FileManager.default.fileExists(atPath: savedURL.path) {
                        savedCompl(.success(savedURL))
                    } else {
                        savedCompl(.failure(PDFExportError.writeFailed(savedURL)))
                    }
                }
            }
        } else if #available(macOS 12.0, *) {
            PDFExporter.createSinglePagePDFData(from: webView, sessionID: sessionID) { [self] result in
                switch result {
                case .success(let data):
                    do {
                        try data.write(to: outputURL)
                        completion(.success(outputURL))
                    } catch {
                        completion(.failure(PDFExportError.writeFailed(outputURL)))
                    }
                case .failure(let error):
                    completion(.failure(error))
                }
            }
        } else {
            let printInfo = NSPrintInfo()
            printInfo.paperSize = NSSize(width: 612, height: 792)
            printInfo.topMargin = 36
            printInfo.bottomMargin = 36
            printInfo.leftMargin = 36
            printInfo.rightMargin = 36
            printInfo.jobDisposition = .save
            printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outputURL

            let printOp = webView.printOperation(with: printInfo)
            printOp.showsPrintPanel = false
            printOp.showsProgressPanel = false
            printOp.run()
            PDFExporter.releaseWebView(id: sessionID)
            completion(.success(outputURL))
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    private func fail(_ error: Error) {
        PDFExporter.handleFailure(sessionID: sessionID, completion: completion, error: error)
    }
}

/// WKNavigationDelegate that produces PDF data in memory.
private class PDFDataNavigationDelegate: NSObject, WKNavigationDelegate {
    let sessionID: UUID
    let completion: (Result<Data, Error>) -> Void

    init(sessionID: UUID, completion: @escaping (Result<Data, Error>) -> Void) {
        self.sessionID = sessionID
        self.completion = completion
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if #available(macOS 12.0, *) {
            PDFExporter.createSinglePagePDFData(from: webView, sessionID: sessionID, completion: completion)
        } else {
            PDFExporter.releaseWebView(id: sessionID)
            completion(.failure(PDFExportError.renderingFailed))
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    private func fail(_ error: Error) {
        PDFExporter.handleFailure(sessionID: sessionID, completion: completion, error: error)
    }
}

/// WKNavigationDelegate that saves a paginated A4 PDF via NSPrintOperation.
///
/// Page dimensions and margins are controlled entirely by the CSS `@page` rule
/// embedded in the HTML (e.g. `@page { size: A4 portrait; margin: 20mm 25mm; }`).
/// `NSPrintOperation` is used so that CSS paged-media rules (including `@page`
/// margin boxes for running headers/footers) are fully honoured by the WebKit
/// print engine.  The operation is deferred to the next main-run-loop pass to
/// avoid re-entrancy with the `WKNavigationDelegate` callback stack.
private class A4PDFNavigationDelegate: NSObject, WKNavigationDelegate {
    let outputURL: URL
    let sessionID: UUID
    let completion: (Result<URL, Error>) -> Void

    init(outputURL: URL, sessionID: UUID, completion: @escaping (Result<URL, Error>) -> Void) {
        self.outputURL = outputURL
        self.sessionID = sessionID
        self.completion = completion
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let outputURL  = self.outputURL
        let sessionID  = self.sessionID
        let completion = self.completion

        // Build an NSPrintInfo that saves directly to `outputURL` as a PDF,
        // using A4 paper with zero NSPrintInfo margins so the CSS @page rule
        // fully controls margins (and any @page margin-box content such as
        // running headers/footers).
        let printInfo = NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4 in points (72 dpi)
        printInfo.topMargin    = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin   = 0
        printInfo.rightMargin  = 0
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered   = false
        printInfo.orientation    = .portrait
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outputURL

        let printOp = webView.printOperation(with: printInfo)
        printOp.showsPrintPanel   = false
        printOp.showsProgressPanel = false

        // Defer to the next run-loop pass to avoid re-entrancy from the
        // navigation-delegate callback (which itself runs on the main thread).
        // Use runModal(for:delegate:didRun:contextInfo:) instead of run() so the
        // main run loop keeps processing events during printing — WebKit's print
        // pipeline dispatches render-completion signals back onto the main queue,
        // and blocking the main thread with run() deadlocks that pipeline.
        DispatchQueue.main.async { [webView] in
            let handler = PrintOperationHandler { succeeded in
                // Release the offscreen window associated in exportA4HTML.
                objc_setAssociatedObject(webView, "a4ExportWindow", nil, .OBJC_ASSOCIATION_RETAIN)
                PDFExporter.releaseWebView(id: sessionID)
                if succeeded && FileManager.default.fileExists(atPath: outputURL.path) {
                    completion(.success(outputURL))
                } else {
                    completion(.failure(PDFExportError.writeFailed(outputURL)))
                }
            }
            // Retain the handler for the lifetime of the print operation.
            objc_setAssociatedObject(printOp, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
            let contextWindow = webView.window ?? NSApp.keyWindow ?? NSApp.mainWindow
            if let contextWindow = contextWindow {
                printOp.runModal(
                    for: contextWindow,
                    delegate: handler,
                    didRun: #selector(PrintOperationHandler.printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil
                )
            } else {
                let succeeded = printOp.run()
                objc_setAssociatedObject(webView, "a4ExportWindow", nil, .OBJC_ASSOCIATION_RETAIN)
                PDFExporter.releaseWebView(id: sessionID)
                if succeeded && FileManager.default.fileExists(atPath: outputURL.path) {
                    completion(.success(outputURL))
                } else {
                    completion(.failure(PDFExportError.writeFailed(outputURL)))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        PDFExporter.handleFailure(sessionID: sessionID, completion: completion, error: error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        PDFExporter.handleFailure(sessionID: sessionID, completion: completion, error: error)
    }
}

#endif
