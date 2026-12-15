import ComposableArchitecture
import Foundation
import Combine

/// TCA Reducer for preview management
@Reducer
public struct PreviewReducer {
    // MARK: - State
    
    /// Preview state plus the pending debounce task.
    public struct State: Equatable {
        public var previewState: PreviewState = PreviewState()
        public var debounceTask: Task<Void, Never>? = nil
        
        public init() {}
    }
    
    // MARK: - Actions
    
    /// Preview actions: update content (debounced), toggle, format, scroll sync, theme, rendering results.
    public enum Action: Equatable {
        case updatePreview(content: String)
        case _debouncedUpdatePreview(content: String)
        case togglePreview
        case setFormat(PreviewFormat)
        case syncScrollFromEditor(scrollY: Double)
        case syncScrollFromPreview(scrollY: Double)
        case setRenderingState(PreviewRenderingState)
        case setRenderedContent(content: String)
        case setRenderedPDF(path: URL, pageCount: Int)
        case setTheme(PreviewTheme)
        case setScrollSyncMode(ScrollSyncMode)
        case selectPage(Int)
        case _cancelDebounce
    }
    
    @Dependency(\.continuousClock) var clock
    
    // MARK: - Reducer Body
    
    public var body: some Reducer<State, Action> {
        Reduce { state, action in
            switch action {
            case .updatePreview(let content):
                state.debounceTask?.cancel()
                
                // Capture the debounce interval before entering the async closure
                let debounceMs = state.previewState.previewConfig.debounceIntervalMs
                
                return .run { send in
                    do {
                        try await clock.sleep(for: .milliseconds(debounceMs))
                        await send(._debouncedUpdatePreview(content: content))
                    } catch {
                        // Debounce was cancelled, ignore
                    }
                }
                
            case ._debouncedUpdatePreview(let content):
                state.previewState = state.previewState.copy(renderingState: .rendering)
                return .concatenate(
                    .send(.setRenderingState(.rendering)),
                    .send(.setRenderedContent(content: content))
                )
                
            case .togglePreview:
                state.previewState.isPreviewVisible.toggle()
                return .none
                
            case .setFormat(let format):
                state.previewState.previewFormat = format
                return .none
                
            case .syncScrollFromEditor(let scrollY):
                guard !state.previewState.isScrollSyncing else { return .none }
                guard state.previewState.previewConfig.scrollSyncMode != .disabled else { return .none }
                
                state.previewState.editorScrollY = scrollY
                
                if state.previewState.previewConfig.scrollSyncMode == .bidirectional ||
                   state.previewState.previewConfig.scrollSyncMode == .editorToPreview {
                    state.previewState.previewScrollY = scrollY
                }
                return .none
                
            case .syncScrollFromPreview(let scrollY):
                guard !state.previewState.isScrollSyncing else { return .none }
                guard state.previewState.previewConfig.scrollSyncMode != .disabled else { return .none }
                
                state.previewState.previewScrollY = scrollY
                
                if state.previewState.previewConfig.scrollSyncMode == .bidirectional ||
                   state.previewState.previewConfig.scrollSyncMode == .previewToEditor {
                    state.previewState.editorScrollY = scrollY
                }
                return .none
                
            case .setRenderingState(let renderingState):
                state.previewState.renderingState = renderingState
                return .none
                
            case .setRenderedContent(let content):
                state.previewState.renderedHTML = content
                state.previewState.renderingState = .success
                state.previewState.lastUpdateTimestamp = Date()
                return .none
                
            case .setRenderedPDF(let path, let pageCount):
                state.previewState.renderedPDFPath = path
                state.previewState.totalPages = pageCount
                state.previewState.selectedPageNumber = 1
                state.previewState.renderingState = .success
                state.previewState.lastUpdateTimestamp = Date()
                return .none
                
            case .setTheme(let theme):
                var config = state.previewState.previewConfig
                config.theme = theme
                state.previewState.previewConfig = config
                return .none
                
            case .setScrollSyncMode(let mode):
                var config = state.previewState.previewConfig
                config.scrollSyncMode = mode
                state.previewState.previewConfig = config
                return .none
                
            case .selectPage(let pageNumber):
                state.previewState.selectedPageNumber = max(1, min(pageNumber, state.previewState.totalPages))
                return .none
                
            case ._cancelDebounce:
                state.debounceTask?.cancel()
                state.debounceTask = nil
                return .none
            }
        }
    }
}

// MARK: - View Model Wrapper

/// `ObservableObject` wrapper around `PreviewReducer` for SwiftUI.
@MainActor
public final class PreviewViewModel: ObservableObject {
    @Published public var state: PreviewReducer.State
    
    private let store: StoreOf<PreviewReducer>
    private var cancellables: [AnyCancellable] = []
    
    public init(initialState: PreviewReducer.State = PreviewReducer.State()) {
        self.state = initialState
        self.store = Store(initialState: initialState, reducer: {
            PreviewReducer()
        })
        
        observeStateChanges()
    }
    
    private func observeStateChanges() {
        // Simple state binding for ObservableObject
    }
    
    // MARK: - Public Interface
    
    public func updatePreview(content: String) {
        store.send(.updatePreview(content: content))
    }
    
    public func togglePreview() {
        store.send(.togglePreview)
    }
    
    public func setFormat(_ format: PreviewFormat) {
        store.send(.setFormat(format))
    }
    
    public func syncScrollFromEditor(_ scrollY: Double) {
        store.send(.syncScrollFromEditor(scrollY: scrollY))
    }
    
    public func syncScrollFromPreview(_ scrollY: Double) {
        store.send(.syncScrollFromPreview(scrollY: scrollY))
    }
    
    public func setTheme(_ theme: PreviewTheme) {
        store.send(.setTheme(theme))
    }
    
    public func setScrollSyncMode(_ mode: ScrollSyncMode) {
        store.send(.setScrollSyncMode(mode))
    }
    
    public func selectPage(_ pageNumber: Int) {
        store.send(.selectPage(pageNumber))
    }
    
    public func cancelDebounce() {
        store.send(._cancelDebounce)
    }
}
