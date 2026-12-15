import Foundation

// Call hierarchy (`textDocument/prepareCallHierarchy`, `callHierarchy/incomingCalls|outgoingCalls`) and type
// hierarchy (`textDocument/prepareTypeHierarchy`, `typeHierarchy/supertypes|subtypes`).

/// Which way a hierarchy panel looks: who calls a function, what it calls, a type's parents or its children.
enum HierarchyKind: String, CaseIterable, Sendable, Identifiable {
    case callers, callees, supertypes, subtypes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .callers: return "Callers"
        case .callees: return "Callees"
        case .supertypes: return "Supertypes"
        case .subtypes: return "Subtypes"
        }
    }

    /// Call hierarchy (callers, callees) or type hierarchy (supertypes, subtypes).
    var isCallHierarchy: Bool { self == .callers || self == .callees }

    /// The request that turns the symbol at the caret into hierarchy items.
    var prepareMethod: String {
        isCallHierarchy ? "textDocument/prepareCallHierarchy" : "textDocument/prepareTypeHierarchy"
    }

    /// The request that lists the neighbours of one item.
    var expandMethod: String {
        switch self {
        case .callers: return "callHierarchy/incomingCalls"
        case .callees: return "callHierarchy/outgoingCalls"
        case .supertypes: return "typeHierarchy/supertypes"
        case .subtypes: return "typeHierarchy/subtypes"
        }
    }

    /// The directions that share a panel: callers and callees, or supertypes and subtypes.
    var directions: [HierarchyKind] {
        isCallHierarchy ? [.callers, .callees] : [.supertypes, .subtypes]
    }
}

/// A `CallHierarchyItem` or `TypeHierarchyItem`: a function or type with the place of its name.
struct HierarchyItem: Identifiable, Sendable {
    let name: String
    let detail: String?
    let kind: SymbolNode.Kind
    let uri: String
    let path: String
    /// Where the name is (`selectionRange.start`), 0-based.
    let line: Int
    let character: Int
    /// The item as the server sent it: the follow-up requests need it back unchanged (it carries private `data`).
    let raw: AnyCodable

    /// Stable for the same declaration, so a tree can tell its nodes apart.
    var id: String { "\(uri)#\(line):\(character)#\(name)" }

    var systemImage: String {
        SymbolNode(name: name, kind: kind, startLine: line, endLine: line, selectionLine: line).systemImage
    }

    /// "file.swift:12", the place shown under the name.
    var locationText: String { "\((path as NSString).lastPathComponent):\(line + 1)" }

    /// Reads an item; nil without a name or a file uri.
    init?(raw: AnyCodable) {
        guard let name = raw.member("name")?.stringValue,
              let uri = raw.member("uri")?.stringValue,
              let path = URL(string: uri)?.path, !path.isEmpty else { return nil }
        let start = raw.member("selectionRange")?.member("start") ?? raw.member("range")?.member("start")
        self.name = name
        self.detail = raw.member("detail")?.stringValue
        self.kind = SymbolNode.Kind(rawValue: raw.member("kind")?.intValue ?? 0) ?? .object
        self.uri = uri
        self.path = path
        self.line = start?.member("line")?.intValue ?? 0
        self.character = start?.member("character")?.intValue ?? 0
        self.raw = raw
    }
}

/// `CallHierarchyItem[] | TypeHierarchyItem[] | null`: the answer of the `prepare…` requests and of
/// `typeHierarchy/supertypes|subtypes`.
struct HierarchyItemsResponse: Decodable {
    let items: [HierarchyItem]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            items = []
            return
        }
        let raws = (try? container.decode([AnyCodable].self)) ?? []
        items = raws.compactMap { HierarchyItem(raw: $0) }
    }
}

/// `CallHierarchyIncomingCall[] | CallHierarchyOutgoingCall[] | null`: the item is `from` (callers) or `to` (callees).
struct HierarchyCallsResponse: Decodable {
    let items: [HierarchyItem]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            items = []
            return
        }
        let raws = (try? container.decode([AnyCodable].self)) ?? []
        items = raws.compactMap { entry -> HierarchyItem? in
            guard let node = entry.member("from") ?? entry.member("to") else { return nil }
            return HierarchyItem(raw: node)
        }
    }
}
