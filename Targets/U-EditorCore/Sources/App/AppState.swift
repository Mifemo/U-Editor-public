import Foundation
import ComposableArchitecture

/// Right panel type enumeration for flexible panel selection
public enum RightPanelType: Hashable, Sendable {
    case properties
    case ai
    case settings
}

/// Root application state combining all PROMPT 4 features + PROMPT 5 Git + PROMPT 7 AI Chat
@ObservableState
// @ObservableState introduces synthesized storage that triggers strict Swift 6 sendability checks.
// AppState is value-typed state used by TCA Store and only mutated through reducer access.
// Stored sub-states are value types intended for reducer-serialized mutation in the Store runtime.
/// Root state of the app: one value combining workspace, tabs, layout, theme, preferences, output, git and chat state plus which right-hand panel is shown.
public struct AppState: @unchecked Sendable {
    public var workspaceState: WorkspaceState
    public var tabManagerState: TabManagerState
    public var layoutState: LayoutState
    public var themeState: ThemeState
    public var preferencesState: PreferencesState
    public var outputState: OutputState
    public var gitState: GitState
    public var chatState: ChatState
    public var rightPanelType: RightPanelType = .ai
    
    /// Creates the state; every slice defaults to its empty/initial value.
    public init(
        workspaceState: WorkspaceState = WorkspaceState(),
        tabManagerState: TabManagerState = TabManagerState(),
        layoutState: LayoutState = LayoutState(),
        themeState: ThemeState = ThemeState(),
        preferencesState: PreferencesState = PreferencesState(),
        outputState: OutputState = OutputState(),
        gitState: GitState = GitState(repositoryPath: ""),
        chatState: ChatState = ChatState(),
        rightPanelType: RightPanelType = .ai
    ) {
        self.workspaceState = workspaceState
        self.tabManagerState = tabManagerState
        self.layoutState = layoutState
        self.themeState = themeState
        self.preferencesState = preferencesState
        self.outputState = outputState
        self.gitState = gitState
        self.chatState = chatState
        self.rightPanelType = rightPanelType
    }
}

/// Root TCA reducer: routes each `Action` case to a free handler function that mutates the matching slice
/// of `AppState` (tabs, layout, theme, preferences, output, git, chat).
///
/// Review: the git and chat slices have their own full reducers (`GitReducer`, `ChatReducer`), but are
/// handled here through simplified handlers; make sure the two code paths cannot drift apart. `AppState` is
/// `@unchecked Sendable`, which silences compiler checks, so keep all state value-typed.
/// Note: Workspace-level actions use existing WorkspaceReducer from PROMPT 3
public struct AppReducer: Reducer {
    /// The reducer manages `AppState`.
    public typealias State = AppState
    
    /// Every user or system event the app reducer understands, grouped by feature.
    public enum Action: Sendable {
        case tabManager(TabManagerActionType)
        case layout(LayoutActionType)
        case theme(UIThemeActionType)
        case preferences(PreferencesActionType)
        case output(OutputActionType)
        case git(GitActionType)
        case chat(ChatAction)
        case setRightPanelType(RightPanelType)
    }
    
    /// Creates the root reducer (it has no stored dependencies).
    public init() {}
    
    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .tabManager(let tabAction):
                return handleTabManagerAction(&state.tabManagerState, tabAction)
            case .layout(let layoutAction):
                return handleLayoutAction(&state.layoutState, layoutAction)
            case .theme(let themeAction):
                return handleThemeAction(&state.themeState, themeAction)
            case .preferences(let prefAction):
                return handlePreferencesAction(&state.preferencesState, prefAction)
            case .output(let outputAction):
                return handleOutputAction(&state.outputState, outputAction)
            case .git(let gitAction):
                return handleGitAction(&state.gitState, gitAction)
            case .chat(let chatAction):
                return handleChatAction(&state.chatState, chatAction)
            case .setRightPanelType(let panelType):
                state.rightPanelType = panelType
                return .none
            }
        }
    }
}

// MARK: - Tab Manager
/// Tab operations: add, remove, select, reorder, update, close all.
public enum TabManagerActionType: Sendable {
    case addTab(TabModel)
    case removeTab(UUID)
    case selectTab(UUID)
    case reorderTabs([UUID])
    case updateTab(UUID, TabModel)
    case closeAllTabs
}

