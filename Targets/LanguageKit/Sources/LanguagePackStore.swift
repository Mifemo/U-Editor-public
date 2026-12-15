import Foundation

/// All known language packs: the embedded ones (`EmbeddedPacks`) plus the user's overrides, with lookup by id,
/// alias, file extension, file name and `#!` line. Immutable once built, so it can be shared freely.
///
/// A user pack lives in `~/Library/Application Support/U-Editor/Languages` (macOS) or `~/.config/u-editor/languages`
/// (Linux) as `<anything>.json`; a pack with the id of an embedded one replaces it, any other id adds a language.
public struct LanguagePackStore: Sendable {
    /// All packs, sorted by id. User packs have already replaced embedded ones with the same id.
    public let packs: [LanguagePack]

    private let byId: [String: LanguagePack]
    private let idForAlias: [String: String]
    private let idForExtension: [String: String]
    private let idForFilename: [String: String]
    /// Per extension, the ids of the packs listing it in `weakExtensions`, sorted by id.
    private let weakIdsForExtension: [String: [String]]
    /// Compiled `contentHints` per pack id (only packs with at least one valid hint).
    private let hintsById: [String: CompiledHints]
    /// Path globs of all packs, most specific first.
    private let pathRules: [PathRule]

    /// The store of the embedded packs plus the user's override folder, built on first use.
    public static let shared = LanguagePackStore.load()

    /// A store with exactly `packs` (later entries replace earlier ones with the same id). When two packs claim the
    /// same alias, extension or file name, the one later in `packs` wins.
    public init(packs: [LanguagePack]) {
        var unique: [String: LanguagePack] = [:]
        var order: [String] = []
        for pack in packs {
            let key = pack.id.lowercased()
            if unique[key] == nil { order.append(key) }
            unique[key] = pack
        }
        let ordered = order.compactMap { unique[$0] }
        var aliases: [String: String] = [:]
        var extensions: [String: String] = [:]
        var filenames: [String: String] = [:]
        var weakIds: [String: [String]] = [:]
        var hints: [String: CompiledHints] = [:]
        var rules: [PathRule] = []
        for pack in ordered {
            let id = pack.id.lowercased()
            for alias in pack.aliases { aliases[alias.lowercased()] = id }
            for ext in pack.extensions { extensions[LanguagePackStore.normalizedExtension(ext)] = id }
            for name in pack.filenames { filenames[name.lowercased()] = id }
            for ext in pack.weakExtensions ?? [] {
                let key = LanguagePackStore.normalizedExtension(ext)
                if !key.isEmpty, !(weakIds[key]?.contains(id) ?? false) { weakIds[key, default: []].append(id) }
            }
            if let compiled = CompiledHints(patterns: pack.contentHints ?? []) { hints[id] = compiled }
            for pattern in pack.pathPatterns ?? [] {
                if let rule = PathRule(pattern: pattern, packId: id) { rules.append(rule) }
            }
        }
        // Most specific glob first; equal specificity falls back to pack id, then pattern text (deterministic).
        rules.sort {
            if $0.specificity != $1.specificity { return $0.specificity > $1.specificity }
            if $0.packId != $1.packId { return $0.packId < $1.packId }
            return $0.source < $1.source
        }
        self.packs = ordered.sorted { $0.id < $1.id }
        self.byId = unique
        self.idForAlias = aliases
        self.idForExtension = extensions
        self.idForFilename = filenames
        self.weakIdsForExtension = weakIds.mapValues { $0.sorted() }
        self.hintsById = hints
        self.pathRules = rules
    }

    /// Decodes JSON packs; texts that do not decode are skipped.
    public init(embeddedJSON: [String], userPacks: [LanguagePack] = []) {
        let embedded = embeddedJSON.compactMap { try? LanguagePack.decode(json: $0) }
        self.init(packs: embedded + userPacks)
    }

    /// The embedded packs plus the packs in `userDirectory` (default: the platform's user folder).
    public static func load(userDirectory: URL? = LanguagePackStore.defaultUserDirectory()) -> LanguagePackStore {
        var user: [LanguagePack] = []
        if let userDirectory { user = loadUserPacks(from: userDirectory) }
        return LanguagePackStore(embeddedJSON: EmbeddedPacks.all, userPacks: user)
    }

