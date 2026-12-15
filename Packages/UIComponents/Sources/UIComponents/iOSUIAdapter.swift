#if os(iOS)
import UIKit

/// iOS/iPad text view adapter using UITextView
/// Provides platform-specific text rendering for iOS/iPadOS
public class iOSTextViewAdapter: UITextView {
    /// Initialize with default iOS styling
    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        setupDefaultStyling()
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    /// Apply default iOS text view styling
    private func setupDefaultStyling() {
        self.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        self.backgroundColor = .systemBackground
        self.textColor = .label
        self.tintColor = .systemBlue
        self.isEditable = true
        self.isSelectable = true
        self.isScrollEnabled = true
    }
    
    /// Enable iPad-specific keyboard shortcuts (⌘+, ⌘-)
    public func setupKeyboardShortcuts() {
        // Note: UITextView handles keyboard shortcuts through UIResponderStandardEditActions
        // and UIKeyCommand, which are automatically available on iPad with hardware keyboard
    }
    
    /// Configure touch gesture handling for iPad
    public func setupGestureHandling() {
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        self.addGestureRecognizer(tapGesture)
        
        let longPressGesture = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        self.addGestureRecognizer(longPressGesture)
    }
    
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        // Handle tap for cursor positioning
    }
    
    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began {
            // Show context menu or selection UI
        }
    }
    
    /// Set text with syntax highlighting support (iPad specific)
    public func setTextWithSyntaxHighlight(_ text: String, language: String = "plaintext") {
        self.text = text
        // Future: Apply syntax highlighting based on language
    }
    
    /// Increment font size (⌘+)
    public func incrementFontSize() {
        if let currentFont = self.font {
            let newSize = min(currentFont.pointSize + 2, 32)
            self.font = UIFont.monospacedSystemFont(ofSize: newSize, weight: .regular)
        }
    }
    
    /// Decrement font size (⌘-)
    public func decrementFontSize() {
        if let currentFont = self.font {
            let newSize = max(currentFont.pointSize - 2, 8)
            self.font = UIFont.monospacedSystemFont(ofSize: newSize, weight: .regular)
        }
    }
    
    /// Reset font to default size
    public func resetFontSize() {
        self.font = UIFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    }
}

/// iOS-specific toolbar implementation
public class iOSToolbarAdapter {
    /// Create UIToolbar with platform-appropriate buttons
    public static func createEditingToolbar() -> UIToolbar {
        let toolbar = UIToolbar()
        
        let boldButton = UIBarButtonItem(
            title: "B",
            style: .plain,
            target: nil,
            action: nil
        )
        
        let italicButton = UIBarButtonItem(
            title: "I",
            style: .plain,
            target: nil,
            action: nil
        )
        
        let codeButton = UIBarButtonItem(
            title: "<>",
            style: .plain,
            target: nil,
            action: nil
        )
        
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        
        toolbar.items = [boldButton, italicButton, codeButton, flexSpace]
        toolbar.sizeToFit()
        
        return toolbar
    }
    
    /// Create UIToolbar with navigation items
    public static func createNavigationToolbar() -> UIToolbar {
        let toolbar = UIToolbar()
        
        let undoButton = UIBarButtonItem(barButtonSystemItem: .undo, target: nil, action: nil)
        let redoButton = UIBarButtonItem(barButtonSystemItem: .redo, target: nil, action: nil)
        let flexSpace = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let doneButton = UIBarButtonItem(barButtonSystemItem: .done, target: nil, action: nil)
        
        toolbar.items = [undoButton, redoButton, flexSpace, doneButton]
        toolbar.sizeToFit()
        
        return toolbar
    }
}

/// Gesture handling for iPad keyboard shortcuts and touch
public class iOSGestureHandler {
    /// Handle keyboard shortcut for ⌘+Z (undo)
    @available(iOS 13.0, *)
    public static func handleUndoShortcut() -> Bool {
        // UIKeyCommand automatically routes this through responder chain
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+Y (redo)
    @available(iOS 13.0, *)
    public static func handleRedoShortcut() -> Bool {
        return true
    }
    
    /// Handle keyboard shortcut for ⌘+S (save)
    @available(iOS 13.0, *)
    public static func handleSaveShortcut() -> Bool {
        return true
    }
    
    /// Handle multi-touch gesture (two-finger tap for context menu)
    public static func handleContextMenuGesture(_ recognizer: UIGestureRecognizer) {
        if recognizer.numberOfTouches >= 2 {
            // Show context menu for iPad
        }
    }
}

#endif