/// Applies a tab action to the tab state (adding a tab also selects it).
private func handleTabManagerAction(_ state: inout TabManagerState, _ action: TabManagerActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .addTab(let tab):
        state.tabs.append(tab)
        state.tabOrder.append(tab.id)
        state.selectedTabId = tab.id
        return .none
    case .removeTab(let id):
        state.tabs.removeAll { $0.id == id }
        state.tabOrder.removeAll { $0 == id }
        if state.selectedTabId == id {
            state.selectedTabId = state.tabOrder.last
        }
        return .none
    case .selectTab(let id):
        if state.tabs.contains(where: { $0.id == id }) {
            state.selectedTabId = id
        }
        return .none
    case .reorderTabs(let newOrder):
        state.tabOrder = newOrder
        return .none
    case .updateTab(let id, let updated):
        if let index = state.tabs.firstIndex(where: { $0.id == id }) {
            state.tabs[index] = updated
        }
        return .none
    case .closeAllTabs:
        state.tabs.removeAll()
        state.tabOrder.removeAll()
        state.selectedTabId = nil
        return .none
    }
}

// MARK: - Layout
/// Panel visibility and size changes (left/right/bottom panels).
public enum LayoutActionType: Sendable {
    case toggleLeftPanel
    case toggleRightPanel
    case toggleBottomPanel
    case setLeftPanelWidth(Double)
    case setRightPanelWidth(Double)
    case setBottomPanelHeight(Double)
}

/// Applies a layout action, e.g. toggles panel visibility.
private func handleLayoutAction(_ state: inout LayoutState, _ action: LayoutActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .toggleLeftPanel:
        state.leftPanelVisible.toggle()
        return .none
    case .toggleRightPanel:
        state.rightPanelVisible.toggle()
        return .none
    case .toggleBottomPanel:
        state.bottomPanelVisible.toggle()
        return .none
    case .setLeftPanelWidth(let width):
        state.leftPanelWidth = max(200, min(500, width))
        return .none
    case .setRightPanelWidth(let width):
        state.rightPanelWidth = max(200, min(500, width))
        return .none
    case .setBottomPanelHeight(let height):
        state.bottomPanelHeight = max(100, min(600, height))
        return .none
    }
}

// MARK: - Theme
/// Theme changes: select a theme by id or toggle dark mode.
public enum UIThemeActionType: Sendable {
    case setTheme(String)
    case toggleDarkMode
}

/// Maps a theme id (light/dark/auto) onto the theme state.
private func handleThemeAction(_ state: inout ThemeState, _ action: UIThemeActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .setTheme(let themeId):
        switch themeId {
        case "light", Theme.xcodeLight.id:
            state.currentThemeId = Theme.xcodeLight.id
            state.isDarkMode = false
            UserDefaults.standard.set(Theme.xcodeLight.id, forKey: "UEditorTheme")
        case "dark", Theme.xcodeDark.id:
            state.currentThemeId = Theme.xcodeDark.id
            state.isDarkMode = true
            UserDefaults.standard.set(Theme.xcodeDark.id, forKey: "UEditorTheme")
        case "auto":
            state.currentThemeId = state.isDarkMode ? Theme.xcodeDark.id : Theme.xcodeLight.id
            UserDefaults.standard.set(state.currentThemeId, forKey: "UEditorTheme")
        default:
            if state.availableThemes.contains(where: { $0.id == themeId }) {
                state.currentThemeId = themeId
                UserDefaults.standard.set(themeId, forKey: "UEditorTheme")
            }
        }
        return .none
    case .toggleDarkMode:
        state.isDarkMode.toggle()
        return .none
    }
}

// MARK: - Preferences
/// Editor preference changes (font size, line height, indentation, ...).
public enum PreferencesActionType: Sendable {
    case setFontSize(Int)
    case setLineHeight(Double)
    case setIndentationSpaces(Int)
    case toggleSpellCheck(Bool)
    case toggleAutoCompletion(Bool)
}

