import Foundation

// MARK: - Tab Model

/// One open document tab: id, title, file URL, editor and preview state, dirty flag.
public struct TabModel: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var filePath: URL?
    public var editorState: EditorState
    public var previewState: EditorPreviewState?
    public var isModified: Bool
    public var createdAt: Date
    
    /// Creates a tab with defaults for editor/preview state.
    public init(
        id: UUID = UUID(),
        title: String,
        filePath: URL? = nil,
        editorState: EditorState = EditorState(),
        previewState: EditorPreviewState? = nil,
        isModified: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.filePath = filePath
        self.editorState = editorState
        self.previewState = previewState
        self.isModified = isModified
        self.createdAt = createdAt
    }
}

// MARK: - Editor State (Placeholder)

/// Per-tab editor view state: cursor, scroll offset and selected text.
public struct EditorState: Codable, Equatable, Sendable {
    public var cursorPosition: Int = 0
    public var scrollPosition: CGPoint = .zero
    public var selectedText: String = ""
    
    /// Creates the default state (cursor at 0, no selection).
    public init() {}

    /// Flattened keys: `CGPoint` is stored as `scrollX`/`scrollY`.
    private enum CodingKeys: String, CodingKey {
        case cursorPosition
        case scrollX
        case scrollY
        case selectedText
    }

    /// Decodes the state; scroll offsets default to 0 if missing in older saves.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cursorPosition = try container.decode(Int.self, forKey: .cursorPosition)
        let scrollX = try container.decodeIfPresent(Double.self, forKey: .scrollX) ?? 0
        let scrollY = try container.decodeIfPresent(Double.self, forKey: .scrollY) ?? 0
        scrollPosition = CGPoint(x: scrollX, y: scrollY)
        selectedText = try container.decode(String.self, forKey: .selectedText)
    }

    /// Encodes the state using the flattened scroll keys.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(cursorPosition, forKey: .cursorPosition)
        try container.encode(scrollPosition.x, forKey: .scrollX)
        try container.encode(scrollPosition.y, forKey: .scrollY)
        try container.encode(selectedText, forKey: .selectedText)
    }
}

// MARK: - Editor Preview State (Placeholder)

/// Per-tab preview pane state: visibility and scroll offset.
public struct EditorPreviewState: Codable, Equatable, Sendable {
    public var isVisible: Bool = false
    public var scrollPosition: CGPoint = .zero
    
    public init() {}

    /// Maps Swift property names to their serialized (JSON) keys.
    private enum CodingKeys: String, CodingKey {
        case isVisible
        case scrollX
        case scrollY
    }

    /// Decodes the value from its serialized form.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isVisible = try container.decode(Bool.self, forKey: .isVisible)
        let scrollX = try container.decodeIfPresent(Double.self, forKey: .scrollX) ?? 0
        let scrollY = try container.decodeIfPresent(Double.self, forKey: .scrollY) ?? 0
        scrollPosition = CGPoint(x: scrollX, y: scrollY)
    }

    /// Encodes the value into its serialized form.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isVisible, forKey: .isVisible)
        try container.encode(scrollPosition.x, forKey: .scrollX)
        try container.encode(scrollPosition.y, forKey: .scrollY)
    }
}

// MARK: - Tab Manager State

/// All tabs, the selected tab and the tab order; can persist itself to `UserDefaults`.
public struct TabManagerState: Codable, Equatable, Sendable {
    public var tabs: [TabModel] = []
    public var selectedTabId: UUID?
    public var tabOrder: [UUID] = []
    
    public init(
        tabs: [TabModel] = [],
        selectedTabId: UUID? = nil,
        tabOrder: [UUID] = []
    ) {
        self.tabs = tabs
        self.selectedTabId = selectedTabId
        self.tabOrder = tabOrder
    }
    
    public var selectedTab: TabModel? {
        guard let selectedTabId else { return nil }
        return tabs.first { $0.id == selectedTabId }
    }
    
    /// Writes the tab state as JSON to `UserDefaults` (key `UEditorTabManager`).
    public func save() {
        let encoder = JSONEncoder()
        if let encoded = try? encoder.encode(self) {
            UserDefaults.standard.set(encoded, forKey: "UEditorTabManager")
        }
    }
    
