import Foundation
#if os(macOS)
import AppKit

/// What an editor window tells the app about its documents, so closing the window or quitting the app can ask
/// before unsaved work is lost.
struct EditorWindowHandle {
    weak var reference: WindowReference?
    var window: NSWindow? { reference?.window }
    /// Titles of the documents with unsaved changes.
    let unsavedDocuments: () -> [String]
    /// Saves every document that has a file. Returns false when untitled documents remain (they need a save panel,
    /// which this call opens for the first of them).
    let saveAll: () -> Bool
    /// Stops what the window runs (program, debugger) before it closes.
    let shutDown: () -> Void
}

/// The editor windows that are open, by their `WindowReference`. Used on the main thread only.
final class UnsavedChangesRegistry {
    static let shared = UnsavedChangesRegistry()
    private var handles: [ObjectIdentifier: EditorWindowHandle] = [:]

    func register(_ reference: WindowReference, handle: EditorWindowHandle) {
        handles[ObjectIdentifier(reference)] = handle
    }

    func unregister(_ reference: WindowReference) {
        handles.removeValue(forKey: ObjectIdentifier(reference))
        if handles.isEmpty { AppDelegate.isEditorReady = false }
    }

    func handle(for window: NSWindow) -> EditorWindowHandle? {
        handles.values.first { $0.window === window }
    }

    var allHandles: [EditorWindowHandle] { Array(handles.values) }

    /// Asks "Save / Don't Save / Cancel" for `documents`. Returns nil for Cancel.
    static func askToSave(_ documents: [String], quitting: Bool) -> Bool? {
        let alert = NSAlert()
        alert.alertStyle = .warning
        if documents.count == 1 {
            alert.messageText = "Do you want to save the changes you made to “\(documents[0])”?"
        } else {
            alert.messageText = "You have unsaved changes in \(documents.count) documents."
            alert.informativeText = documents.prefix(12).joined(separator: ", ") + (documents.count > 12 ? ", …" : "") + "\n\n"
        }
        alert.informativeText += "Your changes will be lost if you don’t save them."
        alert.addButton(withTitle: documents.count == 1 ? "Save" : "Save All")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: quitting ? "Quit Without Saving" : "Don’t Save").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertThirdButtonReturn: return false
        default: return nil
        }
    }

    /// Whether `window` may close: asks about its unsaved documents and saves them on request.
    func windowShouldClose(_ window: NSWindow) -> Bool {
        guard let handle = handle(for: window) else { return true }
        let unsaved = handle.unsavedDocuments()
        if !unsaved.isEmpty {
            guard let save = Self.askToSave(unsaved, quitting: false) else { return false }
            if save, !handle.saveAll() { return false }
        }
        handle.shutDown()
        return true
    }

    /// Whether the app may quit: one question for the unsaved documents of all windows.
    func applicationShouldTerminate() -> NSApplication.TerminateReply {
        let all = allHandles
        let unsaved = all.flatMap { $0.unsavedDocuments() }
        if !unsaved.isEmpty {
            guard let save = Self.askToSave(unsaved, quitting: true) else { return .terminateCancel }
            if save {
                for handle in all where !handle.unsavedDocuments().isEmpty {
                    if !handle.saveAll() {
                        handle.window?.makeKeyAndOrderFront(nil)
                        return .terminateCancel
                    }
                }
            }
        }
        all.forEach { $0.shutDown() }
        return .terminateNow
    }
}

/// Sits in front of SwiftUI's window delegate to ask before a window with unsaved changes closes; every other
/// delegate message goes to SwiftUI's delegate unchanged.
final class WindowCloseGuard: NSObject, NSWindowDelegate {
    /// SwiftUI's delegate (kept strongly: the window only holds its delegate weakly).
    private(set) var original: NSWindowDelegate?

    init(original: NSWindowDelegate?) {
        self.original = original
    }

    /// Installs the guard on `window` unless it is already there.
    static func install(on window: NSWindow) {
        if window.delegate is WindowCloseGuard { return }
        let guardDelegate = WindowCloseGuard(original: window.delegate)
        objc_setAssociatedObject(window, &associationKey, guardDelegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        window.delegate = guardDelegate
    }

    private static var associationKey: UInt8 = 0

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard UnsavedChangesRegistry.shared.windowShouldClose(sender) else { return false }
        return original?.windowShouldClose?(sender) ?? true
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let original, original.responds(to: aSelector) { return original }
        return super.forwardingTarget(for: aSelector)
    }
}
#endif
