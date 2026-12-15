import SwiftUI
#if os(macOS)
import AppKit

/// State shared between an editor window and its detached (floating) preview window.
final class DetachedPreviewModel: ObservableObject {
    @Published var html = ""
    @Published var isDark = false
    @Published var title = "Preview"
}

/// A floating panel that shows the preview next to (or on another screen than) the editor window
/// (ported from Xcode-Markdown's DetachedPreviewWindowController).
final class DetachedPreviewWindowController: NSWindowController, NSWindowDelegate {
    let model = DetachedPreviewModel()
    var onClose: (() -> Void)?

    init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 760),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        // A normal window (e.g. on a second screen), not one floating above other apps.
        panel.isFloatingPanel = false
        panel.level = .normal
        panel.hidesOnDeactivate = false
        panel.setFrameAutosaveName("UEditorDetachedPreview")
        panel.title = "Preview"
        super.init(window: panel)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: DetachedPreviewContent(model: model))
        if panel.frame.origin == .zero { panel.center() }
    }

    required init?(coder: NSCoder) { nil }

    func update(html: String, isDark: Bool, title: String) {
        if model.html != html { model.html = html }
        if model.isDark != isDark { model.isDark = isDark }
        if model.title != title {
            model.title = title
            window?.title = "Preview — \(title)"
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

private struct DetachedPreviewContent: View {
    @ObservedObject var model: DetachedPreviewModel
    @State private var zoom: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(model.title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Button { zoom = max(0.5, zoom - 0.1) } label: { Image(systemName: "minus.magnifyingglass") }
                Text("\(Int(zoom * 100))%").font(.caption).monospacedDigit()
                Button { zoom = min(2.5, zoom + 0.1) } label: { Image(systemName: "plus.magnifyingglass") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .frame(height: 28)
            Divider()
            DocumentPreviewView(html: model.html, zoom: zoom, scrollSync: false)
        }
        .frame(minWidth: 320, minHeight: 300)
    }
}
#endif
