import Foundation
import WebKit

/// Message types sent from JavaScript to Swift
enum PreviewBridgeMessage: String {
    case syncScroll = "syncScroll"
    case requestTheme = "requestTheme"
    case linkClicked = "linkClicked"
    case imageLoaded = "imageLoaded"
    case pageHeightChanged = "pageHeightChanged"
}

/// JavaScript code injected into WKWebView for preview synchronization
struct PreviewBridgeScript {
    static let bridgeCode = """
    (function() {
        if (window.webkit === undefined) {
            window.webkit = {};
        }
        
        // Initialize bridge
        window.previewBridge = {
            isReady: true,
            scrollMultiplier: 1.0,
            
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
                
                // Update accent colors in links
                const style = document.getElementById('theme-style');
                if (style) {
                    style.remove();
                }
                
                const themeStyle = document.createElement('style');
                themeStyle.id = 'theme-style';
                themeStyle.textContent = `
                    a { color: ${theme.accentColor}; }
                    a:visited { color: ${theme.accentColor}; opacity: 0.7; }
                    a:hover { text-decoration: underline; }
                `;
                document.head.appendChild(themeStyle);
            },
            
            // Scroll to specific position
            scrollToPosition: function(scrollY) {
                window.scrollTo(0, scrollY);
            },
            
            // Get current document height
            getContentHeight: function() {
                return document.documentElement.scrollHeight;
            },
            
            // Handle image loading
            onImageLoad: function() {
                this.syncScroll();
            },
            
            // Update preview HTML
            updatePreview: function(html, theme) {
                const container = document.getElementById('preview-container');
                if (container) {
                    container.innerHTML = html;
                }
                
                if (theme) {
                    this.setTheme(theme);
                }
                
                // Re-attach event listeners
                this.attachEventListeners();
                
                // Notify Swift of update
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
                    window.webkit.messageHandlers.bridge.postMessage({
                        action: "pageHeightChanged",
                        height: document.documentElement.scrollHeight
                    });
                }
            },
            
            // Attach scroll and other event listeners
            attachEventListeners: function() {
                window.addEventListener('scroll', function() {
                    window.previewBridge.syncScroll();
                }, { passive: true });
                
                // Listen for images to load
                const images = document.querySelectorAll('img');
                images.forEach(function(img) {
                    img.addEventListener('load', function() {
                        window.previewBridge.onImageLoad();
                    });
                });
                
                // Listen for link clicks
                const links = document.querySelectorAll('a[href^="#"]');
                links.forEach(function(link) {
                    link.addEventListener('click', function(e) {
                        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
                            window.webkit.messageHandlers.bridge.postMessage({
                                action: "linkClicked",
                                href: this.getAttribute('href')
                            });
                        }
                    });
                });
            }
        };
        
        // Initial setup
        window.previewBridge.attachEventListeners();
        
        // Notify Swift that bridge is ready
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bridge) {
            window.webkit.messageHandlers.bridge.postMessage({
                action: "bridgeReady"
            });
        }
    })();
    """
    
    /// Default HTML template for preview rendering
    static func htmlTemplate(
        content: String,
        theme: PreviewTheme,
        styleCSS: String = ""
    ) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                * {
                    margin: 0;
                    padding: 0;
                    box-sizing: border-box;
                }
                
                html {
                    background-color: \(theme.backgroundColor);
                    color: \(theme.textColor);
                }
                
                body {
                    background-color: \(theme.backgroundColor);
                    color: \(theme.textColor);
                    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif, "Apple Color Emoji", "Segoe UI Emoji", "Noto Color Emoji";
                    font-size: 16px;
                    line-height: 1.6;
                    padding: 20px;
                    max-width: 900px;
                    margin: 0 auto;
                }
                
                h1, h2, h3, h4, h5, h6 {
                    margin-top: 1.2em;
                    margin-bottom: 0.6em;
                    font-weight: 600;
                }
                
                h1 { font-size: 2em; }
                h2 { font-size: 1.7em; }
                h3 { font-size: 1.4em; }
                h4 { font-size: 1.2em; }
                h5 { font-size: 1.1em; }
                h6 { font-size: 1em; }
                
                p {
                    margin-bottom: 1em;
                }
                
