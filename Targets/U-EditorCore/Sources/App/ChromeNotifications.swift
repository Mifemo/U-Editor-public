import Foundation

extension Notification.Name {
    static let ueNewFile = Notification.Name("ueNewFile")
    static let ueOpenFile = Notification.Name("ueOpenFile")
    static let ueNewFolder = Notification.Name("ueNewFolder")
    static let ueOpenFolder = Notification.Name("ueOpenFolder")
    static let ueDuplicateFile = Notification.Name("ueDuplicateFile")
    static let ueSaveFile = Notification.Name("ueSaveFile")
    static let ueSaveAll = Notification.Name("ueSaveAll")
    static let ueSaveFileAs = Notification.Name("ueSaveFileAs")
    static let ueFind = Notification.Name("ueFind")
    static let ueFindNext = Notification.Name("ueFindNext")
    static let ueFindPrevious = Notification.Name("ueFindPrevious")
    static let ueUseSelectionForFind = Notification.Name("ueUseSelectionForFind")
    static let ueReplace = Notification.Name("ueReplace")
    static let ueIncreaseFontSize = Notification.Name("ueIncreaseFontSize")
    static let ueDecreaseFontSize = Notification.Name("ueDecreaseFontSize")
    static let ueResetFontSize = Notification.Name("ueResetFontSize")
    static let ueToggleFileTree = Notification.Name("ueToggleFileTree")
    static let ueToggleConsole = Notification.Name("ueToggleConsole")
    static let ueTogglePreview = Notification.Name("ueTogglePreview")
    static let ueSetTheme = Notification.Name("ueSetTheme")
    static let ueExportPDF = Notification.Name("ueExportPDF")
    static let ueExportDocument = Notification.Name("ueExportDocument")
    static let ueShowTextStatistics = Notification.Name("ueShowTextStatistics")
    /// Editor ▸ Show as Table: the document's delimited text as an editable grid.
    static let ueShowAsTable = Notification.Name("ueShowAsTable")
    /// Format ▸ LaTeX. Object: `symbol:<command>`, `markup:<name>`, `forward` or `wordCount`.
    static let ueLaTeXCommand = Notification.Name("ueLaTeXCommand")
    static let ueFormatDocument = Notification.Name("ueFormatDocument")
    static let ueReloadPreview = Notification.Name("ueReloadPreview")
    static let uePreviewZoomIn = Notification.Name("uePreviewZoomIn")
    static let uePreviewZoomOut = Notification.Name("uePreviewZoomOut")
    static let uePreviewResetZoom = Notification.Name("uePreviewResetZoom")
    static let ueScrollToLine = Notification.Name("ueScrollToLine")
    /// Object: `NSRange` (UTF-16) to select and scroll into view in the editor.
    static let ueToggleBreakpoint = Notification.Name("ueToggleBreakpoint")
    static let ueStartDebugging = Notification.Name("ueStartDebugging")
    static let ueStopDebugging = Notification.Name("ueStopDebugging")
    static let ueDebugContinue = Notification.Name("ueDebugContinue")
    static let ueDebugStepOver = Notification.Name("ueDebugStepOver")
    static let ueDebugStepIn = Notification.Name("ueDebugStepIn")
    static let ueDebugStepOut = Notification.Name("ueDebugStepOut")
    static let ueGoToLine = Notification.Name("ueGoToLine")
    static let ueSelectRange = Notification.Name("ueSelectRange")
    static let ueShowHover = Notification.Name("ueShowHover")
    static let ueQuickOpen = Notification.Name("ueQuickOpen")
    static let ueShowCompletions = Notification.Name("ueShowCompletions")
    static let ueSymbolSearch = Notification.Name("ueSymbolSearch")
    static let ueCodeActions = Notification.Name("ueCodeActions")
    /// Object: `String` to insert at the editor's caret (replaces the selection; undoable).
    static let ueInsertText = Notification.Name("ueInsertText")
    /// Edit ▸ Paste as Markdown (handled by the focused editor).
    static let uePasteAsMarkdown = Notification.Name("uePasteAsMarkdown")
    /// Object: the signature text (Markdown) to show above the caret.
    static let ueShowSignature = Notification.Name("ueShowSignature")
    /// Prints the editor's text with syntax colors and line numbers.
    static let uePrintSource = Notification.Name("uePrintSource")
    static let ueToggleComment = Notification.Name("ueToggleComment")
    static let ueDuplicateLine = Notification.Name("ueDuplicateLine")
    static let ueMoveLineUp = Notification.Name("ueMoveLineUp")
    static let ueMoveLineDown = Notification.Name("ueMoveLineDown")
    static let ueRefreshFileTree = Notification.Name("ueRefreshFileTree")
    static let ueCloseTab = Notification.Name("ueCloseTab")
    static let ueToggleChat = Notification.Name("ueToggleChat")
    /// Object: `[URL]` of files/folders to open (Finder, Dock, drag and drop, Open Recent).
    static let ueOpenURLs = Notification.Name("ueOpenURLs")
    static let ueShowStartScreen = Notification.Name("ueShowStartScreen")
    /// Posted when an editor window appears (the Welcome window closes itself).
    static let ueEditorWindowDidOpen = Notification.Name("ueEditorWindowDidOpen")
    static let ueNewFromTemplate = Notification.Name("ueNewFromTemplate")
    static let ueNewProject = Notification.Name("ueNewProject")
    /// Object: `String` raw value of `MacOSEditorView.WorkspaceMode` ("document" / "project").
    static let ueSetWorkspaceMode = Notification.Name("ueSetWorkspaceMode")
    static let ueCloseProject = Notification.Name("ueCloseProject")
    static let ueImportDocument = Notification.Name("ueImportDocument")
    static let uePrint = Notification.Name("uePrint")
    static let ueFindInProject = Notification.Name("ueFindInProject")
    static let ueCommandPalette = Notification.Name("ueCommandPalette")
    /// Object: `EditorAIAction.rawValue` (Editor ▸ AI).
    static let ueAIAction = Notification.Name("ueAIAction")
    static let ueTranslateSelection = Notification.Name("ueTranslateSelection")
    static let ueTranscribeAudio = Notification.Name("ueTranscribeAudio")
    static let ueShareDocument = Notification.Name("ueShareDocument")
    static let ueLocalHistory = Notification.Name("ueLocalHistory")
    static let ueFileHistory = Notification.Name("ueFileHistory")
    static let ueMergeEditor = Notification.Name("ueMergeEditor")
    static let ueFindReferences = Notification.Name("ueFindReferences")
    static let ueRunTask = Notification.Name("ueRunTask")
    /// Object: "show", "build", "buildAndRun", "composeUp", "composeDown", "reopenInContainer", "terminalInContainer",
    /// "reopenLocally" or "stopDevContainer" (Product ▸ Docker).
    static let ueDockerCommand = Notification.Name("ueDockerCommand")
    /// Object: "sendLine", "sendChunk", "sendFile", "start", "show", "scratch:<language id>" or "notebook:<show/runCell/runCellRepl/runAll/render>" (Editor ▸ Send to REPL, File ▸ New Scratch File).
    static let ueReplCommand = Notification.Name("ueReplCommand")
    /// Object: "show", "runSQL", "explainSQL", "sendHTTP" or "results" (Product ▸ Data).
    static let ueDataCommand = Notification.Name("ueDataCommand")
    /// Object: "show", "check", "xcodeBuild", "xcodeTest" or "xcodeClean" (Product ▸ Packages).
    static let ueDependencyCommand = Notification.Name("ueDependencyCommand")
    /// Object: "gcode", "sdef" or "copybook" (Product ▸ Specialty Tools).
    static let ueNicheCommand = Notification.Name("ueNicheCommand")
    static let ueTodaysNote = Notification.Name("ueTodaysNote")
    /// Object: [target, heading] of a wiki-link clicked in the preview.
    static let ueOpenWikiLink = Notification.Name("ueOpenWikiLink")
    static let ueEditBreakpoint = Notification.Name("ueEditBreakpoint")
    /// Object: "toggle", "next", "previous", "list" or "clear".
    static let ueBookmark = Notification.Name("ueBookmark")
    /// Navigate ▸ Switch Between Header and Source.
    static let ueSwitchHeaderSource = Notification.Name("ueSwitchHeaderSource")
    static let ueEditUserSnippets = Notification.Name("ueEditUserSnippets")
    static let ueRenameSymbol = Notification.Name("ueRenameSymbol")
    static let ueJumpToDefinition = Notification.Name("ueJumpToDefinition")
    /// Object: `LanguageServerCommand.rawValue` (peek, hierarchies, organize imports, fix all).
    static let ueLanguageServerCommand = Notification.Name("ueLanguageServerCommand")
    /// Object: "saved", "clipboard" or "file".
    static let ueCompare = Notification.Name("ueCompare")
    /// Object: "next", "previous", "reopen" or "1"…"9" (9 = last tab).
    static let ueTabCommand = Notification.Name("ueTabCommand")
    /// Object: "sideBySide", "stacked" or "none".
    static let ueSplitEditor = Notification.Name("ueSplitEditor")
    static let ueRunConfiguration = Notification.Name("ueRunConfiguration")
    /// Object: `String` raw value of `MacOSEditorView.EditorLayout`.
    static let ueSetEditorLayout = Notification.Name("ueSetEditorLayout")
    static let ueToggleFocusMode = Notification.Name("ueToggleFocusMode")
    static let ueToggleOutline = Notification.Name("ueToggleOutline")
    static let ueDetachPreview = Notification.Name("ueDetachPreview")
    static let ueBuild = Notification.Name("ueBuild")
    static let ueRun = Notification.Name("ueRun")
    static let ueStop = Notification.Name("ueStop")
    static let ueTest = Notification.Name("ueTest")
    /// Object: "vim" or "nvim". Opens the file in that editor in a terminal tab (Editor ▸ Open in Vim).
    static let ueOpenInVim = Notification.Name("ueOpenInVim")
}
