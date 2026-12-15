import SwiftUI
import LanguageKit

/// One keyboard shortcut of the menu bar. The menus and the Keyboard Shortcuts window both read `AppShortcuts`, so
/// the list people see can't drift from what the menus do.
struct AppShortcut: Identifiable, Hashable {
    enum Category: String, CaseIterable {
        case file = "File", edit = "Edit", format = "Format", view = "View", navigate = "Navigate",
             editor = "Editor", product = "Product", debug = "Debug", window = "Window", help = "Help"
    }

    let id: String
    let title: String
    let group: Category
    let key: KeyEquivalent
    let modifiers: EventModifiers

    init(_ id: String, _ title: String, _ group: Category, _ key: KeyEquivalent, _ modifiers: EventModifiers = .command) {
        self.id = id
        self.title = title
        self.group = group
        self.key = key
        self.modifiers = modifiers
    }

    static func == (lhs: AppShortcut, rhs: AppShortcut) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// The key and modifiers in use: the active keymap preset (Settings › Editor › Keymap) may replace the defaults.
    var effective: (key: KeyEquivalent, modifiers: EventModifiers) {
        AppShortcutOverrides.binding(for: id) ?? (key, modifiers)
    }

    /// "⌥⇧⌘S": modifiers in the order macOS shows them (⌃⌥⇧⌘), then the key.
    var display: String {
        let (key, modifiers) = effective
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.keyName(key)
    }

    /// A comparable form of the key combination (duplicate detection).
    var combination: String {
        "\(modifiers.rawValue)-\(key.character.unicodeScalars.map { String($0.value) }.joined(separator: "+"))"
    }

    static func keyName(_ key: KeyEquivalent) -> String {
        switch key {
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .return: return "↩"
        case .tab: return "⇥"
        case .escape: return "⎋"
        case .delete: return "⌫"
        case .space: return "Space"
        default: break
        }
        if let index = functionKeys.firstIndex(of: key.character) { return "F\(index + 1)" }
        return String(key.character).uppercased()
    }

    /// AppKit's function-key characters (NSF1FunctionKey = U+F704 …).
    static let functionKeys: [Character] = (0..<12).map { Character(UnicodeScalar(0xF704 + $0)!) }

    static func functionKey(_ number: Int) -> KeyEquivalent { KeyEquivalent(functionKeys[number - 1]) }
}

/// The app's shortcuts. They follow the macOS standard shortcuts (HIG Keyboards) and, for IDE commands, Xcode.
enum AppShortcuts {
    // File
    static let newWindow = AppShortcut("newWindow", "New Window", .file, "n", [.option, .shift, .command])
    static let newFile = AppShortcut("newFile", "New File", .file, "n")
    static let newFromTemplate = AppShortcut("newFromTemplate", "New From Template…", .file, "n", [.option, .command])
    static let newFolder = AppShortcut("newFolder", "New Folder…", .file, "n", [.shift, .command])
    static let newProject = AppShortcut("newProject", "New Project…", .file, "n", [.control, .command])
    static let open = AppShortcut("open", "Open…", .file, "o")
    static let openFolder = AppShortcut("openFolder", "Open Folder…", .file, "o", [.option, .command])
    static let closeTab = AppShortcut("closeTab", "Close Tab", .file, "w")
    static let closeWindow = AppShortcut("closeWindow", "Close Window", .file, "w", [.shift, .command])
    static let save = AppShortcut("save", "Save", .file, "s")
    static let duplicate = AppShortcut("duplicate", "Duplicate", .file, "s", [.shift, .command])
    static let saveAs = AppShortcut("saveAs", "Save As…", .file, "s", [.option, .shift, .command])
    static let saveAll = AppShortcut("saveAll", "Save All", .file, "s", [.option, .command])
    static let exportPDF = AppShortcut("exportPDF", "Export as PDF…", .file, "e", [.shift, .command])
    static let pageSetup = AppShortcut("pageSetup", "Page Setup…", .file, "p", [.shift, .command])
    static let print = AppShortcut("print", "Print…", .file, "p")

