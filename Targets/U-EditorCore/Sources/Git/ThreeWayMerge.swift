import Foundation

/// The model behind the 3-way merge editor: the conflicted file as plain text and conflict blocks, each with the
/// side chosen so far. Built on `Conflict3WayParser`.
struct ThreeWayMerge: Equatable, Sendable {
    enum Choice: String, Equatable, Sendable, CaseIterable {
        /// Not decided: the result keeps the conflict markers.
        case unresolved
        case ours, theirs
        /// Ours followed by theirs.
        case both
        /// Theirs followed by ours.
        case bothReversed
        /// The common ancestor (only when the file has diff3 markers).
        case base
    }

    struct Conflict: Equatable, Sendable {
        var ours: [String]
        var base: [String]?
        var theirs: [String]
        var choice: Choice = .unresolved

        /// The lines this conflict contributes to the result.
        var resolvedLines: [String] {
            switch choice {
            case .unresolved:
                var lines = ["<<<<<<< ours"] + ours
                if let base { lines += ["||||||| base"] + base }
                return lines + ["======="] + theirs + [">>>>>>> theirs"]
            case .ours: return ours
            case .theirs: return theirs
            case .both: return ours + theirs
            case .bothReversed: return theirs + ours
            case .base: return base ?? []
            }
        }
    }

    enum Block: Equatable, Sendable {
        case text([String])
        case conflict(Conflict)
    }

    private(set) var blocks: [Block]

    init(blocks: [Block]) { self.blocks = blocks }

    /// Parses `text` (nil when it has no conflicts).
    init?(text: String) {
        let parser = Conflict3WayParser()
        guard parser.hasConflicts(text) else { return nil }
        var blocks: [Block] = []
        var plain: [String] = []
        var ours: [String]?
        var base: [String]?
        func lines(_ content: String) -> [String] { content.isEmpty ? [] : content.components(separatedBy: "\n") }
        for section in parser.parse(text) {
            switch section.type {
            case .normal: plain.append(section.content)
            case .ours:
                if !plain.isEmpty { blocks.append(.text(plain)); plain = [] }
                ours = lines(section.content)
                base = nil
            case .base: base = lines(section.content)
            case .theirs:
                blocks.append(.conflict(Conflict(ours: ours ?? [], base: base, theirs: lines(section.content))))
                ours = nil
                base = nil
            }
        }
        if !plain.isEmpty { blocks.append(.text(plain)) }
        self.blocks = blocks
    }

    /// Indexes into `blocks` of the conflicts, in order.
    var conflictIndices: [Int] {
        blocks.indices.filter { if case .conflict = blocks[$0] { return true } else { return false } }
    }

    var conflictCount: Int { conflictIndices.count }

    var unresolvedCount: Int {
        blocks.reduce(0) { count, block in
            if case .conflict(let conflict) = block, conflict.choice == .unresolved { return count + 1 }
            return count
        }
    }

    var isFullyResolved: Bool { unresolvedCount == 0 }

    /// The `n`-th conflict (0-based), or nil.
    func conflict(_ n: Int) -> Conflict? {
        let indices = conflictIndices
        guard indices.indices.contains(n), case .conflict(let conflict) = blocks[indices[n]] else { return nil }
        return conflict
    }

    /// Chooses a side for the `n`-th conflict. `.base` is ignored when there is no base.
    mutating func resolve(_ n: Int, _ choice: Choice) {
        let indices = conflictIndices
        guard indices.indices.contains(n), case .conflict(var conflict) = blocks[indices[n]] else { return }
        if choice == .base && conflict.base == nil { return }
        conflict.choice = choice
        blocks[indices[n]] = .conflict(conflict)
    }

    /// Chooses `choice` for every conflict that is still unresolved.
    mutating func resolveAll(_ choice: Choice) {
        for n in 0..<conflictCount where conflict(n)?.choice == .unresolved { resolve(n, choice) }
    }

    /// The merged text; unresolved conflicts keep their markers.
    var result: String {
        blocks.flatMap { block -> [String] in
            switch block {
            case .text(let lines): return lines
            case .conflict(let conflict): return conflict.resolvedLines
            }
        }.joined(separator: "\n")
    }
}
