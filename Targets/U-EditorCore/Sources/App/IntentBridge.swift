import Foundation
#if os(macOS)
import AppKit

/// The app's actions for App Intents (Shortcuts, Spotlight, Siri), the Services menu and Handoff. The intents live in
/// the Xcode app target and call only this API.
public enum IntentBridge {
    /// Recently opened documents that still exist, newest first.
    public static var recentDocuments: [String] { RecentItemsStore.shared.existingFiles }
    /// Recently opened project folders that still exist, newest first.
    public static var recentProjects: [String] { RecentItemsStore.shared.existingProjects }

    /// Opens a file as a document or a folder as the project, in an empty window or a new one.
    @MainActor public static func open(path: String) {
        NSApp.activate()
        EditorWindows.dispatch(.open(path))
    }

    /// Opens a new untitled document, with `text` if given.
    @MainActor public static func newDocument(text: String? = nil) {
        NSApp.activate()
        if let text, !text.isEmpty {
            EditorWindows.dispatch(.newText(text))
        } else {
            EditorWindows.dispatch(.newDocument(nil))
        }
    }

    /// Opens today's daily note (created from the template when needed).
    @MainActor public static func openTodaysNote() {
        NSApp.activate()
        EditorWindows.dispatch(.todaysNote)
    }

    public enum AppendError: LocalizedError {
        case notAFile(String)

        public var errorDescription: String? {
            switch self {
            case .notAFile(let path): return "“\((path as NSString).lastPathComponent)” isn’t a text file."
            }
        }
    }

    /// Appends `text` to the file at `path` on disk (open windows reload it). Creates the file if it doesn't exist.
    public static func append(_ text: String, toFileAt path: String) throws {
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        guard !isFolder.boolValue else { throw AppendError.notAFile(path) }
        let existing = exists ? try String(contentsOfFile: path, encoding: .utf8) : ""
        try appending(text, to: existing).write(toFile: path, atomically: true, encoding: .utf8)
    }

    /// `existing` followed by `text` on a new line, ending with a newline.
    static func appending(_ text: String, to existing: String) -> String {
        let addition = text.hasSuffix("\n") ? text : text + "\n"
        if existing.isEmpty { return addition }
        return existing + (existing.hasSuffix("\n") ? "" : "\n") + addition
    }
}

/// The Services menu ("Open in U-Editor", "New U-Editor Document with Selection"; see `NSServices` in Info.plist).
final class ServicesProvider: NSObject {
    @objc func openFromService(_ pasteboard: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        var paths = urls.map(\.path)
        if paths.isEmpty, let text = pasteboard.string(forType: .string) {
            // A path in the selected text ("~/notes/todo.md").
            let path = (text.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
            if FileManager.default.fileExists(atPath: path) { paths = [path] }
        }
        guard !paths.isEmpty else {
            error.pointee = "Select a file or a file path to open in U-Editor." as NSString
            return
        }
        MainActor.assumeIsolated {
            for path in paths { IntentBridge.open(path: path) }
        }
    }

    @objc func newDocumentFromService(_ pasteboard: NSPasteboard, userData: String?,
                                      error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            error.pointee = "Select some text to put in the new document." as NSString
            return
        }
        MainActor.assumeIsolated { IntentBridge.newDocument(text: text) }
    }
}

/// The `NSUserActivity` an editor window advertises for Handoff (listed in `NSUserActivityTypes`).
enum HandoffActivity {
    static let editing = "com.mifemo.ueditor.editing"
    static let pathKey = "path"
}
#endif
