import SwiftUI
#if os(macOS)
import AppKit

/// Help ▸ U-Editor Guide / Syntax Guides: a window with the guides, rendered like the preview.
final class HelpWindowController: NSWindowController, NSWindowDelegate {
    static var shared: HelpWindowController?
    private let selection: HelpSelection

    final class HelpSelection: ObservableObject {
        @Published var guideId: String
        init(guideId: String) { self.guideId = guideId }
    }

    /// Shows the help window (creating it once) on `guideId`.
    static func show(guideId: String = HelpGuides.userGuide.id) {
        if let shared {
            shared.selection.guideId = guideId
            shared.showWindow(nil)
            shared.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = HelpWindowController(guideId: guideId)
        shared = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private init(guideId: String) {
        selection = HelpSelection(guideId: guideId)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "U-Editor Help"
        window.setFrameAutosaveName("UEditorHelpWindow")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.contentView = NSHostingView(rootView: HelpGuidesView(selection: selection))
        if window.frame.origin == .zero { window.center() }
    }

    required init?(coder: NSCoder) { nil }

    func windowWillClose(_ notification: Notification) {
        HelpWindowController.shared = nil
    }
}

struct HelpGuidesView: View {
    @ObservedObject var selection: HelpWindowController.HelpSelection
    @Environment(\.colorScheme) private var colorScheme
    @State private var filter = ""

    private static let allGuides = [HelpGuides.userGuide] + HelpGuides.syntaxGuides
    /// Lowercased title and text per guide, for the search field.
    private static let searchText: [String: String] = Dictionary(
        allGuides.map { ($0.id, ($0.title + "\n" + $0.markdown).lowercased()) }, uniquingKeysWith: { first, _ in first })
    /// Rendered guides: typing in the search field re-evaluates the body, which must not re-render the page.
    private static var renderedHTML: [String: String] = [:]

    static func html(for guide: HelpGuides.Guide, isDark: Bool) -> String {
        let key = "\(guide.id)|\(isDark)"
        if let html = renderedHTML[key] { return html }
        let html = PreviewRenderer.document(text: guide.markdown, languageId: "markdown",
                                            options: PreviewRenderer.Options(isDark: isDark))
        renderedHTML[key] = html
        return html
    }

    private var guides: [HelpGuides.Guide] {
        let query = filter.trimmingCharacters(in: .whitespaces).lowercased()
        return query.isEmpty ? Self.allGuides : Self.allGuides.filter { Self.searchText[$0.id]?.contains(query) == true }
    }

    private var current: HelpGuides.Guide {
        Self.allGuides.first { $0.id == selection.guideId } ?? HelpGuides.userGuide
    }

    var body: some View {
        // A standard split view with a searchable sidebar (HIG Sidebars, Search fields).
        NavigationSplitView {
            Group {
                if guides.isEmpty {
                    ContentUnavailableView.search(text: filter)
                } else {
                    List(selection: Binding<String?>(get: { selection.guideId },
                                                     set: { if let id = $0 { selection.guideId = id } })) {
                        Section("Guides") {
                            ForEach(guides) { guide in
                                Label(guide.title, systemImage: guide.id == HelpGuides.userGuide.id ? "book" : "doc.text")
                                    .tag(guide.id)
                            }
                        }
                    }
                    .listStyle(.sidebar)
                }
            }
            .searchable(text: $filter, placement: .sidebar, prompt: "Search Guides")
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            DocumentPreviewView(html: Self.html(for: current, isDark: colorScheme == .dark), scrollSync: false)
                .frame(minWidth: 420)
        }
    }
}
#endif
