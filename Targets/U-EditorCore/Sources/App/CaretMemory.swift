import Foundation

/// The caret line of recently edited files, so reopening a file continues where you left off.
enum CaretMemory {
    static let key = "editor.caretMemory"
    static let limit = 300

    private static var cache: [String: Int]?
    private static var saveWork: DispatchWorkItem?

    static func line(for path: String, defaults: UserDefaults = .standard) -> Int? {
        load(defaults)[path]
    }

    static func remember(line: Int, for path: String, defaults: UserDefaults = .standard) {
        var lines = load(defaults)
        guard lines[path] != line else { return }
        lines[path] = line
        if lines.count > limit {
            // Forget arbitrary old entries; exact LRU order is not worth storing.
            for stale in lines.keys.prefix(lines.count - limit) where stale != path { lines.removeValue(forKey: stale) }
        }
        cache = lines
        saveWork?.cancel()
        let work = DispatchWorkItem { defaults.set(lines, forKey: key) }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private static func load(_ defaults: UserDefaults) -> [String: Int] {
        if let cache { return cache }
        let stored = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        cache = stored
        return stored
    }
}
