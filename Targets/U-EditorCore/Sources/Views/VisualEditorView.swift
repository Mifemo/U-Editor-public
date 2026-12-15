import SwiftUI
import Foundation

#if os(macOS)
import AppKit

/// Visual WYSIWYG editor using NSAttributedString for rich text editing (macOS)
struct VisualEditorView: NSViewRepresentable {
    @Binding var text: String
    @Binding var attributedText: NSAttributedString
    var onChange: (String, NSAttributedString) -> Void = { _, _ in }
    var onAttributesChange: ([NSAttributedString.Key: Any]) -> Void = { _ in }
    
    /// Creates the AppKit view once, when SwiftUI first needs it.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        
        let textView = NSTextView()
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = true
        textView.importsGraphics = true
        textView.usesFontPanel = true
        textView.usesRuler = false
        
        // Configure text view
        textView.font = NSFont.systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.delegate = context.coordinator
        
        scrollView.documentView = textView
        context.coordinator.textView = textView
        
        // Load initial attributed text
        if let textStorage = textView.textStorage {
            textStorage.setAttributedString(attributedText)
        }
        
        return scrollView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the AppKit view.
    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        
        // Update attributed text if it changed externally
        if let textStorage = textView.textStorage, textStorage.string != attributedText.string {
            textStorage.setAttributedString(attributedText)
        }
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    /// Copies rich text edits and selection changes back to the bindings.
    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: VisualEditorView
        var textView: NSTextView?
        
        /// Keeps a reference to the owning SwiftUI view so callbacks can update its bindings.
        init(_ parent: VisualEditorView) {
            self.parent = parent
        }
        
        /// Copies edited rich text back to the bindings.
        func textDidChange(_ notification: Notification) {
            guard let textView = textView else { return }
            let newText = textView.string
            let newAttributedText = NSAttributedString(attributedString: textView.textStorage ?? NSTextStorage())
            
            DispatchQueue.main.async {
                self.parent.onChange(newText, newAttributedText)
            }
        }
        
        func textView(_ textView: NSTextView, didChangeSelectionFrom oldSelectedCharacterRange: NSRange) {
            // Get attributes at selection
            let selectedRange = textView.selectedRange
            guard selectedRange.length > 0 else { return }
            
            let attributes = (textView.textStorage ?? NSTextStorage()).attributes(at: selectedRange.location, effectiveRange: nil)
            DispatchQueue.main.async {
                self.parent.onAttributesChange(attributes)
            }
        }
    }
}

// MARK: - Rich Text Style Properties

/// Font, color and decoration values used by rich-text formatting.
public struct RichTextStyle: Equatable {
    public var font: NSFont = NSFont.systemFont(ofSize: 14)
    public var textColor: NSColor = .black
    public var backgroundColor: NSColor = .clear
    public var underlineStyle: NSUnderlineStyle = []
    public var strikethroughStyle: NSUnderlineStyle = []
    public var paragraphStyle: NSParagraphStyle? = nil
    public var link: URL? = nil
    
    public init() {}
}

// MARK: - NSAttributedString Extensions for Rich Formatting

/// Formatting helpers (bold, italic, ...).
extension NSMutableAttributedString {
    /// Apply bold formatting to range
    func applyBold(range: NSRange) {
        enumerateAttribute(.font, in: range, options: []) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            addAttribute(.font, value: boldFont, range: range)
        }
    }
    
    /// Apply italic formatting to range
    func applyItalic(range: NSRange) {
        enumerateAttribute(.font, in: range, options: []) { value, range, _ in
            guard let font = value as? NSFont else { return }
            let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            addAttribute(.font, value: italicFont, range: range)
        }
    }
    
    /// Apply underline to range
    func applyUnderline(range: NSRange) {
        addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
    }
    
    /// Apply strikethrough to range
    func applyStrikethrough(range: NSRange) {
        addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
    }
    
    /// Apply color to range
    func applyColor(_ color: NSColor, range: NSRange) {
        addAttribute(.foregroundColor, value: color, range: range)
    }
    
    /// Apply background color to range
    func applyBackgroundColor(_ color: NSColor, range: NSRange) {
        addAttribute(.backgroundColor, value: color, range: range)
    }
    
    /// Apply font to range
    func applyFont(_ font: NSFont, range: NSRange) {
        addAttribute(.font, value: font, range: range)
    }
    
    /// Add hyperlink to range
    func addLink(_ url: URL, range: NSRange) {
        addAttribute(.link, value: url, range: range)
        addAttribute(.foregroundColor, value: NSColor.blue, range: range)
        addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
    }
    
    /// Create list style formatting
    func applyListFormatting(isOrdered: Bool, range: NSRange) {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.headIndent = 20
        paragraphStyle.firstLineHeadIndent = 0
        paragraphStyle.paragraphSpacing = 6
        
        addAttribute(.paragraphStyle, value: paragraphStyle, range: range)
    }
    
    /// Create quote style formatting
    func applyQuoteFormatting(range: NSRange) {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.headIndent = 20
        paragraphStyle.firstLineHeadIndent = 20
        paragraphStyle.paragraphSpacing = 4
        
        addAttribute(.paragraphStyle, value: paragraphStyle, range: range)
        addAttribute(.foregroundColor, value: NSColor.gray, range: range)
    }
    
    /// Remove all formatting from range
    func removeFormatting(range: NSRange) {
        let baseFont = NSFont.systemFont(ofSize: 14)
        addAttribute(.font, value: baseFont, range: range)
        addAttribute(.foregroundColor, value: NSColor.black, range: range)
        removeAttribute(.underlineStyle, range: range)
        removeAttribute(.strikethroughStyle, range: range)
        removeAttribute(.link, range: range)
        removeAttribute(.backgroundColor, range: range)
    }
}

