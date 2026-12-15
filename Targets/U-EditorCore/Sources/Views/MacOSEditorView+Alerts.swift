import SwiftUI
#if os(macOS)
import AppKit

extension MacOSEditorView {
    /// Posts a notification for the editor of this window (its focused pane, or the primary pane), not for every
    /// editor of the app.
    func postToEditor(_ name: Notification.Name, _ object: Any? = nil) {
        var info: [AnyHashable: Any] = [:]
        if let window = windowReference.window { info[SyntaxTextView.targetWindowKey] = window }
        NotificationCenter.default.post(name: name, object: object, userInfo: info)
    }

    /// Reports an error the user must see: in the console, and as a sheet on this window (the console is hidden in
    /// Document mode). `message` names what failed; `detail` says why or what to do.
    func showErrorAlert(_ message: String, detail: String = "") {
        consoleOutput.append("❌ " + message + (detail.isEmpty ? "" : " — " + detail))
        Alerts.showError(message, message: detail, in: windowReference.window)
    }
}
#endif
