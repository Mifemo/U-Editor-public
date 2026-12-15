import AppIntents
import UEditorKit
import UniformTypeIdentifiers

/// Opens a recent document in U-Editor.
struct OpenDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Document"
    static let description = IntentDescription("Opens a recent document in U-Editor.")
    static let openAppWhenRun = true

    @Parameter(title: "Document")
    var document: DocumentEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$document)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(path: document.id)
        return .result()
    }
}

/// Opens any text file in U-Editor.
struct OpenFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Open File"
    static let description = IntentDescription("Opens a file in U-Editor.")
    static let openAppWhenRun = true

    @Parameter(title: "File", supportedContentTypes: [.text, .sourceCode, .data])
    var file: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$file) in U-Editor")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let url = file.fileURL {
            IntentBridge.open(path: url.path)
        } else {
            IntentBridge.newDocument(text: String(decoding: file.data, as: UTF8.self))
        }
        return .result()
    }
}

/// Opens a recent project folder.
struct OpenProjectIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Project"
    static let description = IntentDescription("Opens a recent project folder in U-Editor.")
    static let openAppWhenRun = true

    @Parameter(title: "Project")
    var project: ProjectEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open project \(\.$project)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(path: project.id)
        return .result()
    }
}

/// Creates a new untitled document, optionally with text.
struct NewDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "New Document"
    static let description = IntentDescription("Creates a new document in U-Editor, optionally with text.")
    static let openAppWhenRun = true

    @Parameter(title: "Text")
    var text: String?

    static var parameterSummary: some ParameterSummary {
        Summary("New document with \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.newDocument(text: text)
        return .result()
    }
}

/// Appends text to a document without opening U-Editor (a quick note, a log line).
struct AppendToDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "Append to Document"
    static let description = IntentDescription("Adds text at the end of a document.")

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Document")
    var document: DocumentEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Append \(\.$text) to \(\.$document)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try IntentBridge.append(text, toFileAt: document.id)
        return .result(dialog: "Added to \(document.name).")
    }
}

/// Opens (or creates) today's daily note.
struct OpenTodaysNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today’s Note"
    static let description = IntentDescription("Opens today’s daily note in U-Editor, created from your template.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.openTodaysNote()
        return .result()
    }
}

/// Phrases for Siri and Spotlight; the actions also appear in the Shortcuts app.
struct UEditorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NewDocumentIntent(), phrases: [
            "New document in \(.applicationName)",
            "Create a \(.applicationName) document",
        ], shortTitle: "New Document", systemImageName: "doc.badge.plus")
        AppShortcut(intent: OpenDocumentIntent(), phrases: [
            "Open \(\.$document) in \(.applicationName)",
            "Open a document in \(.applicationName)",
        ], shortTitle: "Open Document", systemImageName: "doc.text")
        AppShortcut(intent: OpenProjectIntent(), phrases: [
            "Open project \(\.$project) in \(.applicationName)",
            "Open a project in \(.applicationName)",
        ], shortTitle: "Open Project", systemImageName: "folder")
        AppShortcut(intent: OpenTodaysNoteIntent(), phrases: [
            "Open today’s note in \(.applicationName)",
            "Daily note in \(.applicationName)",
        ], shortTitle: "Today’s Note", systemImageName: "calendar")
        AppShortcut(intent: AppendToDocumentIntent(), phrases: [
            "Append to \(\.$document) in \(.applicationName)",
            "Add a note in \(.applicationName)",
        ], shortTitle: "Append to Document", systemImageName: "text.append")
    }
}
