import SwiftUI

#if os(macOS)
import AppKit

/// Owns a borderless floating panel that displays LSP completion
/// items. The text view drives it via `show/hide/filter/moveSelection/
/// commit`. Selection state lives in `Model` (an `ObservableObject`),
/// so the SwiftUI list reacts to navigation without rebuilds.
@MainActor
final class CompletionController {

    /// Items and selected index shown by the completion popup.
    final class Model: ObservableObject {
        @Published var items: [CompletionItem] = []
        @Published var selected: Int = 0
        /// Current prefix used for client-side filtering and for
        /// computing the replacement range when an item commits.
        @Published var prefix: String = ""
    }

    let model = Model()
    private let panel: NSPanel
    private weak var anchorView: NSView?

    init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isOpaque = false

        let host = NSHostingController(rootView: CompletionPopupContent(model: model))
        panel.contentViewController = host
        self.panel = panel
    }

    var isVisible: Bool { panel.isVisible }

    /// Shows the completion panel just below the caret (in screen coordinates) with the first item selected.
    func show(items: [CompletionItem], prefix: String, near caretPoint: NSPoint, in view: NSView) {
        guard let window = view.window else { return }
        model.items = items
        model.selected = 0
        model.prefix = prefix
        anchorView = view

        let pointInWindow = view.convert(caretPoint, to: nil)
        let screenPoint = window.convertPoint(toScreen: pointInWindow)
        // Drop the panel a few pixels below the caret.
        panel.setFrameTopLeftPoint(NSPoint(x: screenPoint.x, y: screenPoint.y - 6))
        panel.orderFront(nil)
    }

    /// Updates the typed prefix used for client-side filtering.
    func updatePrefix(_ prefix: String) {
        model.prefix = prefix
    }

    /// Hides the panel and clears its items.
    func hide() {
        panel.orderOut(nil)
        model.items = []
    }

    /// Move selection by `delta` (1 = down, -1 = up). Wraps at bounds.
    func moveSelection(by delta: Int) {
        guard !model.items.isEmpty else { return }
        let next = (model.selected + delta + model.items.count) % model.items.count
        model.selected = next
    }

    /// Currently selected item, if any.
    var selectedItem: CompletionItem? {
        let filtered = filteredItems()
        guard !filtered.isEmpty else { return nil }
        let idx = min(model.selected, filtered.count - 1)
        return filtered[idx]
    }

    /// Client-side filter: subsequence-fuzzy on the active prefix.
    /// Mirrors the view's own filter so the controller's chosen item
    /// matches what the user sees.
    func filteredItems() -> [CompletionItem] {
        if model.prefix.isEmpty { return model.items }
        let p = model.prefix.lowercased()
        return model.items.filter { item in
            CompletionPopupContent.subsequence(needle: p, haystack: item.label.lowercased())
        }
    }
}

/// SwiftUI rendering of the completion list. Bound to the controller's
/// `Model` so navigation updates without rebuilding the popup.
struct CompletionPopupContent: View {
    @ObservedObject var model: CompletionController.Model

    var body: some View {
        let visible = filtered

        VStack(spacing: 0) {
            if visible.isEmpty {
                Text("No Matches")
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else {
                ScrollViewReader { proxy in
                    List(Array(visible.enumerated()), id: \.offset) { index, item in
                        row(item: item, isSelected: index == clampedSelection(in: visible))
                            .listRowBackground(Rectangle().fill(index == clampedSelection(in: visible)
                                                                ? AnyShapeStyle(.selection)
                                                                : AnyShapeStyle(Color.clear)))
                            .accessibilityAddTraits(index == clampedSelection(in: visible) ? [.isSelected] : [])
                            .id(index)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onChange(of: clampedSelection(in: visible)) { _, newIndex in
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 360, height: 220)
        // Like a menu (HIG Materials): Liquid Glass on macOS 26; the panel draws the only shadow.
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var filtered: [CompletionItem] {
        if model.prefix.isEmpty { return model.items }
        let p = model.prefix.lowercased()
        return model.items.filter { Self.subsequence(needle: p, haystack: $0.label.lowercased()) }
    }

    private func clampedSelection(in visible: [CompletionItem]) -> Int {
        max(0, min(model.selected, max(0, visible.count - 1)))
    }

    @ViewBuilder
    private func row(item: CompletionItem, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(for: item.kindLabel))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.label)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            if !item.kindLabel.isEmpty {
                Text(item.kindLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 1)
    }

    private func icon(for kind: String) -> String {
        switch kind {
        case "method", "function": return "function"
        case "field", "property", "variable", "constant": return "circle.dotted"
        case "class": return "c.square"
        case "interface": return "i.square"
        case "module", "namespace", "package": return "shippingbox"
        case "folder": return "folder"
        case "file": return "doc"
        case "enum", "enumMember": return "list.bullet"
        case "keyword": return "k.square"
        case "snippet": return "scribble"
        case "struct": return "s.square"
        case "constructor": return "function"
        default: return "smallcircle.filled.circle"
        }
    }

    /// Subsequence fuzzy match used both here and by the controller
    /// so what the user sees and what gets committed agree.
    static func subsequence(needle: String, haystack: String) -> Bool {
        var ni = needle.startIndex
        var hi = haystack.startIndex
        while ni < needle.endIndex, hi < haystack.endIndex {
            if needle[ni] == haystack[hi] {
                ni = needle.index(after: ni)
            }
            hi = haystack.index(after: hi)
        }
        return ni == needle.endIndex
    }
}

#endif
