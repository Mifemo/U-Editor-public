import Foundation

/// What a new or empty editor window should do when it appears (sent from the Welcome window).
enum WindowRequest: Equatable {
    /// Open a file (as a document) or a folder (as the project).
    case open(String)
    /// A new untitled document, optionally from a template.
    case newDocument(NewFileTemplate?)
    /// File ▸ New Project… (asks for a name and location).
    case newProject
    /// A new untitled document containing this text (Services menu, Shortcuts).
    case newText(String)
    /// File ▸ Open Today's Note (also Shortcuts and the Control Center control).
    case todaysNote
}

/// App-wide bookkeeping of editor windows.
enum EditorWindows {
    /// The id of the editor `WindowGroup` (for `openWindow(id:)`).
    static let sceneId = "editor"
    /// The id of the Welcome window (`Window` scene).
    static let welcomeId = "welcome"
    /// The id of the Keyboard Shortcuts window.
    static let shortcutsId = "keyboard-shortcuts"
    /// What windows that are about to open should show (a file or folder path, or nil for an empty window).
    static var pendingPaths: [String?] = []
    /// Requests for the next editor window that opens (see `dispatch`).
    static var pendingRequests: [WindowRequest] = []
    /// Set by the first editor window: it restores and saves the session.
    static var sessionOwnerClaimed = false
}

#if os(macOS)
import SwiftUI
import AppKit

extension EditorWindows {
    /// An editor window that can take a `WindowRequest`.
    struct Handler {
        let reference: WindowReference
        /// True while the window shows no document and no project.
        let isEmpty: () -> Bool
        let perform: (WindowRequest) -> Void
    }

    /// Editor windows by `ObjectIdentifier` of their `WindowReference`.
    @MainActor static var handlers: [ObjectIdentifier: Handler] = [:]
    /// Captured from any window's environment, so code outside views (the app delegate) can open an editor window.
    @MainActor static var openWindowAction: OpenWindowAction?

    @MainActor static func register(_ handler: Handler) {
        handlers[ObjectIdentifier(handler.reference)] = handler
    }

    @MainActor static func unregister(_ reference: WindowReference) {
        handlers.removeValue(forKey: ObjectIdentifier(reference))
    }

    /// Sends `request` to an empty editor window (brought to the front), or opens a new editor window for it.
    @MainActor static func dispatch(_ request: WindowRequest, openWindow: OpenWindowAction) {
        if let handler = handlers.values.first(where: { $0.reference.window != nil && $0.isEmpty() }) {
            handler.reference.window?.makeKeyAndOrderFront(nil)
            handler.perform(request)
        } else {
            pendingRequests.append(request)
            openWindow(id: sceneId)
        }
    }

    /// `dispatch(_:openWindow:)` for code outside views (app delegate, Services, App Intents). Before any window has
    /// captured the open-window action, the request waits for the first editor window.
    @MainActor static func dispatch(_ request: WindowRequest) {
        if let openWindowAction {
            dispatch(request, openWindow: openWindowAction)
        } else {
            pendingRequests.append(request)
        }
    }

    /// Opens an editor window when none exists (files opened from Finder while only the Welcome window is open).
    @MainActor static func ensureEditorWindow() {
        guard handlers.isEmpty, let openWindowAction else { return }
        openWindowAction(id: sceneId)
    }

    /// Whether the Welcome window opens at launch: the setting is on and there is no session to restore.
    static var showsWelcomeAtLaunch: Bool {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: SettingsKey.showWelcomeAtLaunch) as? Bool ?? true else { return false }
        if defaults.bool(forKey: SettingsKey.restoreTabsOnLaunch), let session = SessionStore.load() {
            let pruned = SessionStore.pruned(session)
            if pruned.projectPath != nil || !pruned.openFiles.isEmpty { return false }
        }
        return true
    }
}

/// File ▸ New Window (an empty editor window).
struct NewWindowCommand: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("New Window") {
            EditorWindows.pendingPaths.append(nil)
            openWindow(id: EditorWindows.sceneId)
        }
    }
}
#endif