    // Edit
    static let toggleComment = AppShortcut("toggleComment", "Comment or Uncomment Selection", .edit, "/")
    static let duplicateLine = AppShortcut("duplicateLine", "Duplicate Line", .edit, "d", [.shift, .command])
    static let moveLineUp = AppShortcut("moveLineUp", "Move Line Up", .edit, .upArrow, [.option, .command])
    static let moveLineDown = AppShortcut("moveLineDown", "Move Line Down", .edit, .downArrow, [.option, .command])
    static let addCursorAbove = AppShortcut("addCursorAbove", "Add Cursor Above", .edit, .upArrow, [.control, .shift])
    static let addCursorBelow = AppShortcut("addCursorBelow", "Add Cursor Below", .edit, .downArrow, [.control, .shift])
    static let selectAllOccurrences = AppShortcut("selectAllOccurrences", "Select All Occurrences", .edit, "g", [.control, .command])
    static let selectNextOccurrence = AppShortcut("selectNext", "Select Next Occurrence", .edit, "d")
    static let joinLines = AppShortcut("joinLines", "Join Lines", .edit, "j", [.option, .command])
    static let deleteLine = AppShortcut("deleteLine", "Delete Line", .edit, "k", [.shift, .command])
    static let find = AppShortcut("find", "Find…", .edit, "f")
    static let findAndReplace = AppShortcut("findAndReplace", "Find and Replace…", .edit, "f", [.option, .command])
    static let findInProject = AppShortcut("findInProject", "Find in Project…", .edit, "f", [.shift, .command])
    static let findNext = AppShortcut("findNext", "Find Next", .edit, "g")
    static let findPrevious = AppShortcut("findPrevious", "Find Previous", .edit, "g", [.shift, .command])
    static let useSelectionForFind = AppShortcut("useSelection", "Use Selection for Find", .edit, "e")
    static let showSpelling = AppShortcut("showSpelling", "Show Spelling and Grammar", .edit, ":")
    static let checkSpelling = AppShortcut("checkSpelling", "Check Document Now", .edit, ";")

    // Format
    static let bold = AppShortcut("bold", "Bold", .format, "b")
    static let italic = AppShortcut("italic", "Italic", .format, "i")
    static let underline = AppShortcut("underline", "Underline", .format, "u")
    static let strikethrough = AppShortcut("strikethrough", "Strikethrough", .format, "x", [.shift, .command])
    static let link = AppShortcut("link", "Add Link…", .format, "k")

    // View (Show Sidebar ⌃⌘S, Show Toolbar ⌥⌘T, Show Inspector ⌃⌘I and Enter Full Screen ⌃⌘F come from macOS)
    static let commandPalette = AppShortcut("commandPalette", "Command Palette…", .view, "a", [.option, .shift, .command])
    static let documentMode = AppShortcut("documentMode", "Document Mode", .view, "1", [.control, .option, .command])
    static let projectMode = AppShortcut("projectMode", "Project Mode", .view, "2", [.control, .option, .command])
    static let sourceLayout = AppShortcut("sourceLayout", "Source Only", .view, "1", [.control, .command])
    static let splitLayout = AppShortcut("splitLayout", "Source and Preview", .view, "2", [.control, .command])
    static let previewLayout = AppShortcut("previewLayout", "Preview Only", .view, "3", [.control, .command])
    static let visualLayout = AppShortcut("visualLayout", "Visual Editor", .view, "4", [.control, .command])
    static let previewWindow = AppShortcut("previewWindow", "Open Preview in New Window", .view, "p", [.option, .shift, .command])
    static let splitSideBySide = AppShortcut("splitSideBySide", "Split Editor Side by Side", .view, "\\", [.control, .command])
    static let splitStacked = AppShortcut("splitStacked", "Split Editor Stacked", .view, "\\", [.control, .shift, .command])
    static let outline = AppShortcut("outline", "Show Outline", .view, "o", [.control, .command])
    static let console = AppShortcut("console", "Show Console", .view, "`", .control)
    static let preview = AppShortcut("preview", "Show Preview", .view, "p", [.option, .command])
    static let aiChat = AppShortcut("aiChat", "Show AI Chat", .view, "i", [.shift, .command])
    static let focusMode = AppShortcut("focusMode", "Enter Focus Mode", .view, .return, [.option, .command])
    static let reloadPreview = AppShortcut("reloadPreview", "Reload Preview", .view, "r", [.option, .command])
    static let previewZoomIn = AppShortcut("previewZoomIn", "Zoom In Preview", .view, "=", [.control, .command])
    static let previewZoomOut = AppShortcut("previewZoomOut", "Zoom Out Preview", .view, "-", [.control, .command])
    static let previewActualSize = AppShortcut("previewActualSize", "Preview at Actual Size", .view, "0", [.control, .command])
    static let biggerText = AppShortcut("biggerText", "Bigger", .view, "+")
    static let smallerText = AppShortcut("smallerText", "Smaller", .view, "-")
    static let actualSizeText = AppShortcut("actualSizeText", "Actual Size", .view, "0")