    /// Reads the saved tab state, or an empty state if none exists or it cannot be decoded.
    public static func load() -> TabManagerState {
        guard let data = UserDefaults.standard.data(forKey: "UEditorTabManager") else {
            return TabManagerState()
        }
        let decoder = JSONDecoder()
        if let decoded = try? decoder.decode(TabManagerState.self, from: data) {
            return decoded
        }
        return TabManagerState()
    }
}

// MARK: - Tab Ordering

/// Pure rules for ordering tabs. The tab strip (drag and drop), Window ▸ Move Tab Left/Right and the VoiceOver
/// actions all go through here, so they cannot disagree. Every function returns a new array and never traps: an
/// unknown id or a move that changes nothing returns the input unchanged.
public enum TabOrdering {
    /// Which side of the target tab a moved tab lands on.
    public enum Placement: Equatable, Sendable {
        case before
        case after
    }

    /// Moves the tab `id` next to the tab `target`.
    public static func move<Element: Identifiable>(
        _ id: Element.ID, _ placement: Placement, of target: Element.ID, in tabs: [Element]
    ) -> [Element] {
        guard id != target,
              let from = tabs.firstIndex(where: { $0.id == id }),
              tabs.contains(where: { $0.id == target }) else { return tabs }
        var result = tabs
        let moved = result.remove(at: from)
        guard let targetIndex = result.firstIndex(where: { $0.id == target }) else { return tabs }
        result.insert(moved, at: placement == .before ? targetIndex : targetIndex + 1)
        return result
    }

    /// Moves the tab `id` one place to the left (no change at the left edge).
    public static func moveLeft<Element: Identifiable>(_ id: Element.ID, in tabs: [Element]) -> [Element] {
        guard let index = tabs.firstIndex(where: { $0.id == id }), index > 0 else { return tabs }
        var result = tabs
        result.swapAt(index, index - 1)
        return result
    }

    /// Moves the tab `id` one place to the right (no change at the right edge).
    public static func moveRight<Element: Identifiable>(_ id: Element.ID, in tabs: [Element]) -> [Element] {
        guard let index = tabs.firstIndex(where: { $0.id == id }), index < tabs.count - 1 else { return tabs }
        var result = tabs
        result.swapAt(index, index + 1)
        return result
    }

    /// Whether the tab `id` has a neighbour on its left.
    public static func canMoveLeft<Element: Identifiable>(_ id: Element.ID, in tabs: [Element]) -> Bool {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
        return index > 0
    }

    /// Whether the tab `id` has a neighbour on its right.
    public static func canMoveRight<Element: Identifiable>(_ id: Element.ID, in tabs: [Element]) -> Bool {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return false }
        return index < tabs.count - 1
    }

    /// The position (0...count) at which a tab from elsewhere lands when dropped before or after `target`.
    /// An unknown target means the end of the strip.
    public static func insertionIndex<Element: Identifiable>(
        _ placement: Placement, of target: Element.ID?, in tabs: [Element]
    ) -> Int {
        guard let target, let index = tabs.firstIndex(where: { $0.id == target }) else { return tabs.count }
        return placement == .before ? index : index + 1
    }

    /// `tabs` with `tab` inserted at `index` (clamped to the valid range). A tab with the same id moves instead.
    public static func inserting<Element: Identifiable>(_ tab: Element, at index: Int, in tabs: [Element]) -> [Element] {
        var result = tabs.filter { $0.id != tab.id }
        result.insert(tab, at: max(0, min(index, result.count)))
        return result
    }

    /// "Moved to position 2 of 5", spoken after a tab was moved with VoiceOver or the menu.
    public static func positionAnnouncement<Element: Identifiable>(of id: Element.ID, in tabs: [Element]) -> String? {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return nil }
        return "Moved to position \(index + 1) of \(tabs.count)"
    }
}

// MARK: - Tab Drag Payload

/// What a dragged tab carries: where it comes from and which file it shows. Tabs of untitled documents can be
/// reordered inside their own window but not moved to another window (their text exists only in memory).
public struct TabDragPayload: Codable, Equatable, Sendable {
    /// The tab strip (window) the drag started in.
    public var strip: String
    public var tabId: String
    public var path: String

    public init(strip: String, tabId: String, path: String) {
        self.strip = strip
        self.tabId = tabId
        self.path = path
    }

    /// The JSON form carried by the drag.
    public func encoded() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    /// Reads a payload back; nil for anything that is not one.
    public static func decode(_ data: Data) -> TabDragPayload? {
        try? JSONDecoder().decode(TabDragPayload.self, from: data)
    }
}
