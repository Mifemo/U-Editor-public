import Foundation

/// A `CodeLens`: a line with a command title such as "3 references" or "Run Test".
struct CodeLensItem: Sendable {
    /// 0-based line of the lens.
    let line: Int
    /// `command.title`; nil until the lens is resolved (`codeLens/resolve`).
    let title: String?
    /// `command` of the lens (what `workspace/executeCommand` runs when it is clicked); nil until resolved.
    let command: LSPCommand?
    /// The lens as the server sent it: `codeLens/resolve` needs it back unchanged.
    let raw: AnyCodable

    /// Reads a lens; nil without a range.
    init?(raw: AnyCodable) {
        guard let line = raw.member("range")?.member("start")?.member("line")?.intValue else { return nil }
        self.line = line
        self.title = raw.member("command")?.member("title")?.stringValue
        if let name = raw.member("command")?.member("command")?.stringValue {
            self.command = LSPCommand(title: self.title ?? name, command: name,
                                      arguments: raw.member("command")?.member("arguments")?.arrayValue)
        } else {
            self.command = nil
        }
        self.raw = raw
    }
}

/// `CodeLens[] | null`.
struct CodeLensResponse: Decodable {
    let lenses: [CodeLensItem]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            lenses = []
            return
        }
        let raws = (try? container.decode([AnyCodable].self)) ?? []
        lenses = raws.compactMap { CodeLensItem(raw: $0) }
    }
}

/// `CodeLens | null` (the answer of `codeLens/resolve`).
struct CodeLensResolveResponse: Decodable {
    let lens: CodeLensItem?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            lens = nil
            return
        }
        lens = (try? container.decode(AnyCodable.self)).flatMap { CodeLensItem(raw: $0) }
    }
}

enum CodeLensSummary {
    /// The runnable commands of each line's lenses, keyed by 0-based line, in lens order. Repeated titles are skipped.
    static func lineCommands(_ lenses: [CodeLensItem]) -> [Int: [LSPCommand]] {
        var result: [Int: [LSPCommand]] = [:]
        for lens in lenses {
            guard let command = lens.command else { continue }
            var list = result[lens.line] ?? []
            if !list.contains(where: { $0.title == command.title }) { list.append(command) }
            result[lens.line] = list
        }
        return result
    }

    /// The titles of each line's lenses as one text drawn after the line ("3 references | Run Test"), keyed by
    /// 0-based line. Lenses without a title and repeated titles are skipped.
    static func lineSummaries(_ lenses: [CodeLensItem], limit: Int = 100) -> [Int: String] {
        var result: [Int: String] = [:]
        for (line, group) in Dictionary(grouping: lenses, by: \.line) {
            var titles: [String] = []
            for lens in group {
                let title = (lens.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !title.isEmpty, !titles.contains(title) { titles.append(title) }
            }
            guard !titles.isEmpty else { continue }
            var text = titles.joined(separator: " | ")
            if text.count > limit { text = String(text.prefix(limit - 1)) + "…" }
            result[line] = text
        }
        return result
    }
}
