import Foundation

/// What a language server said it can do in the `initialize` response, reduced to the features the editor asks
/// about before it sends a request (hierarchies, code lens, semantic tokens, lazily resolved code actions).
/// Read leniently: a server with an unusual capability shape simply gets fewer features.
struct LSPServerFeatures: Sendable, Equatable {
    var callHierarchy = false
    var typeHierarchy = false
    var inlayHints = false
    var codeLens = false
    /// `codeLensProvider.resolveProvider`: lenses without a command must be resolved one by one.
    var codeLensResolve = false
    /// `codeActionProvider.resolveProvider`: actions may come without an edit and need `codeAction/resolve`.
    var codeActionResolve = false
    var semanticTokensFull = false
    var semanticTokensLegend: SemanticTokensLegend?
}

extension LSPServerFeatures: Decodable {
    /// The `initialize` result; only `capabilities` matters here.
    private struct Wire: Decodable {
        let capabilities: [String: AnyCodable]?
    }

    /// `semanticTokensProvider`: the legend and whether whole documents can be requested.
    private struct SemanticProvider: Decodable {
        let legend: SemanticTokensLegend?
        let full: AnyCodable?
    }

    init(from decoder: Decoder) throws {
        self.init()
        let wire = try Wire(from: decoder)
        let caps = wire.capabilities ?? [:]
        callHierarchy = Self.enabled(caps["callHierarchyProvider"])
        typeHierarchy = Self.enabled(caps["typeHierarchyProvider"])
        inlayHints = Self.enabled(caps["inlayHintProvider"])
        codeLens = Self.enabled(caps["codeLensProvider"])
        codeLensResolve = Self.enabled(caps["codeLensProvider"]?.member("resolveProvider"))
        codeActionResolve = Self.enabled(caps["codeActionProvider"]?.member("resolveProvider"))
        if let provider = caps["semanticTokensProvider"],
           let data = try? JSONEncoder().encode(provider),
           let decoded = try? JSONDecoder().decode(SemanticProvider.self, from: data),
           let legend = decoded.legend {
            semanticTokensLegend = legend
            semanticTokensFull = Self.enabled(decoded.full)
        }
    }

    /// True for `true` and for an options object (the spec allows both for most providers).
    private static func enabled(_ value: AnyCodable?) -> Bool {
        switch value {
        case .bool(let flag)?: return flag
        case .object?: return true
        default: return false
        }
    }
}
