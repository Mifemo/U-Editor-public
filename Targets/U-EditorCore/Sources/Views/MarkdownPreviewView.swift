import SwiftUI
import WebKit
import Foundation

#if os(macOS)
import AppKit

/// Markdown preview using WKWebView for macOS
struct MarkdownPreviewView: NSViewRepresentable {
    let htmlContent: String
    let theme: PreviewTheme
    let onScrollSync: (Double) -> Void
    let onPageHeightChanged: (Double) -> Void
    
    var previewDelegate: PreviewDelegate?
    var webViewScriptHandler: WebViewScriptHandler?
    
    /// Creates the AppKit view once, when SwiftUI first needs it.
    func makeNSView(context: Context) -> WKWebView {
        let config = PreviewWebViewConfiguration.secureConfiguration(allowScripts: true)
        let webView = WKWebView(frame: .zero, configuration: config)
        
        // Setup delegates
        let scriptHandler = WebViewScriptHandler()
        scriptHandler.bridge = context.coordinator.bridge
        
        let delegate = PreviewDelegate()
        delegate.scriptHandler = scriptHandler
        delegate.onPageLoadFinished = {
            context.coordinator.applyTheme(to: webView)
        }
        
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        
        // Store references
        context.coordinator.webView = webView
        context.coordinator.delegate = delegate
        context.coordinator.scriptHandler = scriptHandler
        
        // Load initial content
        let htmlData = htmlContent.data(using: .utf8)!
        webView.load(htmlData, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: "/"))
        context.coordinator.lastHTML = htmlContent
        
        return webView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the AppKit view.
    func updateNSView(_ webView: WKWebView, context: Context) {
        // Update content if changed
        // Reloading resets scroll position and flickers, so only load when the HTML actually changed.
        if context.coordinator.lastHTML != htmlContent {
            let htmlData = htmlContent.data(using: .utf8)!
            webView.load(htmlData, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: "/"))
            context.coordinator.lastHTML = htmlContent
        }
        
        // Update theme
        context.coordinator.applyTheme(to: webView)
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator(
            onScrollSync: onScrollSync,
            onPageHeightChanged: onPageHeightChanged
        )
    }
    
    /// Receives scroll/height/link events from the preview page. Link clicks to `#anchor` scroll the page (the id is passed as a JSON string, not interpolated).
    class Coordinator: PreviewBridgeDelegate {
        let bridge = PreviewBridge()
        var webView: WKWebView?
        /// The HTML currently shown, to skip redundant reloads.
        var lastHTML: String?
        var delegate: PreviewDelegate?
        var scriptHandler: WebViewScriptHandler?
        
        let onScrollSync: (Double) -> Void
        let onPageHeightChanged: (Double) -> Void
        
        init(
            onScrollSync: @escaping (Double) -> Void,
            onPageHeightChanged: @escaping (Double) -> Void
        ) {
            self.onScrollSync = onScrollSync
            self.onPageHeightChanged = onPageHeightChanged
            
            // Setup bridge
            self.bridge.delegate = self
        }
        
        /// Pushes fixed light-theme colors to the page through `previewBridge.setTheme` (not yet driven by the app theme).
        func applyTheme(to webView: WKWebView) {
            // Apply theme colors via JavaScript
            let jsCode = """
            if (window.previewBridge) {
                window.previewBridge.setTheme({
                    backgroundColor: '#FFFFFF',
                    textColor: '#000000',
                    accentColor: '#0066CC'
                });
            }
            """
            
            webView.evaluateJavaScript(jsCode) { _, error in
                if let error = error {
                    print("Error applying theme: \(error)")
                }
            }
        }
        
        // MARK: - PreviewBridgeDelegate
        
        /// Reports the preview's scroll position so the editor can follow.
        func previewBridge(_ bridge: PreviewBridge, didSyncScroll scrollY: Double) {
            onScrollSync(scrollY)
        }
        
        /// Reports the preview content height.
        func previewBridge(_ bridge: PreviewBridge, didChangePageHeight height: Double) {
            onPageHeightChanged(height)
        }
        
        /// Handles link clicks; `#anchor` links scroll the page, other links are ignored.
        func previewBridge(_ bridge: PreviewBridge, didClickLink href: String) {
            if href.hasPrefix("#") {
                let elementId = String(href.dropFirst())
                // The id comes from document content: pass it as a JSON string literal, never by plain
                // interpolation, or a crafted link such as `[x](#');...//)` would run arbitrary script.
                let literal = (try? JSONEncoder().encode(elementId)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
                let jsCode = """
                document.getElementById(\(literal))?.scrollIntoView({behavior: 'smooth'});
                """
                webView?.evaluateJavaScript(jsCode)
            }
        }
        
        /// Called when the page's bridge script has loaded.
        func previewBridgeReady(_ bridge: PreviewBridge) {
            print("Preview bridge ready")
        }
    }
}

