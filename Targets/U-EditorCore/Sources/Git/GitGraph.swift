import Foundation

/// The history as `git log --graph` draws it: each row has the graph characters (`* | / \ _`) and, for commit rows,
/// the commit. Read from `git log --graph --format=%h%x1f%s%x1f%an%x1f%ar`.
enum GitGraph {
    struct Row: Identifiable, Equatable {
        let id: Int
        /// The graph part, e.g. "| * " or "|/  ".
        let graph: String
        let sha: String?
        let summary: String
        let author: String
        let date: String
    }

    static let arguments = ["log", "--graph", "--all", "-n", "60", "--format=%h\u{1f}%s\u{1f}%an\u{1f}%ar"]

    static func parse(_ output: String) -> [Row] {
        var rows: [Row] = []
        for line in output.components(separatedBy: "\n") where !line.isEmpty {
            let fields = line.components(separatedBy: "\u{1f}")
            if fields.count >= 4 {
                // The graph is the text before the abbreviated hash (the first field ends with it).
                let first = fields[0]
                let graphEnd = first.lastIndex(where: { "*|/\\_ .-".contains($0) }).map { first.index(after: $0) }
                    ?? first.startIndex
                let graph = String(first[..<graphEnd])
                let sha = String(first[graphEnd...]).trimmingCharacters(in: .whitespaces)
                rows.append(Row(id: rows.count, graph: graph, sha: sha.isEmpty ? nil : sha, summary: fields[1],
                                author: fields[2], date: fields[3]))
            } else {
                rows.append(Row(id: rows.count, graph: line, sha: nil, summary: "", author: "", date: ""))
            }
        }
        return rows
    }
}
