import WebKit
import Foundation

/// Delegate for handling WKWebView callbacks
class PreviewDelegate: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    weak var scriptHandler: WebViewScriptHandler?
    var onPageLoadFinished: (() -> Void)?
    var onNavigationFailed: ((Error) -> Void)?
    
    // MARK: - WKNavigationDelegate
    
    func webView(
        _ webView: WKWebView,
        didStartProvisionalNavigation navigation: WKNavigation!
    ) {
        // Preview page started loading
    }
    
    func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation!
    ) {
        // Page finished loading - inject bridge script
        let bridgeScript = """
        (function() {
            if (window.webkit === undefined) {
                window.webkit = {};
            }
            
            // Initialize bridge
            window.previewBridge = {
                isReady: true,
                
                // Send scroll position to Swift
                syncScroll: function() {
                    const scrollY = window.scrollY || document.documentElement.scrollTop;
                    const totalHeight = document.documentElement.scrollHeight - window.innerHeight;
                    
                    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
                        window.webkit.messageHandlers.bridge.postMessage({
                            action: "syncScroll",
                            scrollY: scrollY,
                            totalHeight: totalHeight,
                            currentHeight: window.innerHeight
                        });
                    }
                },
                
                // Update theme colors
                setTheme: function(theme) {
                    const root = document.documentElement;
                    root.style.backgroundColor = theme.backgroundColor;
                    root.style.color = theme.textColor;
                    document.body.style.backgroundColor = theme.backgroundColor;
                    document.body.style.color = theme.textColor;
                },
                
                // Scroll to position
                scrollToPosition: function(scrollY) {
                    window.scrollTo(0, scrollY);
                },
                
                // Get content height
                getContentHeight: function() {
                    return document.documentElement.scrollHeight;
                },
                
                // Attach event listeners
                attachEventListeners: function() {
                    window.addEventListener('scroll', function() {
                        window.previewBridge.syncScroll();
                    }, { passive: true });
                }
            };
            
            window.previewBridge.attachEventListeners();
            
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
                window.webkit.messageHandlers.bridge.postMessage({
                    action: "bridgeReady"
                });
            }
        })();
        """
        
        webView.evaluateJavaScript(bridgeScript) { _, error in
            if let error = error {
                print("Error injecting bridge script: \(error)")
            }
        }
        
        onPageLoadFinished?()
    }
    
    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        onNavigationFailed?(error)
    }
    
    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        onNavigationFailed?(error)
    }
    
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // Only allow certain URLs to be loaded
        if let url = navigationAction.request.url {
            // Allow local HTML (data: URLs), file:// URLs for PDFs, and http(s)
            if url.scheme == "data" || url.scheme == "file" || url.scheme == "http" || url.scheme == "https" {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        } else {
            decisionHandler(.allow)
        }
    }
    
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        // Allow all responses
        decisionHandler(.allow)
    }
    
    // MARK: - WKUIDelegate
    
    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        // Handle alert dialogs from JS
        print("Preview JS Alert: \(message)")
        completionHandler()
    }
    
    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        // Handle confirm dialogs - by default, return false (cancel)
        print("Preview JS Confirm: \(message)")
        completionHandler(false)
    }
    
    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        // Handle input prompts - return nil (cancel)
        print("Preview JS Prompt: \(prompt)")
        completionHandler(nil)
    }
    
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Don't open new windows from preview
        return nil
    }
    
    // MARK: - WKScriptMessageHandler
    
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        scriptHandler?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - WebView Configuration Helper

/// Factory for the preview's `WKWebViewConfiguration`: JavaScript is disabled unless `allowScripts` is set and the
/// `bridge` message handler is installed for communication with Swift.
struct PreviewWebViewConfiguration {
    /// Create a configured WKWebViewConfiguration for secure preview rendering
    static func secureConfiguration(
        allowScripts: Bool = false,
        allowExternalResources: Bool = false
    ) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        
        // Disable dangerous features
        config.defaultWebpagePreferences.allowsContentJavaScript = allowScripts
        
        // User content controller for message passing
        let userContentController = WKUserContentController()
        
        // Add message handlers for bridge communication
        let scriptHandler = WebViewScriptHandler()
        userContentController.add(scriptHandler, name: "bridge")
        
        config.userContentController = userContentController
        
        // Media playback settings
        config.mediaTypesRequiringUserActionForPlayback = [.audio, .video]
        
        return config
    }
    
    /// Create a permissive configuration (for trust-worthy content)
    static func permissiveConfiguration() -> WKWebViewConfiguration {
        let config = secureConfiguration(allowScripts: true, allowExternalResources: true)
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        return config
    }
}