    /// The folder with the user's pack overrides, or nil when the home folder is unknown.
    public static func defaultUserDirectory() -> URL? {
        let home = NSHomeDirectory()
        guard !home.isEmpty else { return nil }
        #if os(macOS)
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/U-Editor/Languages", isDirectory: true)
        #else
        if let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], config.hasPrefix("/") {
            return URL(fileURLWithPath: config, isDirectory: true).appendingPathComponent("u-editor/languages", isDirectory: true)
        }
        return URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(".config/u-editor/languages", isDirectory: true)
        #endif
    }

    /// The valid packs of the `*.json` files in `directory`, in file name order. Missing folders and broken files
    /// are ignored.
    public static func loadUserPacks(from directory: URL) -> [LanguagePack] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        var result: [LanguagePack] = []
        for name in names.sorted() where name.lowercased().hasSuffix(".json") {
            let url = directory.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url),
                  let pack = try? JSONDecoder().decode(LanguagePack.self, from: data),
                  !pack.id.isEmpty else { continue }
            result.append(pack)
        }
        return result
    }

    // MARK: Lookup

    /// The pack with this id (case-insensitive).
    public func pack(id: String) -> LanguagePack? {
        byId[id.lowercased()]
    }

    /// The pack that lists `alias` (case-insensitive).
    public func pack(alias: String) -> LanguagePack? {
        idForAlias[alias.lowercased()].flatMap { byId[$0] }
    }

    /// The pack for a language id as used by the editor: an id, then an alias, then a file extension (`py`, `.ts`).
    public func pack(forLanguageId languageId: String) -> LanguagePack? {
        let key = languageId.lowercased()
        if let match = byId[key] { return match }
        if let match = pack(alias: key) { return match }
        return pack(forExtension: key)
    }

    /// The pack for a file extension, with or without the dot, case-insensitive. The pack listing it in `extensions`
    /// wins; without one, the first pack (by id) listing it in `weakExtensions`.
    public func pack(forExtension fileExtension: String) -> LanguagePack? {
        let key = LanguagePackStore.normalizedExtension(fileExtension)
        if let id = idForExtension[key] { return byId[id] }
        return weakIdsForExtension[key]?.first.flatMap { byId[$0] }
    }

    /// The pack for an exact file name (`Makefile`, `.Rprofile`); a path is reduced to its last component.
    public func pack(forFilename filename: String) -> LanguagePack? {
        let name = LanguagePackStore.lastComponent(filename).lowercased()
        return idForFilename[name].flatMap { byId[$0] }
    }

    /// The first pack (by specificity, then id) with a `pathPatterns` glob matching `path`.
    public func pack(forPathPattern path: String) -> LanguagePack? {
        let lowered = Array(path.lowercased())
        let name = Array(LanguagePackStore.lastComponent(path).lowercased())
        for rule in pathRules where rule.matches(path: lowered, name: name) {
            return byId[rule.packId]
        }
        return nil
    }

    /// The pack whose interpreter is named in a `#!` line (`#!/usr/bin/env python3`, `#!/bin/bash -e`).
    public func pack(forShebang line: String) -> LanguagePack? {
        guard let interpreter = LanguagePackStore.interpreter(inShebang: line) else { return nil }
        for candidate in packs {
            for shebang in candidate.shebangs where LanguagePackStore.interpreter(interpreter, matches: shebang) {
                return candidate
            }
        }
        return nil
    }

    /// The pack for a file: by file name, then extension, then (when given) the first line of its content.
    public func pack(forPath path: String, firstLine: String? = nil) -> LanguagePack? {
        resolve(path: path, content: nil, firstLine: firstLine)
    }

    /// The pack for a file, using its content (a prefix is enough) to settle shared extensions. Order: exact file
    /// name, `pathPatterns`, extension, `#!` line. For an extension: the owner's own `contentHints` when they match,
    /// else the first weak-extension pack (by id) whose `contentHints` match, else the owner, else (no owner) the
    /// first weak pack. With `content` nil this behaves like `pack(forPath:firstLine:)`.
    public func pack(forPath path: String, content: String?) -> LanguagePack? {
        var prefix: String?
        var firstLine: String?
        if let content {
            prefix = String(content.prefix(LanguagePackStore.maxContentLength))
            firstLine = String(content.prefix(while: { !$0.isNewline }))
        }
        return resolve(path: path, content: prefix, firstLine: firstLine)
    }

    private func resolve(path: String, content: String?, firstLine: String?) -> LanguagePack? {
        if let match = pack(forFilename: path) { return match }
        if let match = pack(forPathPattern: path) { return match }
        let name = LanguagePackStore.lastComponent(path)
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            let ext = LanguagePackStore.normalizedExtension(String(name[name.index(after: dot)...]))
            if !ext.isEmpty, let match = pack(forExtension: ext, content: content) { return match }
        }
        if let firstLine, let match = pack(forShebang: firstLine) { return match }
        return nil
    }

    private func pack(forExtension ext: String, content: String?) -> LanguagePack? {
        let owner = idForExtension[ext]
        let weakIds = weakIdsForExtension[ext] ?? []
        if let content, !content.isEmpty {
            if let owner, let hints = hintsById[owner], hints.matches(content) { return byId[owner] }
            for id in weakIds where id != owner {
                if let hints = hintsById[id], hints.matches(content) { return byId[id] }
            }
        }
        if let owner { return byId[owner] }
        return weakIds.first.flatMap { byId[$0] }
    }

    /// Only this much of a content prefix is searched for hints.
    static let maxContentLength = 16_384

    // MARK: Helpers

    static func normalizedExtension(_ ext: String) -> String {
        var value = Substring(ext)
        while value.hasPrefix(".") { value = value.dropFirst() }
        return value.lowercased()
    }

    static func lastComponent(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return path }
        return String(path[path.index(after: slash)...])
    }

    /// The interpreter's file name from a `#!` line, looking through `env` (and its options and assignments).
    static func interpreter(inShebang line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#!") else { return nil }
        var tokens = trimmed.dropFirst(2).split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard !tokens.isEmpty else { return nil }
        var name = lastComponent(tokens.removeFirst())
        if name == "env" {
            guard let next = tokens.first(where: { !$0.hasPrefix("-") && !$0.contains("=") }) else { return nil }
            name = lastComponent(next)
        }
        return name.isEmpty ? nil : name
    }

    /// True when `interpreter` is `shebang` or `shebang` followed by a version (`python3.12` for `python`/`python3`).
    static func interpreter(_ interpreter: String, matches shebang: String) -> Bool {
        if interpreter == shebang { return true }
        guard interpreter.hasPrefix(shebang) else { return false }
        let rest = interpreter.dropFirst(shebang.count)
        return !rest.isEmpty && rest.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
    }
}