#else

import UIKit

/// Markdown preview using WKWebView for iOS
struct MarkdownPreviewView: UIViewRepresentable {
    let htmlContent: String
    let theme: PreviewTheme
    let onScrollSync: (Double) -> Void
    let onPageHeightChanged: (Double) -> Void
    
    /// Creates the UIKit view once, when SwiftUI first needs it.
    func makeUIView(context: Context) -> WKWebView {
        let config = PreviewWebViewConfiguration.secureConfiguration(allowScripts: true)
        let webView = WKWebView(frame: .zero, configuration: config)
        
        // Setup delegates
        let scriptHandler = WebViewScriptHandler()
        scriptHandler.bridge = context.coordinator.bridge
        
        let delegate = PreviewDelegate()
        delegate.scriptHandler = scriptHandler
        
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        
        // Store references
        context.coordinator.webView = webView
        context.coordinator.delegate = delegate
        context.coordinator.scriptHandler = scriptHandler
        
        // Load initial content
        let htmlData = htmlContent.data(using: .utf8)!
        webView.load(htmlData, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: "/"))
        context.coordinator.lastHTML = htmlContent
        
        return webView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the UIKit view.
    func updateUIView(_ webView: WKWebView, context: Context) {
        // Update content if changed
        // Reloading resets scroll position and flickers, so only load when the HTML actually changed.
        if context.coordinator.lastHTML != htmlContent {
            let htmlData = htmlContent.data(using: .utf8)!
            webView.load(htmlData, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: "/"))
            context.coordinator.lastHTML = htmlContent
        }
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator(
            onScrollSync: onScrollSync,
            onPageHeightChanged: onPageHeightChanged
        )
    }
    
    /// Receives scroll/height/link events from the preview page.
    class Coordinator: PreviewBridgeDelegate {
        let bridge = PreviewBridge()
        var webView: WKWebView?
        /// The HTML currently shown, to skip redundant reloads.
        var lastHTML: String?
        var delegate: PreviewDelegate?
        var scriptHandler: WebViewScriptHandler?
        
        let onScrollSync: (Double) -> Void
        let onPageHeightChanged: (Double) -> Void
        
        init(
            onScrollSync: @escaping (Double) -> Void,
            onPageHeightChanged: @escaping (Double) -> Void
        ) {
            self.onScrollSync = onScrollSync
            self.onPageHeightChanged = onPageHeightChanged
            self.bridge.delegate = self
        }
        
        // MARK: - PreviewBridgeDelegate
        
        /// Reports the preview's scroll position so the editor can follow.
        func previewBridge(_ bridge: PreviewBridge, didSyncScroll scrollY: Double) {
            onScrollSync(scrollY)
        }
        
        /// Reports the preview content height.
        func previewBridge(_ bridge: PreviewBridge, didChangePageHeight height: Double) {
            onPageHeightChanged(height)
        }
        
        /// Handles link clicks; `#anchor` links scroll the page, other links are ignored.
        func previewBridge(_ bridge: PreviewBridge, didClickLink href: String) {
            if href.hasPrefix("#") {
                let elementId = String(href.dropFirst())
                // The id comes from document content: pass it as a JSON string literal, never by plain
                // interpolation, or a crafted link such as `[x](#');...//)` would run arbitrary script.
                let literal = (try? JSONEncoder().encode(elementId)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
                let jsCode = """
                document.getElementById(\(literal))?.scrollIntoView({behavior: 'smooth'});
                """
                webView?.evaluateJavaScript(jsCode)
            }
        }
        
        /// Called when the page's bridge script has loaded.
        func previewBridgeReady(_ bridge: PreviewBridge) {
            print("Preview bridge ready")
        }
    }
}

#endif

// MARK: - Preview Helper

#if DEBUG
/// Xcode canvas preview.
struct MarkdownPreviewView_Previews: PreviewProvider {
    static var previews: some View {
        let html = "<h1>Hello</h1><p>This is a <strong>test</strong> of the Markdown preview.</p>"
        
        MarkdownPreviewView(
            htmlContent: html,
            theme: .lightDefault,
            onScrollSync: { _ in },
            onPageHeightChanged: { _ in }
        )
    }
}
#endif
