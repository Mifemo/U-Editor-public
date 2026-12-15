import Foundation

/// Orders the results of a workspace symbol search (⌘T): exact matches first, then names that start with the
/// query, names with a word that starts with it, names that contain it, and the rest (what the server found by
/// fuzzy matching). The server's order is kept inside each group.
enum SymbolRanking {
    /// Lower is better: 0 exact, 1 prefix, 2 a word of the name starts with the query, 3 contains, 4 other.
    static func rank(name: String, query: String) -> Int {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return 4 }
        let lowered = name.lowercased()
        if lowered == needle { return 0 }
        if lowered.hasPrefix(needle) { return 1 }
        if startsWord(name, with: needle) { return 2 }
        if lowered.contains(needle) { return 3 }
        return 4
    }

    /// True when a word of `name` (after "_", ".", "-", a space or inside camelCase) starts with `needle`.
    private static func startsWord(_ name: String, with needle: String) -> Bool {
        let characters = Array(name)
        var starts: [Int] = []
        for (index, character) in characters.enumerated() {
            guard index > 0 else { continue }
            let previous = characters[index - 1]
            if "_.-: ".contains(previous) || (character.isUppercase && previous.isLowercase) { starts.append(index) }
        }
        let lowered = Array(name.lowercased())
        let pattern = Array(needle)
        for start in starts where start + pattern.count <= lowered.count {
            if Array(lowered[start..<(start + pattern.count)]) == pattern { return true }
        }
        return false
    }

    /// `symbols` ordered by `rank`, at most `limit` of them.
    static func sorted(_ symbols: [WorkspaceSymbol], query: String, limit: Int = 200) -> [WorkspaceSymbol] {
        var ranked: [(offset: Int, rank: Int, symbol: WorkspaceSymbol)] = []
        for (offset, symbol) in symbols.enumerated() {
            ranked.append((offset: offset, rank: rank(name: symbol.name, query: query), symbol: symbol))
        }
        let ordered = ranked.sorted { lhs, rhs in
            lhs.rank != rhs.rank ? lhs.rank < rhs.rank : lhs.offset < rhs.offset
        }
        return ordered.prefix(limit).map { $0.symbol }
    }
}