    // Navigate
    static let openQuickly = AppShortcut("openQuickly", "Open Quickly…", .navigate, "o", [.shift, .command])
    static let searchSymbols = AppShortcut("searchSymbols", "Search Symbols…", .navigate, "o", [.option, .shift, .command])
    static let goToLine = AppShortcut("goToLine", "Go to Line…", .navigate, "l")
    static let jumpToDefinition = AppShortcut("jumpToDefinition", "Jump to Definition", .navigate, "j", [.control, .command])
    static let findReferences = AppShortcut("findReferences", "Find References", .navigate, "f", [.control, .shift, .command])
    static let renameSymbol = AppShortcut("renameSymbol", "Rename Symbol…", .editor, "e", [.control, .command])
    static let toggleBookmark = AppShortcut("toggleBookmark", "Toggle Bookmark", .navigate, "b", [.control, .command])
    static let nextBookmark = AppShortcut("nextBookmark", "Next Bookmark", .navigate, .downArrow, [.control, .option, .command])
    static let previousBookmark = AppShortcut("previousBookmark", "Previous Bookmark", .navigate, .upArrow, [.control, .option, .command])
    static let switchHeaderSource = AppShortcut("switchHeaderSource", "Switch Between Header and Source", .navigate, .upArrow, [.control, .command])
    static let codeActions = AppShortcut("codeActions", "Show Code Actions", .navigate, "a", [.shift, .command])
    static let peekDefinition = AppShortcut("peekDefinition", "Peek Definition", .navigate, "p", [.control, .command])
    static let peekReferences = AppShortcut("peekReferences", "Peek References", .navigate, "p", [.control, .shift, .command])
    static let callHierarchy = AppShortcut("callHierarchy", "Show Call Hierarchy", .navigate, "h", [.control, .command])
    static let typeHierarchy = AppShortcut("typeHierarchy", "Show Type Hierarchy", .navigate, "h", [.control, .shift, .command])
    static let nextTab = AppShortcut("nextTab", "Show Next Tab", .navigate, .tab, .control)
    static let previousTab = AppShortcut("previousTab", "Show Previous Tab", .navigate, .tab, [.control, .shift])
    static let todaysNote = AppShortcut("todaysNote", "Open Today’s Note", .file, "t", [.control, .command])
    static let reopenTab = AppShortcut("reopenTab", "Reopen Closed Tab", .navigate, "t", [.shift, .command])

    // Editor
    static let calculations = AppShortcut("calculations", "Calculations", .editor, "=", [.option, .command])
    static let textStatistics = AppShortcut("textStatistics", "Show Text Statistics", .editor, "i", [.option, .command])
    static let formatDocument = AppShortcut("formatDocument", "Format Document", .editor, "f", [.option, .shift, .command])
    static let organizeImports = AppShortcut("organizeImports", "Organize Imports", .editor, "o", [.control, .shift, .command])
    static let fold = AppShortcut("fold", "Fold or Unfold Section", .editor, .leftArrow, [.option, .command])
    static let foldAll = AppShortcut("foldAll", "Fold All", .editor, .leftArrow, [.option, .shift, .command])
    static let unfoldAll = AppShortcut("unfoldAll", "Unfold All", .editor, .rightArrow, [.option, .shift, .command])
    static let expandSelection = AppShortcut("expandSelection", "Expand Selection", .editor, .rightArrow, [.control, .shift, .command])
    static let shrinkSelection = AppShortcut("shrinkSelection", "Shrink Selection", .editor, .leftArrow, [.control, .shift, .command])
    static let aiEdit = AppShortcut("aiEdit", "Edit Selection with AI…", .editor, "e", [.option, .shift, .command])
    static let sendToRepl = AppShortcut("sendToRepl", "Send Line or Selection to REPL", .editor, .return)
    static let sendChunkToRepl = AppShortcut("sendChunkToRepl", "Send Chunk to REPL", .editor, .return, [.shift, .command])
    static let vimMode = AppShortcut("vimMode", "Vim Mode", .editor, "v", [.control, .option, .command])

    // Product
    static let build = AppShortcut("build", "Build", .product, "b", [.shift, .command])
    static let run = AppShortcut("run", "Run", .product, "r")
    static let test = AppShortcut("test", "Test", .product, "u", [.shift, .command])
    static let stop = AppShortcut("stop", "Stop", .product, ".")
    static let runTask = AppShortcut("runTask", "Run Task…", .product, "r", [.control, .option, .command])

    // Debug
    static let breakpoint = AppShortcut("breakpoint", "Add or Remove Breakpoint", .debug, "\\")
    static let startDebugging = AppShortcut("startDebugging", "Start Debugging", .debug, "d", [.option, .shift, .command])
    static let continueDebugging = AppShortcut("continue", "Continue", .debug, "y", [.control, .command])
    static let stepOver = AppShortcut("stepOver", "Step Over", .debug, AppShortcut.functionKey(6), [])
    static let stepInto = AppShortcut("stepInto", "Step Into", .debug, AppShortcut.functionKey(7), [])
    static let stepOut = AppShortcut("stepOut", "Step Out", .debug, AppShortcut.functionKey(8), [])

