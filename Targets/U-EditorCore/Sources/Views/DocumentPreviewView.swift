import SwiftUI
#if os(macOS)
import AppKit
import WebKit

extension Notification.Name {
    /// Object: the editor's `NSWindow`; userInfo["fraction"]: Double 0...1 (editor → preview scroll sync).
    static let ueEditorDidScroll = Notification.Name("ueEditorDidScroll")
    /// Object: the preview's `NSWindow`; userInfo["fraction"]: Double 0...1 (preview → editor scroll sync).
    static let uePreviewDidScroll = Notification.Name("uePreviewDidScroll")
}

/// A request to search the preview (a new `id` runs the search again, e.g. "find next").
struct PreviewFindRequest: Equatable {
    var id = UUID()
    var text: String
    var backwards = false
}

/// Gives the host access to the preview's web view (print, export of what is shown).
final class PreviewHandle {
    weak var webView: WKWebView?
}

/// The document preview: a web view that reloads after a short pause in typing, keeps its scroll position across
/// reloads, follows the editor's scrolling (and drives it), opens links in the browser and supports find.
struct DocumentPreviewView: NSViewRepresentable {
    let html: String
    /// The folder relative links resolve against.
    var baseURL: URL?
    var zoom: CGFloat = 1
    var scrollSync = true
    var findRequest: PreviewFindRequest?
    var handle: PreviewHandle?
    /// Called with the result of a find request (true when something matched).
    var onFindResult: ((Bool) -> Void)?
    /// A new value reloads the page even when `html` is unchanged (live reload after a linked file changed).
    var reloadToken = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.addUserScript(WKUserScript(source: Coordinator.scrollScript, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true))
        controller.add(context.coordinator, name: "scrollSync")
        configuration.userContentController = controller
        configuration.mediaTypesRequiringUserActionForPlayback = [.audio, .video]

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        webView.allowsMagnification = true
        context.coordinator.webView = webView
        context.coordinator.parent = self
        handle?.webView = webView
        context.coordinator.load(html: html, baseURL: baseURL, immediately: true)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        handle?.webView = webView
        if webView.pageZoom != zoom { webView.pageZoom = zoom }
        // The host renders after a pause in typing already; a short coalescing delay is enough here.
        if reloadToken != coordinator.lastReloadToken {
            coordinator.lastReloadToken = reloadToken
            coordinator.reload(html: html, baseURL: baseURL)
        } else {
            coordinator.load(html: html, baseURL: baseURL, immediately: false)
        }
        if let request = findRequest, request.id != coordinator.lastFindId {
            coordinator.lastFindId = request.id
            coordinator.find(request)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: "scrollSync")
        controller.removeAllUserScripts()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var parent: DocumentPreviewView?
        var lastFindId: UUID?
        var lastReloadToken = 0
        private var lastHTML: String?
        private var pendingScrollY: Double?
        /// Main-frame loads started by `perform` (the only page loads the preview allows).
        private var expectedLoads = 0
        private var timer: Timer?
        private var editorScrollObserver: NSObjectProtocol?

        override init() {
            super.init()
            editorScrollObserver = NotificationCenter.default.addObserver(
                forName: .ueEditorDidScroll, object: nil, queue: .main
            ) { [weak self] note in
                guard let self, let webView = self.webView, self.parent?.scrollSync == true,
                      let window = webView.window, (note.object as? NSWindow) === window,
                      let fraction = note.userInfo?["fraction"] as? Double else { return }
                webView.evaluateJavaScript("window.__ueScrollToFraction && window.__ueScrollToFraction(\(fraction))",
                                           completionHandler: nil)
            }
        }

        deinit { stop() }

        func stop() {
            timer?.invalidate()
            timer = nil
            if let editorScrollObserver { NotificationCenter.default.removeObserver(editorScrollObserver) }
            editorScrollObserver = nil
        }

        /// Loads `html` now (first load) or after 50 ms without further changes.
        func load(html: String, baseURL: URL?, immediately: Bool) {
            guard html != lastHTML else { return }
            timer?.invalidate()
            if immediately {
                perform(html: html, baseURL: baseURL)
                return
            }
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { [weak self] _ in
                self?.perform(html: html, baseURL: baseURL)
            }
        }

        /// Loads `html` again now, keeping the scroll position (a linked file changed on disk).
        func reload(html: String, baseURL: URL?) {
            timer?.invalidate()
            perform(html: html, baseURL: baseURL, force: true)
        }

