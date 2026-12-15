import SwiftUI
#if os(macOS)
import AppKit

/// Navigate ▸ Switch Between Header and Source (⌃⌘↑).
extension MacOSEditorView {
    func switchHeaderSource() {
        guard let path = selectedFile else { NSSound.beep(); return }
        guard let other = EcosystemDetector.counterpart(of: path, exists: { FileManager.default.fileExists(atPath: $0) }) else {
            NSSound.beep()
            return
        }
        openPath(other)
    }
}
#endif