#else

import UIKit

/// Visual WYSIWYG editor using UITextView for rich text editing (iOS/iPadOS)
struct VisualEditorView: UIViewRepresentable {
    @Binding var text: String
    @Binding var attributedText: NSAttributedString
    var onChange: (String, NSAttributedString) -> Void = { _, _ in }
    var onAttributesChange: ([NSAttributedString.Key: Any]) -> Void = { _ in }
    
    /// Creates the UIKit view once, when SwiftUI first needs it.
    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = true
        textView.isSelectable = true
        textView.isScrollEnabled = true
        textView.font = UIFont.systemFont(ofSize: 14)
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        textView.delegate = context.coordinator
        
        textView.attributedText = attributedText
        
        return textView
    }
    
    /// Pushes new SwiftUI state (bindings, configuration) into the UIKit view.
    func updateUIView(_ textView: UITextView, context: Context) {
        if textView.attributedText != attributedText {
            textView.attributedText = attributedText
        }
    }
    
    /// Creates the coordinator that receives delegate callbacks and forwards them to SwiftUI.
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    /// UIKit counterpart of the coordinator.
    class Coordinator: NSObject, UITextViewDelegate {
        var parent: VisualEditorView
        
        /// Keeps a reference to the owning SwiftUI view so callbacks can update its bindings.
        init(_ parent: VisualEditorView) {
            self.parent = parent
        }
        
        /// Copies edited rich text back to the bindings.
        func textViewDidChange(_ textView: UITextView) {
            let newText = textView.text ?? ""
            let newAttributedText = textView.attributedText ?? NSAttributedString()
            
            DispatchQueue.main.async {
                self.parent.onChange(newText, newAttributedText)
            }
        }
        
        /// Reports the selected range.
        func textViewDidChangeSelection(_ textView: UITextView) {
            let selectedRange = textView.selectedRange
            guard selectedRange.length > 0 else { return }
            
            let attributes = textView.attributedText.attributes(at: selectedRange.location, effectiveRange: nil)
            DispatchQueue.main.async {
                self.parent.onAttributesChange(attributes)
            }
        }
    }
}

#endif

// MARK: - SwiftUI Preview Wrapper

/// Demo container that hosts the visual editor with sample text.
@available(macOS 12, iOS 15, *)
public struct VisualEditorContainer: View {
    @State private var text: String = "Start typing..."
    @State private var attributedText: NSAttributedString = NSAttributedString(string: "Start typing...")
    @State private var selectedAttributes: [NSAttributedString.Key: Any] = [:]
    
    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Visual Editor")
                    .font(.title3)
                    .fontWeight(.semibold)
                Spacer()
            }
            .padding(.horizontal, 12)
            
            VisualEditorView(
                text: $text,
                attributedText: $attributedText,
                onChange: { newText, newAttrText in
                    text = newText
                    attributedText = newAttrText
                },
                onAttributesChange: { attrs in
                    selectedAttributes = attrs
                }
            )
            .border(Color.gray.opacity(0.3))
            .frame(minHeight: 300)
            
            HStack(spacing: 12) {
                Text("Text preview: \(text.prefix(40))...")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
        }
        .padding()
    }
    
    public init() {}
}

#if DEBUG
/// Xcode canvas preview.
struct VisualEditorView_Previews: PreviewProvider {
    static var previews: some View {
        VisualEditorContainer()
    }
}
#endif