                a {
                    color: \(theme.accentColor);
                    text-decoration: none;
                }
                
                a:hover {
                    text-decoration: underline;
                }
                
                a:visited {
                    opacity: 0.7;
                }
                
                code {
                    background-color: \(theme.mode == .dark ? "#2d2d2d" : "#f5f5f5");
                    padding: 0.2em 0.4em;
                    border-radius: 3px;
                    font-family: 'Monaco', 'Menlo', 'Ubuntu Mono', monospace;
                    font-size: 0.9em;
                }
                
                pre {
                    background-color: \(theme.mode == .dark ? "#1e1e1e" : "#f8f8f8");
                    border-left: 4px solid \(theme.accentColor);
                    padding: 12px;
                    border-radius: 4px;
                    overflow-x: auto;
                    margin-bottom: 1em;
                }
                
                pre code {
                    background-color: transparent;
                    padding: 0;
                    border-radius: 0;
                }
                
                blockquote {
                    border-left: 4px solid \(theme.accentColor);
                    padding-left: 16px;
                    margin-left: 0;
                    margin-right: 0;
                    margin-bottom: 1em;
                    opacity: 0.8;
                }
                
                ul, ol {
                    margin-left: 2em;
                    margin-bottom: 1em;
                }
                
                li {
                    margin-bottom: 0.5em;
                }
                
                img {
                    max-width: 100%;
                    height: auto;
                    border-radius: 4px;
                    margin: 1em 0;
                }
                
                table {
                    border-collapse: collapse;
                    width: 100%;
                    margin-bottom: 1em;
                }
                
                th, td {
                    border: 1px solid \(theme.mode == .dark ? "#444" : "#ddd");
                    padding: 12px;
                    text-align: left;
                }
                
                th {
                    background-color: \(theme.mode == .dark ? "#2d2d2d" : "#f5f5f5");
                    font-weight: 600;
                }
                
                tr:nth-child(even) {
                    background-color: \(theme.mode == .dark ? "#1a1a1a" : "#fafafa");
                }
                
                hr {
                    border: none;
                    border-top: 1px solid \(theme.mode == .dark ? "#444" : "#ddd");
                    margin: 2em 0;
                }
                
                \(styleCSS)
            </style>
        </head>
        <body>
            <div id="preview-container">
                \(content)
            </div>
            <script>
                \(bridgeCode)
            </script>
        </body>
        </html>
        """
    }
}

/// Delegate protocol for preview bridge callbacks
protocol PreviewBridgeDelegate: AnyObject {
    func previewBridge(_ bridge: PreviewBridge, didSyncScroll scrollY: Double)
    func previewBridge(_ bridge: PreviewBridge, didChangePageHeight height: Double)
    func previewBridge(_ bridge: PreviewBridge, didClickLink href: String)
    func previewBridgeReady(_ bridge: PreviewBridge)
}

/// Manages communication between WKWebView and Swift code
class PreviewBridge: NSObject {
    weak var delegate: PreviewBridgeDelegate?
    
    /// Handle messages from JavaScript
    func handleMessage(_ message: [String: Any]) {
        guard let action = message["action"] as? String else { return }
        
        switch action {
        case PreviewBridgeMessage.syncScroll.rawValue:
            if let scrollY = message["scrollY"] as? Double {
                delegate?.previewBridge(self, didSyncScroll: scrollY)
            }
            
        case PreviewBridgeMessage.pageHeightChanged.rawValue:
            if let height = message["height"] as? Double {
                delegate?.previewBridge(self, didChangePageHeight: height)
            }
            
        case PreviewBridgeMessage.linkClicked.rawValue:
            if let href = message["href"] as? String {
                delegate?.previewBridge(self, didClickLink: href)
            }
            
        case "bridgeReady":
            delegate?.previewBridgeReady(self)
            
        default:
            break
        }
    }
}

// MARK: - WKWebView Script Message Handler

/// Receives `window.webkit.messageHandlers.bridge` messages from the preview page and forwards them to the delegate.
class WebViewScriptHandler: NSObject, WKScriptMessageHandler {
    weak var bridge: PreviewBridge?
    
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] {
            bridge?.handleMessage(body)
        }
    }
}
