import Foundation
#if os(macOS)
import AppKit
import WebKit

/// Prints an HTML document to a paginated PDF file with the paper size and margins of the page settings. The page
/// is loaded in an offscreen web view; printing waits until MathJax has typeset the formulas and fonts are loaded.
/// Use from the main thread.
final class HTMLPDFPrinter: NSObject, WKNavigationDelegate {
    /// Printers in flight (they own their web view until the PDF is written).
    private static var active: [ObjectIdentifier: HTMLPDFPrinter] = [:]

    private let webView: WKWebView
    private let window: NSWindow
    private let outputURL: URL
    private let layout: PreviewRenderer.PageLayout
    private let completion: (Result<URL, Error>) -> Void
    private var finished = false

    enum PrintError: LocalizedError {
        case failed
        var errorDescription: String? { "The PDF could not be created." }
    }

    static func export(html: String, baseURL: URL?, to outputURL: URL, layout: PreviewRenderer.PageLayout,
                       completion: @escaping (Result<URL, Error>) -> Void) {
        let printer = HTMLPDFPrinter(outputURL: outputURL, layout: layout, completion: completion)
        active[ObjectIdentifier(printer)] = printer
        // Inject @page CSS so WebKit lays out the content at the configured paper size and margins.
        let injected = Self.inject(pageCSS: html, layout: layout)
        printer.webView.loadHTMLString(injected, baseURL: baseURL)
    }

    private static func inject(pageCSS html: String, layout: PreviewRenderer.PageLayout) -> String {
        let style = """
        <style>
          @page { size: \(layout.widthMM)mm \(layout.heightMM)mm;
                  margin: \(layout.marginTopMM)mm \(layout.marginRightMM)mm \(layout.marginBottomMM)mm \(layout.marginLeftMM)mm; }
          html, body { background: #fff; }
        </style>
        """
        if let range = html.range(of: "</head>", options: .caseInsensitive) {
            return html.replacingCharacters(in: range, with: style + "</head>")
        }
        return style + html
    }

    private static func points(_ millimetres: Double) -> CGFloat { CGFloat(millimetres * 72 / 25.4) }

    private init(outputURL: URL, layout: PreviewRenderer.PageLayout, completion: @escaping (Result<URL, Error>) -> Void) {
        self.outputURL = outputURL
        self.layout = layout
        self.completion = completion
        let contentWidth = Self.points(layout.widthMM - layout.marginLeftMM - layout.marginRightMM)
        let frame = NSRect(x: 0, y: 0, width: max(200, contentWidth), height: Self.points(layout.heightMM))
        webView = WKWebView(frame: frame, configuration: WKWebViewConfiguration())
        // Attached to an offscreen window so layout and print media rules apply.
        window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: frame.width, height: frame.height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(webView)
        // Without ordering the window into the screen list, WKWebView never
        // completes rendering offscreen: didFinish fires but the async MathJax /
        // fonts wait and createPDF stall indefinitely.
        window.orderFrontRegardless()
        super.init()
        webView.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // MathJax loads asynchronously: wait (up to ~5 s) for it to start, then for typesetting and web fonts.
        // Each await is capped so a hanging CDN / font never prevents the PDF from being written.
        let script = """
        function wait(ms) { return new Promise(function (resolve) { setTimeout(resolve, ms); }); }
        function withTimeout(promise, ms) {
          return Promise.race([promise, wait(ms)]);
        }
        if (document.getElementById('MathJax-script')) {
          for (let i = 0; i < 40 && !(window.MathJax && MathJax.startup && MathJax.startup.promise); i++) {
            await wait(50);
          }
          if (window.MathJax && MathJax.startup && MathJax.startup.promise) {
            try { await withTimeout(MathJax.startup.promise, 4000); } catch (e) {}
          }
        }
        if (document.fonts && document.fonts.ready) {
          try { await withTimeout(document.fonts.ready, 2000); } catch (e) {}
        }
        return true;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { [weak self] _ in
            self?.printToFile()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finish(.failure(error))
    }

    private func printToFile() {
        // Size the web view to the full content height so createPDF captures everything;
        // page breaks are driven by the injected @page CSS.
        let measure = "Math.max(document.documentElement.scrollHeight, document.body ? document.body.scrollHeight : 0)"
        webView.evaluateJavaScript(measure) { [weak self] value, _ in
            guard let self else { return }
            let height = CGFloat((value as? NSNumber)?.doubleValue ?? 2000)
            var frame = self.webView.frame
            frame.size.height = max(height, Self.points(self.layout.heightMM))
            self.webView.frame = frame
            // One runloop tick so WebKit relayouts at the new size before we snapshot.
            DispatchQueue.main.async { self.generatePDF() }
        }
    }

    private func generatePDF() {
        let config = WKPDFConfiguration()
        webView.createPDF(configuration: config) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let data):
                do {
                    try data.write(to: self.outputURL, options: .atomic)
                    self.finish(.success(self.outputURL))
                } catch {
                    self.finish(.failure(error))
                }
            case .failure(let error):
                self.finish(.failure(error))
            }
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        guard !finished else { return }
        finished = true
        completion(result)
        webView.navigationDelegate = nil
        window.close()
        Self.active[ObjectIdentifier(self)] = nil
    }
}
#endif
