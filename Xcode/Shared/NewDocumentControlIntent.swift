import AppIntents
#if UEDITOR_APP
import UEditorKit
#endif

/// The action of the "New Document" control (Control Center, menu bar). It is compiled into the app and the controls
/// extension; because it opens the app, the system performs it in the app, where `IntentBridge` exists.
struct NewDocumentControlIntent: AppIntent {
    static let title: LocalizedStringResource = "New U-Editor Document"
    static let description = IntentDescription("Opens U-Editor with a new document.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if UEDITOR_APP
        IntentBridge.newDocument()
        #endif
        return .result()
    }
}

/// The action of the "Today's Note" control: opens (or creates) the daily note in U-Editor.
struct TodaysNoteControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today’s Note"
    static let description = IntentDescription("Opens today’s daily note in U-Editor.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if UEDITOR_APP
        IntentBridge.openTodaysNote()
        #endif
        return .result()
    }
}
