import Foundation

/// The user's own snippets, in VS Code's format, from `~/Library/Application Support/U-Editor/Snippets`:
/// `<language>.json` (e.g. `swift.json`, `markdown.json`) or `*.code-snippets` with a `"scope"` per snippet.
///
///     { "Print": { "prefix": "pr", "body": ["print(\"$1\")", "$0"], "description": "Print a value" } }
enum UserSnippets {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("U-Editor/Snippets", isDirectory: true)
    }

    private static let lock = NSLock()
    private static var cache: (loaded: Date, byLanguage: [String: [Snippet]])?

    /// The user's snippets for a language (re-read when the folder changed, at most every two seconds).
    static func snippets(forLanguage languageId: String?) -> [Snippet] {
        guard let language = SnippetLibrary.normalizedLanguage(languageId) else { return [] }
        return lock.withLock {
            if let cache, Date().timeIntervalSince(cache.loaded) < 2 { return cache.byLanguage[language] ?? [] }
            let loaded = load(from: folder)
            cache = (Date(), loaded)
            return loaded[language] ?? []
        }
    }

    static func load(from folder: URL) -> [String: [Snippet]] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var result: [String: [Snippet]] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: file) else { continue }
            let fileLanguage = file.pathExtension == "json"
                ? SnippetLibrary.normalizedLanguage(file.deletingPathExtension().lastPathComponent) : nil
            guard file.pathExtension == "json" || file.pathExtension == "code-snippets" else { continue }
            for (language, snippets) in parse(data, fileLanguage: fileLanguage) {
                result[language, default: []] += snippets
            }
        }
        return result
    }

    private struct Entry: Decodable {
        let prefix: OneOrMany?
        let body: OneOrMany?
        let description: String?
        let scope: String?
    }

    private enum OneOrMany: Decodable {
        case one(String), many([String])
        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let value = try? container.decode(String.self) { self = .one(value) }
            else { self = .many(try container.decode([String].self)) }
        }
        var values: [String] {
            switch self {
            case .one(let value): return [value]
            case .many(let values): return values
            }
        }
    }

    /// Snippets by normalized language. Without a file language, each snippet's `scope` decides
    /// (comma-separated VS Code language ids).
    static func parse(_ data: Data, fileLanguage: String?) -> [String: [Snippet]] {
        guard let entries = try? JSONDecoder().decode([String: Entry].self,
                                                       from: ProjectTasks.strippingComments(data)) else { return [:] }
        var result: [String: [Snippet]] = [:]
        for (name, entry) in entries.sorted(by: { $0.key < $1.key }) {
            guard let prefixes = entry.prefix?.values, let body = entry.body?.values else { continue }
            let languages: [String]
            if let fileLanguage {
                languages = [fileLanguage]
            } else {
                languages = (entry.scope ?? "").split(separator: ",")
                    .compactMap { SnippetLibrary.normalizedLanguage(String($0)) }
            }
            for language in languages {
                for prefix in prefixes where !prefix.isEmpty {
                    result[language, default: []].append(Snippet(trigger: prefix, title: name,
                                                                 detail: entry.description ?? "User snippet",
                                                                 body: body.joined(separator: "\n")))
                }
            }
        }
        return result
    }

    /// The file for a language's snippets, created with an example when missing (Edit User Snippets…).
    static func fileForEditing(languageId: String?) -> URL {
        let language = SnippetLibrary.normalizedLanguage(languageId) ?? "markdown"
        let url = folder.appendingPathComponent("\(language).json")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let example = """
            {
              // Each snippet: a name, the prefix you type, the body ($1, ${2:default} are fields, $0 is the end).
              "Example": {
                "prefix": "example",
                "body": ["Hello ${1:world}", "$0"],
                "description": "An example snippet"
              }
            }

            """
            try? example.write(to: url, atomically: true, encoding: .utf8)
        }
        return url
    }
}
