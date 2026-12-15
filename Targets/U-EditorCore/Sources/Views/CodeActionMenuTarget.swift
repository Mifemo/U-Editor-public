import Foundation
#if os(macOS)
import AppKit

/// Singleton target for NSMenu items used in the code-action popup.
/// `NSMenuItem` requires an `@objc` action with an Objective-C–visible
/// target, so we route via a stored closure indexed by `tag`.
@MainActor
final class CodeActionMenuTarget: NSObject {
    static let shared = CodeActionMenuTarget()
    var handlers: [Int: () -> Void] = [:]
    /// Menu item target: runs the closure stored for the clicked item (by tag) and then releases all handlers.
    @objc func invoke(_ sender: NSMenuItem) {
        let handler = handlers[sender.tag]
        handlers.removeAll()
        handler?()
    }
}

#endif