/// Applies a preference change; values are clamped to sane ranges (font size 8...72).
private func handlePreferencesAction(_ state: inout PreferencesState, _ action: PreferencesActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .setFontSize(let size):
        state.fontSize = max(8, min(72, size))
        return .none
    case .setLineHeight(let height):
        state.lineHeight = max(1.0, min(2.5, height))
        return .none
    case .setIndentationSpaces(let spaces):
        state.indentationSpaces = max(2, min(8, spaces))
        return .none
    case .toggleSpellCheck(let enabled):
        state.spellCheckEnabled = enabled
        return .none
    case .toggleAutoCompletion(let enabled):
        state.autoCompletionEnabled = enabled
        return .none
    }
}

// MARK: - Output
/// Output panel actions: append a line, clear a tab, select the active tab.
public enum OutputActionType: Sendable {
    case appendOutput(line: String, level: String)
    case clearOutput(tabId: String)
    case setActiveOutputTab(String)
}

/// Applies an output action to the output state.
private func handleOutputAction(_ state: inout OutputState, _ action: OutputActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .appendOutput(let line, let level):
        let outputLine = OutputLine(text: line, level: level, timestamp: Date())
        state.currentTabLines.append(outputLine)
        if state.currentTabLines.count > 50000 {
            state.currentTabLines.removeFirst(10000)
        }
        return .none
    case .clearOutput(let tabId):
        state.tabOutputs[tabId] = []
        if state.activeTab == tabId {
            state.currentTabLines = []
        }
        return .none
    case .setActiveOutputTab(let tabId):
        state.activeTab = tabId
        state.currentTabLines = state.tabOutputs[tabId] ?? []
        return .none
    }
}

// MARK: - Git
/// Git actions handled directly by the root reducer.
public enum GitActionType: Sendable {
    case initializeRepository(path: String)
    case fetchBranches(repositoryPath: String)
    case switchBranch(branch: Branch)
    case stageFile(path: String)
    case unstageFile(path: String)
    case createBranch(name: String, fromBranch: String?)
    case deleteBranch(name: String)
    case commit(message: String, description: String?)
}

/// Applies a git action to `GitState` (state changes only; side effects live in `GitReducer`).
private func handleGitAction(_ state: inout GitState, _ action: GitActionType) -> Effect<AppReducer.Action> {
    switch action {
    case .initializeRepository(let path):
        state.repositoryState.repositoryPath = path
        return .none
    case .fetchBranches:
        // Async operation handled in GitReducer
        return .none
    case .switchBranch(let branch):
        state.repositoryState.currentBranch = branch.name
        return .none
    case .stageFile(let path):
        let file = StagingFile(path: path, status: .modified)
        if !state.stagingAreaState.stagedFiles.contains(where: { $0.path == path }) {
            state.stagingAreaState.stagedFiles.append(file)
        }
        state.stagingAreaState.unstagedFiles.removeAll { $0.path == path }
        return .none
    case .unstageFile(let path):
        let file = StagingFile(path: path, status: .modified)
        if !state.stagingAreaState.unstagedFiles.contains(where: { $0.path == path }) {
            state.stagingAreaState.unstagedFiles.append(file)
        }
        state.stagingAreaState.stagedFiles.removeAll { $0.path == path }
        return .none
    case .createBranch(let name, let fromBranch):
        let branch = Branch(name: name, isLocal: true, isRemote: false, isCurrentBranch: false, trackingBranch: nil, lastCommitSha: nil, lastCommitMessage: nil)
        state.repositoryState.branches.append(branch)
        return .none
    case .deleteBranch(let name):
        state.repositoryState.branches.removeAll { $0.name == name }
        return .none
    case .commit(let message, let description):
        let author = Author(name: "U-Editor", email: "editor@u-editor.local")
        let sha = UUID().uuidString
        let commit = Commit(
            sha: sha,
            author: author,
            committer: author,
            message: message,
            parentShas: []
        )
        state.commitHistoryState.commits.insert(commit, at: 0)
        return .none
    }
}

// MARK: - Chat
/// Forwards chat actions; the chat feature itself is driven by `ChatReducer`.
private func handleChatAction(_ state: inout ChatState, _ action: ChatAction) -> Effect<AppReducer.Action> {
    // Delegate to ChatReducer for full chat logic
    // This handler bridges AppState to ChatState
    // The actual message processing happens in ChatReducer
    return .none
}
