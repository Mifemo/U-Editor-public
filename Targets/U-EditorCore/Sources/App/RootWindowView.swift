import SwiftUI
import ComposableArchitecture
#if os(macOS)
import AppKit
#endif

/// The U-Editor app: scenes, menus and state. Started by `AppMain` (SwiftPM executable and Xcode app target).
public struct U_EditorApp: App {
    private let store: StoreOf<AppReducer>
    private let persistence: AppStatePersistence

    #if os(macOS)
    /// Delivers files opened from Finder / the Dock to the editor window.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var recents = RecentItemsStore.shared
    #endif

    /// Creates the app and its persistence helper.
    public init() {
        EditorSettings.registerDefaults()
        EditorSettings.migrateLegacySettings()
        EditorSettings.removeRetiredSettings()
        self.persistence = AppStatePersistence()
        
        // Load saved state if restoration is enabled, otherwise use default
        let initialState: AppState
        if UserDefaults.standard.bool(forKey: SettingsKey.restoreStateOnLaunch) {
            initialState = persistence.loadAppState()
        } else {
            initialState = AppState()
        }
        
        self.store = Store(initialState: initialState) {
            AppReducer()
        }
    }

    public var body: some Scene {
        WindowGroup(id: EditorWindows.sceneId) {
            #if os(macOS)
            MacOSRootView(store: store)
                .frame(minWidth: 720, minHeight: 480)
                .onDisappear {
                    saveStateOnTerminate()
                }
            #else
            IOSRootView(store: store)
                .onDisappear {
                    saveStateOnTerminate()
                }
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        // With the Welcome window at launch, editor windows open from it (or from Finder, or File ▸ New Window).
        .defaultLaunchBehavior(EditorWindows.showsWelcomeAtLaunch ? .suppressed : .automatic)
        #endif
        .commands {
            #if os(macOS)
            EditorCommands(recents: recents)
            #endif
        }

        #if os(macOS)
        // Xcode-style Welcome window (Window ▸ Welcome to U-Editor).
        Window("Welcome to U-Editor", id: EditorWindows.welcomeId) {
            WelcomeWindowView()
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .windowBackgroundDragBehavior(.enabled)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .defaultLaunchBehavior(EditorWindows.showsWelcomeAtLaunch ? .presented : .suppressed)
        .keyboardShortcut(AppShortcuts.welcome.key, modifiers: AppShortcuts.welcome.modifiers)

        // Help ▸ Keyboard Shortcuts.
        Window("Keyboard Shortcuts", id: EditorWindows.shortcutsId) {
            KeyboardShortcutsView()
        }
        .defaultSize(width: 520, height: 640)
        .restorationBehavior(.disabled)

        Settings {
            PreferencesView(store: store)
        }
        .windowResizability(.contentSize)
        #endif
    }

    /// Persists the app state when the app quits.
    private func saveStateOnTerminate() {
        let state = store.state
        do {
            try persistence.saveAppState(state)
        } catch {
            print("Failed to save app state on terminate: \(error)")
        }
    }

}

// MARK: - macOS Root View

#if os(macOS)
/// Main macOS window content: the split layout with file tree, editor and panels.
struct MacOSRootView: View {
    let store: StoreOf<AppReducer>
    
    var body: some View {
        MacOSEditorView(store: store)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif

// MARK: - iOS Root View

#if os(iOS)
/// Main iOS window content (tab-based layout).
struct IOSRootView: View {
    let store: StoreOf<AppReducer>
    
    var body: some View {
        TabView(selection: .constant(0)) {
            EditorTabView(store: store)
                .tabItem {
                    Label("Editor", systemImage: "doc.text")
                }
            
            OutputTabView(store: store)
                .tabItem {
                    Label("Output", systemImage: "terminal")
                }
        }
    }
}

/// The editor area for the selected tab.
struct EditorTabView: View {
    let store: StoreOf<AppReducer>
    
    var body: some View {
        VStack(spacing: 0) {
            TabBarView()
                .frame(height: 40)
            
            HStack(spacing: 0) {
                FileTreeSidebarView(
                    projectRoot: .folder(
                        ProjectFolder(
                            path: ".",
                            name: "Project",
                            modificationDate: Date(),
                            isHidden: false,
                            children: []
                        )
                    )
                )
                .frame(width: 250)
                
                Divider()
                
                VStack(spacing: 0) {
                    VisualEditorView()
                    
                    Divider()
                    
                    IOSBottomPanelView()
                        .frame(height: 200)
                }
            }
        }
    }
}

/// The output panel for one output tab.
struct OutputTabView: View {
    let store: StoreOf<AppReducer>
    
    var body: some View {
        WithPerceptionTracking {
            ConsoleView()
        }
    }
}
#endif

