import Foundation

/// One line that matched a project search.
struct ProjectSearchMatch: Identifiable, Hashable, Sendable {
    let id = UUID()
    let path: String
    /// 0-based line.
    let line: Int
    /// The match within `lineText` (UTF-16).
    let range: NSRange
    let lineText: String

    static func == (lhs: ProjectSearchMatch, rhs: ProjectSearchMatch) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ProjectSearchOptions: Equatable, Sendable {
    var caseSensitive = false
    var regex = false
    var wholeWord = false
    /// Only files whose name matches one of these comma-separated globs ("*.swift, *.md"); empty = all.
    var include = ""
}

/// A TODO / FIXME / … comment found in the project.
struct TodoItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let path: String
    /// 0-based line.
    let line: Int
    let kind: String
    let text: String

    static func == (lhs: TodoItem, rhs: TodoItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Find and replace across the project, and the TODO list (ported from Xcode-Markdown's ProjectSearchService and
/// TodoScanner). Skips the folders excluded in Settings, hidden files (unless shown), large and binary files.
/// Safe to call off the main thread.
enum ProjectSearch {
    static let maxFileBytes = 2_000_000
    static let maxResults = 5000

    static func search(_ query: String, in root: String, options: ProjectSearchOptions,
                       excluded: Set<String>, showHidden: Bool) -> [ProjectSearchMatch] {
        guard !query.isEmpty, let regex = makeRegex(query, options: options) else { return [] }
        var results: [ProjectSearchMatch] = []
        for file in textFiles(in: root, excluded: excluded, showHidden: showHidden, include: options.include) {
            guard let content = readText(file) else { continue }
            for (index, line) in content.components(separatedBy: "\n").enumerated() {
                let ns = line as NSString
                for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) where match.range.length > 0 {
                    results.append(ProjectSearchMatch(path: file, line: index, range: match.range, lineText: line))
                    if results.count >= maxResults { return results }
                }
            }
        }
        return results
    }

    /// Replaces every match in the project's files (except `skipping`, e.g. files with unsaved edits).
    /// Returns the changed files and the number of replacements.
    static func replaceAll(_ query: String, with replacement: String, in root: String, options: ProjectSearchOptions,
                           excluded: Set<String>, showHidden: Bool, skipping: Set<String> = []) -> (files: [String], count: Int) {
        guard !query.isEmpty, let regex = makeRegex(query, options: options) else { return ([], 0) }
        // A literal search inserts the replacement as typed ($ and \ are not template syntax).
        let template = options.regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var changed: [String] = []
        var total = 0
        // Compare resolved paths: the walk may report /private/var/… for a file the editor knows as /var/….
        let skipped = Set(skipping.map { ($0 as NSString).resolvingSymlinksInPath })
        for file in textFiles(in: root, excluded: excluded, showHidden: showHidden, include: options.include)
        where !skipping.contains(file) && !skipped.contains((file as NSString).resolvingSymlinksInPath) {
            guard let read = readTextAndEncoding(file) else { continue }
            let (replaced, count) = replaceMatches(in: read.text, regex: regex, template: template)
            guard count > 0 else { continue }
            // Written back in the encoding it was read in (a Latin-1 file stays Latin-1).
            if (try? replaced.write(toFile: file, atomically: true, encoding: read.encoding)) != nil {
                changed.append(file)
                total += count
            }
        }
        return (changed, total)
    }

    /// Replaces the matches line by line, as the search lists them (so `^`, `$` and `\s` mean the same in both), and
    /// only non-empty matches (`x*` does not insert the replacement between every character).
    static func replaceMatches(in text: String, regex: NSRegularExpression, template: String) -> (text: String, count: Int) {
        var count = 0
        let lines = text.components(separatedBy: "\n").map { line -> String in
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: (line as NSString).length))
                .filter { $0.range.length > 0 }
            guard !matches.isEmpty else { return line }
            let result = NSMutableString(string: line)
            for match in matches.reversed() {
                let replacement = regex.replacementString(for: match, in: line, offset: 0, template: template)
                result.replaceCharacters(in: match.range, with: replacement)
            }
            count += matches.count
            return result as String
        }
        return (lines.joined(separator: "\n"), count)
    }

