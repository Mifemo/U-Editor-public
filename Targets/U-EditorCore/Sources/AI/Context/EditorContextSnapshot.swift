import Foundation

/// An immutable copy of what the editor currently shows, handed to the chat so it can attach context
/// automatically (see `DefaultContextBuilder`).
struct EditorContextSnapshot: ContextEditorState {
    var currentFile: URL?
    var selectedText: String?
    var projectRoot: URL?
    var openFiles: [URL]
    var currentFileContent: String?
    var currentLanguage: String?
    var selectedLineRange: ClosedRange<Int>?
}
