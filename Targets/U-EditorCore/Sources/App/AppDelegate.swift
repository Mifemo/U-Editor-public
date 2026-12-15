import Foundation
#if os(macOS)
import AppKit
import CoreSpotlight

/// Receives files and folders opened from Finder, the Dock icon or `open -a U-Editor path` and hands them to the
/// active editor window (`.ueOpenURLs`). URLs that arrive before any window is ready are kept in `pendingURLs`.
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var pendingURLs: [URL] = []
    /// Set by the first editor window once its observers are registered.
    static var isEditorReady = false

    func application(_ application: NSApplication, open urls: [URL]) {
        deliver(urls)
    }

    /// Spotlight results (`SpotlightIndexer`) and Handoff from another Mac open the document.
    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        let path: String?
        switch userActivity.activityType {
        case CSSearchableItemActionType:
            path = userActivity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        case HandoffActivity.editing:
            path = userActivity.userInfo?[HandoffActivity.pathKey] as? String
        default:
            path = nil
        }
        guard let path, FileManager.default.fileExists(atPath: path) else { return false }
        deliver([URL(fileURLWithPath: path)])
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        true
    }

    /// Asks about unsaved documents of all windows, and stops running programs and debuggers.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        UnsavedChangesRegistry.shared.applicationShouldTerminate()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // AppKit's automatic window tabs would take ⇧⌘T (Reopen Closed Tab) and add a confusing second tab bar.
        NSWindow.allowsAutomaticWindowTabbing = false
        // Settings › Appearance applies to the whole app, not just the editor windows.
        AppAppearance.applyStored()
        NSApp.servicesProvider = servicesProvider
        NSUpdateDynamicServices()
        appearanceObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppAppearance.applyStored() }
        }
    }

    private var appearanceObserver: NSObjectProtocol?
    private let servicesProvider = ServicesProvider()

    private func deliver(_ urls: [URL]) {
        if Self.isEditorReady {
            NotificationCenter.default.post(name: .ueOpenURLs, object: urls)
        } else {
            Self.pendingURLs.append(contentsOf: urls)
            // Only the Welcome window (or no window) is open: open an editor window, which takes the URLs.
            MainActor.assumeIsolated { EditorWindows.ensureEditorWindow() }
        }
    }

    /// URLs that arrived before the editor was ready (taken once).
    static func takePendingURLs() -> [URL] {
        defer { pendingURLs.removeAll() }
        return pendingURLs
    }
}
#endif
