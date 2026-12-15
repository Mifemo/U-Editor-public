import SwiftUI
#if os(macOS)
import AppKit

/// Holds the `NSWindow` a SwiftUI view lives in (filled in by `WindowAccessor`).
final class WindowReference: ObservableObject {
    weak var window: NSWindow?

    /// True for the window menu commands are meant for: the key window, or the main window while a panel
    /// (Settings, an alert) is key. Menu commands are broadcast as notifications, so every editor window
    /// checks this before acting; without it, ⌘S or ⌘N acted in all open windows at once.
    var isActive: Bool {
        guard let window else { return NSApp.windows.filter(\.isVisible).count <= 1 }
        return window.isKeyWindow || window.isMainWindow
    }
}

/// Invisible view that reports its window to a `WindowReference`.
struct WindowAccessor: NSViewRepresentable {
    let reference: WindowReference

    func makeNSView(context: Context) -> NSView {
        let view = WindowTrackingView()
        view.reference = reference
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? WindowTrackingView)?.reference = reference
        if let window = nsView.window {
            reference.window = window
            WindowCloseGuard.install(on: window)
        }
    }

    private final class WindowTrackingView: NSView {
        weak var reference: WindowReference?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            reference?.window = window
            if let window { WindowCloseGuard.install(on: window) }
        }
    }
}
#endif