        private func perform(html: String, baseURL: URL?, force: Bool = false) {
            guard let webView, force || html != lastHTML else { return }
            let isFirstLoad = lastHTML == nil
            lastHTML = html
            if isFirstLoad {
                expectedLoads += 1
                webView.loadHTMLString(html, baseURL: baseURL)
                return
            }
            // Remember where the reader was; restored once the new page has laid out. A render that arrives while the
            // previous one is still loading keeps the position already remembered (the page would report 0).
            webView.evaluateJavaScript("window.scrollY") { [weak self] value, _ in
                guard let self else { return }
                if !(webView.isLoading && self.pendingScrollY != nil) {
                    self.pendingScrollY = (value as? NSNumber)?.doubleValue
                }
                self.expectedLoads += 1
                webView.loadHTMLString(html, baseURL: baseURL)
            }
        }

        func find(_ request: PreviewFindRequest) {
            guard let webView, !request.text.isEmpty else { return }
            let configuration = WKFindConfiguration()
            configuration.backwards = request.backwards
            configuration.caseSensitive = false
            configuration.wraps = true
            webView.find(request.text, configuration: configuration) { [weak self] result in
                self?.parent?.onFindResult?(result.matchFound)
            }
        }

        // MARK: WKNavigationDelegate

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let scrollY = pendingScrollY else { return }
            pendingScrollY = nil
            webView.evaluateJavaScript("window.__ueRestoreScroll && window.__ueRestoreScroll(\(scrollY))",
                                       completionHandler: nil)
        }

        /// Only the preview's own page loads and in-page anchors are allowed. The page cannot navigate itself away
        /// (meta refresh, forms, frames). Clicked web links open in the browser; local files open in the editor (never
        /// with their default app: a link to a script or app must not run it); folders are revealed in Finder.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            // In-page anchors of the current page.
            if url.fragment != nil, url.scheme == "about" || (url.scheme == "file" && url.path == (webView.url?.path ?? url.path)) {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                open(url)
                return
            }
            // A load started by `perform` (loadHTMLString) arrives as a main-frame navigation of type "other".
            if isMainFrame, navigationAction.navigationType == .other, expectedLoads > 0 {
                expectedLoads -= 1
                decisionHandler(.allow)
                return
            }
            // about:blank / srcdoc sub-frames are harmless; everything else is the page navigating on its own.
            if !isMainFrame, url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
        }

        private func open(_ url: URL) {
            switch url.scheme?.lowercased() {
            case "http", "https", "mailto":
                NSWorkspace.shared.open(url)
            case WikiLinkPreview.scheme:
                if let link = WikiLinkPreview.parse(url) {
                    NotificationCenter.default.post(name: .ueOpenWikiLink, object: [link.target, link.heading ?? ""])
                }
            case "file":
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return }
                if isDirectory.boolValue {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else {
                    NotificationCenter.default.post(name: .ueOpenURLs, object: [url])
                }
            default:
                break
            }
        }

        // MARK: WKScriptMessageHandler (preview → editor)

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "scrollSync", parent?.scrollSync == true, let window = webView?.window else { return }
            let fraction: Double
            if let number = message.body as? NSNumber {
                fraction = number.doubleValue
            } else if let value = message.body as? Double {
                fraction = value
            } else {
                return
            }
            NotificationCenter.default.post(name: .uePreviewDidScroll, object: window, userInfo: ["fraction": fraction])
        }

        /// Reports user scrolling (throttled with requestAnimationFrame) and offers programmatic scrolling that does
        /// not echo back, so editor ↔ preview sync cannot loop.
        static let scrollScript = """
        (function () {
          if (window.__ueScrollInstalled) { return; }
          window.__ueScrollInstalled = true;
          var suppress = false;
          var ticking = false;
          function report() {
            var height = document.documentElement.scrollHeight - window.innerHeight;
            var fraction = height > 0 ? window.scrollY / height : 0;
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.scrollSync) {
              window.webkit.messageHandlers.scrollSync.postMessage(fraction);
            }
          }
          window.addEventListener('scroll', function () {
            if (suppress) { return; }
            if (!ticking) {
              ticking = true;
              window.requestAnimationFrame(function () { ticking = false; report(); });
            }
          }, { passive: true });
          function quietly(action) {
            suppress = true;
            action();
            window.setTimeout(function () { suppress = false; }, 160);
          }
          window.__ueScrollToFraction = function (fraction) {
            quietly(function () {
              var height = document.documentElement.scrollHeight - window.innerHeight;
              window.scrollTo(0, Math.max(0, height) * fraction);
            });
          };
          window.__ueRestoreScroll = function (y) {
            quietly(function () { window.scrollTo(0, y); });
          };
        })();
        """
    }
}
#endif
