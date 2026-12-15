import SwiftUI
#if os(macOS)
import AppKit

/// The window toolbar: a native, customizable toolbar (View ▸ Customize Toolbar…) in the unified title bar.
///
/// HIG Toolbars: items are SF Symbol `Label`s (so "Icon and Text" works), stateful items are toggles, every item has
/// a menu-bar equivalent, unavailable items are disabled rather than removed, and there is no Settings button.
/// On macOS 26 the system draws the toolbar and groups its items on Liquid Glass.
extension MacOSEditorView {
    /// Stable identifiers of the customizable items (stored by the system with the user's customization).
    enum ToolbarID {
        static let toolbar = "editor.toolbar"
        static let run = "run"
        static let stop = "stop"
        static let build = "build"
        static let test = "test"
        static let activity = "activity"
        static let mode = "mode"
        static let layout = "layout"
        static let calculations = "calculations"
        static let find = "find"
        static let console = "console"
        static let focus = "focus"
        static let preview = "preview"
        static let chat = "chat"
        static let newFile = "newFile"
        static let openFile = "openFile"
        static let openFolder = "openFolder"
        static let save = "save"
        static let welcome = "welcome"
    }

    @ToolbarContentBuilder
    var editorToolbar: some CustomizableToolbarContent {
        buildRunItems
        layoutItems
        switchItems
        optionalItems
    }

    /// Leading: build and run (as in Xcode). They act on the project, so Document mode disables them.
    @ToolbarContentBuilder
    private var buildRunItems: some CustomizableToolbarContent {
        ToolbarItem(id: ToolbarID.run, placement: .navigation) {
            Button(action: runProject) {
                Label("Run", systemImage: "play.fill")
            }
            .help("Run (⌘R)")
            .disabled(!isProjectMode || isBuilding || isRunning)
        }
        ToolbarItem(id: ToolbarID.stop, placement: .navigation) {
            Button(action: stopBuild) {
                Label("Stop", systemImage: "stop.fill")
            }
            .help("Stop (⌘.)")
            .disabled(!isBuilding && !isRunning)
        }
        ToolbarItem(id: ToolbarID.build, placement: .navigation, showsByDefault: false) {
            Button(action: buildProject) {
                Label("Build", systemImage: "hammer")
            }
            .help("Build (⇧⌘B)")
            .disabled(!isProjectMode || isBuilding || isRunning)
        }
        ToolbarItem(id: ToolbarID.test, placement: .navigation, showsByDefault: false) {
            Button(action: testProject) {
                Label("Test", systemImage: "checkmark.diamond")
            }
            .help("Test (\(AppShortcuts.test.display))")
            .disabled(!isProjectMode || isBuilding || isRunning)
        }
        ToolbarItem(id: ToolbarID.activity, placement: .navigation) {
            // Activity indicator in a fixed place (HIG Progress indicators); empty while idle.
            ZStack {
                if isBuilding || isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(isBuilding ? "Building" : "Running")
                }
            }
            .frame(width: 20)
        }

    }

    /// Center: how the window works (Document / Project) and how the document is shown.
    @ToolbarContentBuilder
    private var layoutItems: some CustomizableToolbarContent {
        ToolbarItem(id: ToolbarID.mode, placement: .principal) {
            Picker("Mode", selection: Binding(get: { isProjectMode }, set: { switchMode(to: $0 ? .project : .document) })) {
                Text("Document").tag(false)
                Text("Project").tag(true)
            }
            .pickerStyle(.segmented)
            .help("Document mode is for writing with outline and preview; Project mode adds the file tree, console, Git and Build & Run.")
        }
        ToolbarItem(id: ToolbarID.layout, placement: .automatic) {
            Picker("Layout", selection: Binding(get: { currentLayout }, set: { setLayout($0) })) {
                ForEach(availableLayouts) { layout in
                    Label(layout.title, systemImage: layout.symbol).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .disabled(!hasOpenDocument || isViewerDocument)
            .help(isMarkdownDocument ? "Source, Split, Preview or Visual (⌃⌘1 … ⌃⌘4)" : "Source, Split or Preview (⌃⌘1 … ⌃⌘3)")
        }

    }

    /// Trailing: switches, then the inspector toggles last (HIG: the inspector button sits at the trailing end).
    @ToolbarContentBuilder
    private var switchItems: some CustomizableToolbarContent {
        ToolbarItem(id: ToolbarID.calculations, placement: .automatic) {
            Toggle(isOn: $calcEnabled) {
                Label("Calculations", systemImage: "function")
            }
            .help("Show results after “=” (⌥⌘=)")
        }
        ToolbarItem(id: ToolbarID.find, placement: .automatic) {
            Button { isFindBarVisible.toggle() } label: {
                Label("Find", systemImage: "magnifyingglass")
            }
            .help("Find (⌘F)")
            .disabled(!hasOpenDocument)
        }
        ToolbarItem(id: ToolbarID.console, placement: .automatic) {
            Toggle(isOn: Binding(get: { store.layoutState.bottomPanelVisible },
                                 set: { _ in store.send(.layout(.toggleBottomPanel)) })) {
                Label("Console", systemImage: "rectangle.bottomthird.inset.filled")
            }
            .help("Show or hide the console, terminal, Git and debug area (⌃`)")
            .disabled(!isProjectMode)
        }
        ToolbarItem(id: ToolbarID.focus, placement: .automatic, showsByDefault: false) {
            Button(action: toggleFocusMode) {
                Label("Focus", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("Enter Focus Mode (⌥⌘↩)")
        }
        ToolbarItem(id: ToolbarID.preview, placement: .primaryAction) {
            Toggle(isOn: Binding(get: { isPreviewShown }, set: { _ in togglePreview() })) {
                Label("Preview", systemImage: "eye")
            }
            .help("Show or hide the preview (⌥⌘P)")
        }
        ToolbarItem(id: ToolbarID.chat, placement: .primaryAction) {
            Toggle(isOn: Binding(get: { isRightPanelShown && rightPanelTab == .chat }, set: { _ in showRightPanel(.chat) })) {
                Label("AI Chat", systemImage: "sparkles")
            }
            .help("Show or hide the AI chat (⇧⌘I)")
        }

    }

    /// Optional items people can add with Customize Toolbar… (all of them are in the File menu).
    @ToolbarContentBuilder
    private var optionalItems: some CustomizableToolbarContent {
        ToolbarItem(id: ToolbarID.newFile, placement: .automatic, showsByDefault: false) {
            Button { createNewDocument() } label: { Label("New File", systemImage: "doc.badge.plus") }
                .help("New File (⌘N)")
        }
        ToolbarItem(id: ToolbarID.openFile, placement: .automatic, showsByDefault: false) {
            Button(action: openFileDialog) { Label("Open", systemImage: "doc") }
                .help("Open File… (⌘O)")
        }
        ToolbarItem(id: ToolbarID.openFolder, placement: .automatic, showsByDefault: false) {
            Button(action: openFolderDialog) { Label("Open Folder", systemImage: "folder") }
                .help("Open Folder… (⌥⌘O)")
        }
        ToolbarItem(id: ToolbarID.save, placement: .automatic, showsByDefault: false) {
            Button(action: saveCurrentFile) { Label("Save", systemImage: "square.and.arrow.down") }
                .help("Save (⌘S)")
                .disabled(isSaved)
        }
        ToolbarItem(id: ToolbarID.welcome, placement: .automatic, showsByDefault: false) {
            Button(action: showStartScreen) { Label("Welcome", systemImage: "house") }
                .help("Welcome to U-Editor")
        }
    }
}
#endif
