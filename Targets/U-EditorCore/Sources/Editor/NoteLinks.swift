import Foundation

/// Wiki-links (`[[Note]]`, `[[Note#Heading]]`, `[[Note|shown text]]`), tags (`#tag`, front-matter `tags:`) and the
/// links between the notes of a folder (backlinks, unlinked mentions).
enum NoteLinks {
    struct WikiLink: Equatable {
        /// The whole `[[…]]` (UTF-16).
        var range: NSRange
        var target: String
        var heading: String?
        var alias: String?
    }

    static let noteExtensions: Set<String> = ["md", "markdown", "mdown", "txt"]

    private static let wikiLink = try! NSRegularExpression(pattern: #"(?<!!)\[\[([^\[\]\|#\n]+)(?:#([^\[\]\|\n]+))?(?:\|([^\[\]\n]+))?\]\]"#)

    static func wikiLinks(in text: String) -> [WikiLink] {
        let ns = text as NSString
        let code = codeRanges(in: text)
        return wikiLink.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard !code.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { return nil }
            func group(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range).trimmingCharacters(in: .whitespaces)
            }
            return WikiLink(range: match.range, target: group(1) ?? "", heading: group(2), alias: group(3))
        }
    }

    /// The wiki-link containing `location`.
    static func wikiLink(at location: Int, in text: String) -> WikiLink? {
        wikiLinks(in: text).first { NSLocationInRange(location, $0.range) }
    }

    /// The note a link target names: an exact relative path (`folder/Note.md`, or `folder/Note` for a Markdown
    /// file), else a Markdown file with that name anywhere (the shortest path wins), else another note file with
    /// that name. Case-insensitive.
    static func resolve(_ target: String, in files: [String], relativeTo root: String) -> String? {
        let wanted = target.trimmingCharacters(in: .whitespaces).lowercased()
        func strip(_ path: String) -> String {
            noteExtensions.contains((path as NSString).pathExtension.lowercased()) ? (path as NSString).deletingPathExtension : path
        }
        let wantedWithoutExtension = strip(wanted)
        let wantedName = (wantedWithoutExtension as NSString).lastPathComponent
        let notes = files.filter { noteExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
        func isMarkdown(_ path: String) -> Bool { ["md", "markdown", "mdown"].contains((path as NSString).pathExtension.lowercased()) }
        func relative(_ path: String) -> String {
            (path.hasPrefix(root + "/") ? String(path.dropFirst(root.count + 1)) : path).lowercased()
        }
        if let exact = notes.first(where: { relative($0) == wanted }) { return exact }
        if let exact = notes.first(where: { isMarkdown($0) && strip(relative($0)) == wantedWithoutExtension }) {
            return exact
        }
        func named(_ path: String) -> Bool {
            strip((path as NSString).lastPathComponent.lowercased()) == wantedName
        }
        let byName = notes.filter(named).sorted { a, b in
            isMarkdown(a) != isMarkdown(b) ? isMarkdown(a) : a.count < b.count
        }
        return byName.first
    }

    /// The note's title for links: its file name without extension.
    static func title(of path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    // MARK: Tags

    private static let inlineTag = try! NSRegularExpression(pattern: #"(?<![\w&/#])#([\p{L}\p{N}_][\p{L}\p{N}_\-/]*)"#)

    /// `#tags` in the text (not headings, code or URLs) and front-matter `tags:`; lowercased, without "#", unique.
    static func tags(in text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ tag: String) {
            let cleaned = tag.trimmingCharacters(in: CharacterSet(charactersIn: " \"'#")).lowercased()
            guard !cleaned.isEmpty, cleaned.contains(where: { !$0.isNumber }), seen.insert(cleaned).inserted else { return }
            result.append(cleaned)
        }
        frontMatterTags(in: text).forEach(add)
        let ns = text as NSString
        let excluded = codeRanges(in: text) + (frontMatterRange(in: text).map { [$0] } ?? [])
        for match in inlineTag.matches(in: text, range: NSRange(location: 0, length: ns.length))
        where !excluded.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
            add(ns.substring(with: match.range(at: 1)))
        }
        return result
    }

    /// `tags: [a, b]`, `tags: a, b` or a `tags:` list in YAML front matter.
    static func frontMatterTags(in text: String) -> [String] {
        guard let range = frontMatterRange(in: text) else { return [] }
        let lines = (text as NSString).substring(with: range).components(separatedBy: "\n")
        var tags: [String] = []
        var inList = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("tags:") || trimmed.lowercased().hasPrefix("tag:") {
                let value = trimmed[trimmed.index(after: trimmed.firstIndex(of: ":")!)...]
                    .trimmingCharacters(in: CharacterSet(charactersIn: " []"))
                if value.isEmpty {
                    inList = true
                } else {
                    tags += value.split(separator: ",").map { String($0) }
                    inList = false
                }
            } else if inList, trimmed.hasPrefix("- ") {
                tags.append(String(trimmed.dropFirst(2)))
            } else if inList, !trimmed.isEmpty {
                inList = false
            }
        }
        return tags.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"'#")) }.filter { !$0.isEmpty }
    }

    static func frontMatterRange(in text: String) -> NSRange? {
        guard text.hasPrefix("---") else { return nil }
        let ns = text as NSString
        let firstLine = ns.lineRange(for: NSRange(location: 0, length: 0))
        var location = NSMaxRange(firstLine)
        while location < ns.length {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            if content == "---" || content == "..." { return NSRange(location: 0, length: NSMaxRange(line)) }
            location = NSMaxRange(line)
        }
        return nil
    }

    /// Fenced code blocks and inline code.
    static func codeRanges(in text: String) -> [NSRange] {
        ProtectedRanges.ranges(in: text).filter { range in
            let start = (text as NSString).substring(with: NSRange(location: range.location, length: min(3, range.length)))
            return start.hasPrefix("`") || start.hasPrefix("~~~")
        }
    }

    // MARK: Index

    /// A link from one note to another, with the line it is on.
    struct Reference: Identifiable, Equatable {
        var path: String
        /// 0-based.
        var line: Int
        var context: String
        var id: String { "\(path):\(line)" }
    }

    /// The links and tags of every note in a folder.
    struct Index {
        var root: String
        var files: [String]
        /// path → links in that note (resolved paths, nil if the target doesn't exist).
        var links: [String: [(link: WikiLink, resolved: String?, line: Int, context: String)]] = [:]
        var tags: [String: [String]] = [:]
        var texts: [String: String] = [:]

        /// Notes that link to `path`.
        func backlinks(to path: String) -> [Reference] {
            links.keys.sorted().flatMap { source -> [Reference] in
                guard source != path else { return [] }
                return (links[source] ?? []).filter { $0.resolved == path }
                    .map { Reference(path: source, line: $0.line, context: $0.context) }
            }
        }

        /// Lines in other notes that mention the note's title without linking it.
        func unlinkedMentions(of path: String) -> [Reference] {
            let title = NoteLinks.title(of: path)
            guard title.count >= 3 else { return [] }
            var result: [Reference] = []
            for source in texts.keys.sorted() where source != path {
                let text = texts[source] ?? ""
                let linked = NoteLinks.wikiLinks(in: text).map(\.range)
                let ns = text as NSString
                var search = NSRange(location: 0, length: ns.length)
                while true {
                    let found = ns.range(of: title, options: [.caseInsensitive], range: search)
                    guard found.location != NSNotFound else { break }
                    if !linked.contains(where: { NSIntersectionRange($0, found).length > 0 }) && isWordBoundary(ns, found) {
                        let line = ns.substring(to: found.location).filter { $0 == "\n" }.count
                        let lineRange = ns.lineRange(for: found)
                        let context = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
                        if result.last?.path != source || result.last?.line != line {
                            result.append(Reference(path: source, line: line, context: context))
                        }
                    }
                    let next = NSMaxRange(found)
                    guard next < ns.length else { break }
                    search = NSRange(location: next, length: ns.length - next)
                }
            }
            return result
        }

        /// tag → notes, sorted by tag.
        var notesByTag: [(tag: String, notes: [String])] {
            var byTag: [String: [String]] = [:]
            for (path, tags) in tags {
                for tag in tags { byTag[tag, default: []].append(path) }
            }
            return byTag.keys.sorted().map { ($0, byTag[$0]!.sorted()) }
        }

        private func isWordBoundary(_ ns: NSString, _ range: NSRange) -> Bool {
            let letters = CharacterSet.alphanumerics
            func isLetter(_ index: Int) -> Bool {
                guard index >= 0, index < ns.length, let scalar = UnicodeScalar(ns.character(at: index)) else { return false }
                return letters.contains(scalar)
            }
            return !isLetter(range.location - 1) && !isLetter(NSMaxRange(range))
        }
    }

    /// Reads every note under `root` (skipping excluded folders), at most `limit` files.
    static func buildIndex(root: String, excludedNames: Set<String>, limit: Int = 5_000) -> Index {
        var files: [String] = []
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey],
                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in enumerator {
                if excludedNames.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                    continue
                }
                if noteExtensions.contains(url.pathExtension.lowercased()) { files.append(url.path) }
                if files.count >= limit { break }
            }
        }
        return index(files: files, root: root) { try? String(contentsOfFile: $0, encoding: .utf8) }
    }

    /// The index of `files`, read with `read` (tests pass texts directly).
    static func index(files: [String], root: String, read: (String) -> String?) -> Index {
        var index = Index(root: root, files: files)
        for path in files {
            guard let text = read(path) else { continue }
            index.texts[path] = text
            index.tags[path] = tags(in: text)
            let ns = text as NSString
            index.links[path] = wikiLinks(in: text).map { link in
                let line = ns.substring(to: link.range.location).filter { $0 == "\n" }.count
                let context = ns.substring(with: ns.lineRange(for: link.range)).trimmingCharacters(in: .whitespacesAndNewlines)
                return (link, resolve(link.target, in: files, relativeTo: root), line, context)
            }
        }
        return index
    }
}
