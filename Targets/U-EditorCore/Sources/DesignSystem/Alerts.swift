import SwiftUI
#if os(macOS)
import AppKit

/// Alerts as the HIG describes them: a title that says what happens, informative text, specific button titles,
/// window-modal (a sheet on the document window) whenever there is a window, and a destructive button that is
/// never the default (Return does not trigger it; Escape cancels).
@MainActor
enum Alerts {
    /// Asks before a destructive action. `completion(true)` when the person confirmed.
    static func confirmDestructive(_ title: String, message: String, actionTitle: String,
                                   in window: NSWindow? = NSApp.keyWindow, completion: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let action = alert.addButton(withTitle: actionTitle)
        action.hasDestructiveAction = true
        action.keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        present(alert, in: window) { completion($0 == .alertFirstButtonReturn) }
    }

    /// Asks before a destructive action and waits for the answer (for code paths that must decide synchronously).
    /// Same rules as `confirmDestructive`: the destructive button is red and not the default; Escape cancels.
    static func confirmDestructiveNow(_ title: String, message: String, actionTitle: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let action = alert.addButton(withTitle: actionTitle)
        action.hasDestructiveAction = true
        action.keyEquivalent = ""
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Asks before a non-destructive action (the action button is the default). `completion(true)` when confirmed.
    static func confirm(_ title: String, message: String, actionTitle: String,
                        in window: NSWindow? = NSApp.keyWindow, completion: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: actionTitle)
        let cancel = alert.addButton(withTitle: "Cancel")
        cancel.keyEquivalent = "\u{1b}"
        present(alert, in: window) { completion($0 == .alertFirstButtonReturn) }
    }

    /// Reports a problem with an OK button.
    static func showError(_ title: String, message: String = "", in window: NSWindow? = NSApp.keyWindow) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        present(alert, in: window) { _ in }
    }

    /// Shows `alert` as a sheet on `window`, or app-modal without a usable window. HIG: one sheet at a time, so
    /// while the window already shows a sheet the alert is app-modal instead of being dropped.
    static func present(_ alert: NSAlert, in window: NSWindow?, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard let window, window.isVisible, window.attachedSheet == nil else {
            completion(alert.runModal())
            return
        }
        alert.beginSheetModal(for: window, completionHandler: completion)
    }
}
#endif
