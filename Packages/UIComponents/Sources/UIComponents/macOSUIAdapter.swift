#if os(macOS)
import AppKit

/// macOS text view adapter using NSTextView
/// Provides platform-specific text rendering for macOS with full AppKit capabilities
public class macOSTextViewAdapter: NSTextView {
    /// Initialize with macOS-specific configuration
    public override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setupDefaultStyling()
        setupMenus()
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    /// Apply default macOS text view styling
    private func setupDefaultStyling() {
        self.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        self.backgroundColor = NSColor.controlBackgroundColor
        self.textColor = NSColor.labelColor
        self.isEditable = true
        self.isSelectable = true
        self.isAutomaticQuoteSubstitutionEnabled = false
        self.isAutomaticDashSubstitutionEnabled = false
        self.isAutomaticSpellingCorrectionEnabled = false
    }
    
    /// Setup macOS menu shortcuts
    private func setupMenus() {
        let mainMenu = NSMenu(title: "Edit")
        
        let increaseFont = NSMenuItem(
            title: "Increase Font Size",
            action: #selector(increaseFontSize),
            keyEquivalent: "+"
        )
        increaseFont.keyEquivalentModifierMask = [.command]
        mainMenu.addItem(increaseFont)
        
        let decreaseFont = NSMenuItem(
            title: "Decrease Font Size",
            action: #selector(decreaseFontSize),
            keyEquivalent: "-"
        )
        decreaseFont.keyEquivalentModifierMask = [.command]
        mainMenu.addItem(decreaseFont)
    }
    
    /// Increment font size (⌘+)
    @objc public func increaseFontSize() {
        if let currentFont = self.font {
            let newSize = min(currentFont.pointSize + 2, 32)
            self.font = NSFont.monospacedSystemFont(ofSize: newSize, weight: .regular)
        }
    }
    
    /// Decrement font size (⌘-)
    @objc public func decreaseFontSize() {
        if let currentFont = self.font {
            let newSize = max(currentFont.pointSize - 2, 8)
            self.font = NSFont.monospacedSystemFont(ofSize: newSize, weight: .regular)
        }
    }
    
    /// Reset font to default size
    public func resetFontSize() {
        self.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    }
    
    /// Set text with syntax highlighting support (macOS specific)
    public func setTextWithSyntaxHighlight(_ text: String, language: String = "plaintext") {
        self.string = text
        // Future: Apply syntax highlighting with NSTextStorage attributes
    }
    
    /// Get selected text range as NSRange
    public func getSelectedRange() -> NSRange {
        return self.selectedRange()
    }
    
    /// Replace text in range with new content
    public func replaceText(in range: NSRange, with replacement: String) {
        guard let range = Range(range, in: self.string) else { return }
        var newString = self.string
        newString.replaceSubrange(range, with: replacement)
        self.string = newString
    }
}

/// macOS-specific toolbar implementation using NSToolbar
public class macOSToolbarAdapter {
    /// Create NSToolbar with platform-appropriate buttons
    public static func createEditingToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: NSToolbar.Identifier("EditingToolbar"))
        
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        
        let boldItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("bold"))
        boldItem.label = "Bold"
        boldItem.paletteLabel = "Bold Text"
        boldItem.toolTip = "Make text bold (⌘B)"
        
        let italicItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("italic"))
        italicItem.label = "Italic"
        italicItem.paletteLabel = "Italic Text"
        italicItem.toolTip = "Make text italic (⌘I)"
        
        let codeItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("code"))
        codeItem.label = "Code"
        codeItem.paletteLabel = "Code Block"
        codeItem.toolTip = "Insert code block"
        
        return toolbar
    }
    
    /// Create NSToolbar with navigation and file items
    public static func createNavigationToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: NSToolbar.Identifier("NavigationToolbar"))
        
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        
        let saveItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("save"))
        saveItem.label = "Save"
        saveItem.paletteLabel = "Save Document"
        saveItem.toolTip = "Save current document (⌘S)"
        
        let undoItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("undo"))
        undoItem.label = "Undo"
        undoItem.paletteLabel = "Undo Action"
        undoItem.toolTip = "Undo last action (⌘Z)"
        
        let redoItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("redo"))
        redoItem.label = "Redo"
        redoItem.paletteLabel = "Redo Action"
        redoItem.toolTip = "Redo last action (⌘⇧Z)"
        
        return toolbar
    }
}

/// macOS menu shortcuts implementation
public class macOSMenuShortcuts {
    /// Handle keyboard shortcut for ⌘+Z (undo)
    public static func handleUndoShortcut() -> Bool {
        // macOS automatically routes through responder chain
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+⇧+Z (redo)
    public static func handleRedoShortcut() -> Bool {
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+S (save)
    public static func handleSaveShortcut() -> Bool {
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+A (select all)
    public static func handleSelectAllShortcut() -> Bool {
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+F (find)
    public static func handleFindShortcut() -> Bool {
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+H (hide)
    public static func handleHideShortcut() -> Bool {
        return true
    }
}

/// AppKit integration for document handling
public class macOSDocumentAdapter {
    /// Get file URL from open dialog
    public static func showOpenPanel() -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canCreateDirectories = false
        
        guard panel.runModal() == .OK else { return nil }
        return panel.urls.first
    }
    
    /// Show save dialog and return chosen file URL
    public static func showSavePanel(defaultName: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName
        
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }
    
    /// Create NSWindowController for document management
    public static func createWindowController(for document: String) -> NSWindowController? {
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = document
        
        let controller = NSWindowController(window: window)
        return controller
    }
}

#endif
