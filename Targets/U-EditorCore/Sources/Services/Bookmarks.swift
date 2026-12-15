import Foundation

/// Bookmarked lines (0-based) per file, kept across launches (Navigate ▸ Toggle Bookmark).
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()
    static let key = "bookmarks"

    @Published private(set) var lines: [String: Set<Int>]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.dictionary(forKey: Self.key) as? [String: [Int]] ?? [:]
        lines = stored.mapValues(Set.init)
    }

    func lines(for path: String?) -> Set<Int> {
        path.flatMap { lines[$0] } ?? []
    }

    /// Adds or removes the bookmark; returns true when the line is now bookmarked.
    @discardableResult
    func toggle(_ line: Int, in path: String) -> Bool {
        var set = lines[path] ?? []
        let added = set.insert(line).inserted
        if !added { set.remove(line) }
        lines[path] = set.isEmpty ? nil : set
        save()
        return added
    }

    func removeAll(in path: String? = nil) {
        if let path { lines[path] = nil } else { lines = [:] }
        save()
    }

    /// Every bookmark, by file then line.
    var all: [(path: String, line: Int)] {
        lines.keys.sorted().flatMap { path in (lines[path] ?? []).sorted().map { (path, $0) } }
    }

    private func save() {
        defaults.set(lines.mapValues { Array($0).sorted() }, forKey: Self.key)
    }

    /// The next (or previous) bookmarked line after `line`, wrapping around.
    static func next(from line: Int, in lines: Set<Int>, forward: Bool) -> Int? {
        let sorted = lines.sorted()
        if forward { return sorted.first { $0 > line } ?? sorted.first }
        return sorted.last { $0 < line } ?? sorted.last
    }
}