    static let todoKinds = ["TODO", "FIXME", "HACK", "XXX", "BUG", "NOTE", "OPTIMIZE"]
    private static let todoPattern = try? NSRegularExpression(pattern: "\\b(TODO|FIXME|HACK|XXX|BUG|NOTE|OPTIMIZE)\\b[:(\\s-]*(.*)")

    static func todos(in root: String, excluded: Set<String>, showHidden: Bool, limit: Int = 3000) -> [TodoItem] {
        var items: [TodoItem] = []
        for file in textFiles(in: root, excluded: excluded, showHidden: showHidden, include: "") {
            guard let content = readText(file) else { continue }
            items += todos(inText: content, path: file)
            if items.count >= limit { return Array(items.prefix(limit)) }
        }
        return items
    }

    static func todos(inText text: String, path: String) -> [TodoItem] {
        guard let pattern = todoPattern else { return [] }
        var items: [TodoItem] = []
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            let ns = line as NSString
            guard let match = pattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let kind = ns.substring(with: match.range(at: 1))
            var detail = match.range(at: 2).location != NSNotFound ? ns.substring(with: match.range(at: 2)) : ""
            detail = detail.replacingOccurrences(of: "\\s*(\\*/|-->)\\s*$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            items.append(TodoItem(path: path, line: index, kind: kind, text: detail))
        }
        return items
    }

    // MARK: Helpers

    static func makeRegex(_ query: String, options: ProjectSearchOptions) -> NSRegularExpression? {
        var pattern = options.regex ? query : NSRegularExpression.escapedPattern(for: query)
        if options.wholeWord { pattern = "\\b(?:\(pattern))\\b" }
        return try? NSRegularExpression(pattern: pattern, options: options.caseSensitive ? [] : [.caseInsensitive])
    }

    /// Text files below `root` (sorted by path).
    static func textFiles(in root: String, excluded: Set<String>, showHidden: Bool, include: String) -> [String] {
        let globs = include.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let manager = FileManager.default
        let rootURL = URL(fileURLWithPath: root)
        guard let enumerator = manager.enumerator(at: rootURL,
                                                  includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
                                                  options: showHidden ? [] : [.skipsHiddenFiles]) else { return [] }
        var files: [String] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                if excluded.contains(name) { enumerator.skipDescendants() }
                continue
            }
            guard values?.isRegularFile == true, !excluded.contains(name) else { continue }
            if let size = values?.fileSize, size > maxFileBytes { continue }
            if !globs.isEmpty && !globs.contains(where: { matches(name, glob: $0) }) { continue }
            files.append(url.path)
        }
        return files.sorted()
    }

    /// `*` and `?` wildcards, case-insensitive ("*.md", "test_*").
    static func matches(_ name: String, glob: String) -> Bool {
        let pattern = "^" + NSRegularExpression.escapedPattern(for: glob)
            .replacingOccurrences(of: "\\*", with: ".*")
            .replacingOccurrences(of: "\\?", with: ".") + "$"
        return name.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The file as text, or nil for binary (NUL in the first 4 KB) and unreadable files.
    static func readText(_ path: String) -> String? {
        readTextAndEncoding(path)?.text
    }

    static func readTextAndEncoding(_ path: String) -> (text: String, encoding: String.Encoding)? {
        guard let data = FileManager.default.contents(atPath: path), data.count <= maxFileBytes,
              !data.prefix(4096).contains(0) else { return nil }
        if let text = String(data: data, encoding: .utf8) { return (text, .utf8) }
        return String(data: data, encoding: .isoLatin1).map { ($0, .isoLatin1) }
    }
}