    // Window and Help
    static let welcome = AppShortcut("welcome", "Welcome to U-Editor", .window, "1", [.shift, .command])
    static let help = AppShortcut("help", "U-Editor Help", .help, "?")
    static let keyboardShortcuts = AppShortcut("keyboardShortcuts", "Keyboard Shortcuts", .help, "k", [.control, .command])

    /// ⌘1 … ⌘9 (⌘9 = last tab) are listed as one entry.
    static let tabNumbers = AppShortcut("tabNumbers", "Show Tab 1–8, Last Tab (⌘1 … ⌘9)", .navigate, "1")

    /// Every shortcut, in menu order (Keyboard Shortcuts window, duplicate check).
    static let all: [AppShortcut] = [
        newFile, newFromTemplate, newFolder, newProject, newWindow, open, openFolder, closeTab, closeWindow, save,
        duplicate, saveAs, saveAll, exportPDF, pageSetup, print, todaysNote,
        toggleComment, duplicateLine, moveLineUp, moveLineDown, selectNextOccurrence, selectAllOccurrences,
        addCursorAbove, addCursorBelow, joinLines, deleteLine, find,
        findAndReplace, findInProject, findNext, findPrevious, useSelectionForFind, showSpelling, checkSpelling,
        bold, italic, underline, strikethrough, link,
        commandPalette, documentMode, projectMode, sourceLayout, splitLayout, previewLayout, visualLayout,
        previewWindow, splitSideBySide, splitStacked, outline, console, preview, aiChat, focusMode, reloadPreview,
        previewZoomIn, previewZoomOut, previewActualSize, biggerText, smallerText, actualSizeText,
        openQuickly, searchSymbols, goToLine, jumpToDefinition, findReferences, renameSymbol,
        toggleBookmark, nextBookmark, previousBookmark, switchHeaderSource, codeActions, peekDefinition, peekReferences, callHierarchy,
        typeHierarchy, nextTab, previousTab, reopenTab, tabNumbers,
        calculations, textStatistics, formatDocument, organizeImports, fold, foldAll, unfoldAll, expandSelection, shrinkSelection, aiEdit, vimMode, sendToRepl, sendChunkToRepl,
        build, run, test, stop, runTask,
        breakpoint, startDebugging, continueDebugging, stepOver, stepInto, stepOut,
        welcome, help, keyboardShortcuts,
    ]

    static func resolved(presetID: String) -> [AppShortcut] {
        AppShortcutOverrides.resolved(presetID: presetID)
    }
}

extension View {
    /// Assigns an `AppShortcut` as the keyboard shortcut of a menu item or button (the active keymap preset's
    /// shortcut when it has one).
    func keyboardShortcut(_ shortcut: AppShortcut) -> some View {
        let (key, modifiers) = shortcut.effective
        return keyboardShortcut(key, modifiers: modifiers)
    }
}

/// The shortcuts of the active keymap preset (`Keymaps` in LanguageKit, chosen in Settings › Editor › Keymap). They
/// replace the defaults in the menus, the Keyboard Shortcuts window and the command palette.
enum AppShortcutOverrides {
    /// The id of the active preset.
    static var activePresetID: String {
        UserDefaults.standard.string(forKey: SettingsKey.keymapPreset) ?? Keymaps.defaultID
    }

    /// The preset's shortcut for the shortcut `id`, or nil when the preset keeps the default.
    static func binding(for id: String, presetID: String? = nil) -> (key: KeyEquivalent, modifiers: EventModifiers)? {
        guard let chord = Keymaps.preset(id: presetID ?? activePresetID)?.bindings[id] else { return nil }
        return (keyEquivalent(chord.key), modifiers(of: chord))
    }

    static func keyEquivalent(_ key: String) -> KeyEquivalent {
        switch key {
        case "up": return .upArrow
        case "down": return .downArrow
        case "left": return .leftArrow
        case "right": return .rightArrow
        case "return": return .return
        case "tab": return .tab
        case "escape": return .escape
        case "delete": return .delete
        case "space": return .space
        default:
            if key.hasPrefix("f"), let number = Int(key.dropFirst()), (1...12).contains(number) {
                return AppShortcut.functionKey(number)
            }
            return KeyEquivalent(key.first ?? " ")
        }
    }

    static func modifiers(of chord: KeyChord) -> EventModifiers {
        var result: EventModifiers = []
        if chord.control { result.insert(.control) }
        if chord.option { result.insert(.option) }
        if chord.shift { result.insert(.shift) }
        if chord.command { result.insert(.command) }
        return result
    }

    /// Every shortcut with the preset's keys applied (duplicate check, tests).
    static func resolved(presetID: String) -> [AppShortcut] {
        AppShortcuts.all.map { shortcut in
            guard let binding = binding(for: shortcut.id, presetID: presetID) else { return shortcut }
            return AppShortcut(shortcut.id, shortcut.title, shortcut.group, binding.key, binding.modifiers)
        }
    }
}