// MARK: - Content hints and path globs

/// The compiled `contentHints` of one pack. A compiled `NSRegularExpression` is immutable and safe to share, which
/// the box states for every Foundation.
private final class CompiledHints: @unchecked Sendable {
    private let expressions: [NSRegularExpression]

    /// Nil when none of `patterns` is a valid regular expression (invalid ones are ignored).
    init?(patterns: [String]) {
        var compiled: [NSRegularExpression] = []
        for pattern in patterns where !pattern.isEmpty {
            if let expression = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) {
                compiled.append(expression)
            }
        }
        if compiled.isEmpty { return nil }
        expressions = compiled
    }

    func matches(_ content: String) -> Bool {
        let range = NSRange(content.startIndex..<content.endIndex, in: content)
        for expression in expressions where expression.firstMatch(in: content, options: [], range: range) != nil {
            return true
        }
        return false
    }
}

/// One `pathPatterns` glob (lowercased): `*` and `?` stay inside a path component, `**` crosses them. A pattern
/// without `/` is matched against the file name; one with `/` against the end of the path at a component boundary.
private struct PathRule: Sendable {
    let packId: String
    let source: String
    let pattern: [Character]
    let hasSlash: Bool
    /// Number of literal characters: more means a more specific glob.
    let specificity: Int

    init?(pattern: String, packId: String) {
        var text = pattern.trimmingCharacters(in: .whitespaces).lowercased()
        while text.hasPrefix("./") { text = String(text.dropFirst(2)) }
        if text.isEmpty { return nil }
        self.packId = packId
        self.source = pattern
        self.pattern = Array(text)
        self.hasSlash = text.contains("/")
        self.specificity = text.filter { $0 != "*" && $0 != "?" }.count
    }

    func matches(path: [Character], name: [Character]) -> Bool {
        if !hasSlash { return PathRule.glob(pattern, 0, name, 0) }
        var start = 0
        while start <= path.count {
            if start == 0 || path[start - 1] == "/" {
                if PathRule.glob(pattern, 0, path, start) { return true }
            }
            start += 1
        }
        return false
    }

    private static func glob(_ p: [Character], _ pi: Int, _ t: [Character], _ ti: Int) -> Bool {
        if pi == p.count { return ti == t.count }
        let c = p[pi]
        if c == "*" {
            let double = pi + 1 < p.count && p[pi + 1] == "*"
            var next = pi + 1
            while next < p.count && p[next] == "*" { next += 1 }
            // `**/` may also match no directory at all.
            if double && next < p.count && p[next] == "/" && glob(p, next + 1, t, ti) { return true }
            var k = ti
            while true {
                if glob(p, next, t, k) { return true }
                if k >= t.count { return false }
                if !double && t[k] == "/" { return false }
                k += 1
            }
        }
        if ti >= t.count { return false }
        if c == "?" { return t[ti] != "/" && glob(p, pi + 1, t, ti + 1) }
        return c == t[ti] && glob(p, pi + 1, t, ti + 1)
    }
}
