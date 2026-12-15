import Foundation

/// One commit that touched a file (`git log --follow`).
struct FileCommit: Identifiable, Equatable, Sendable {
    let sha: String
    let author: String
    let date: Date
    let subject: String
    /// The file's path in this commit, relative to the repository (differs from today's path after a rename).
    let path: String
    var id: String { sha }
    var shortSHA: String { String(sha.prefix(7)) }
}

/// One row of the combined file timeline: a Git commit or a Local History version.
struct TimelineItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case commit(FileCommit)
        case saved(LocalHistory.Version)
    }
    let kind: Kind
    var date: Date {
        switch kind {
        case .commit(let commit): return commit.date
        case .saved(let version): return version.date
        }
    }
    var id: String {
        switch kind {
        case .commit(let commit): return "git:" + commit.sha
        case .saved(let version): return "local:" + version.url.path
        }
    }
}

/// The history of a file: `git log --follow` plus the timeline that merges it with Local History.
enum FileHistory {
    private static let recordSeparator = "\u{1E}"
    private static let fieldSeparator = "\u{1F}"
    /// Arguments after `git` for the log of `relativePath`, newest first, following renames.
    static func logArguments(relativePath: String, limit: Int = 200) -> [String] {
        ["log", "--follow", "--name-only", "-n", "\(limit)",
         "--format=%x1e%H%x1f%an%x1f%at%x1f%s", "--", relativePath]
    }

    /// Parses the output of `logArguments`. Malformed records are skipped.
    static func parseLog(_ output: String) -> [FileCommit] {
        output.components(separatedBy: recordSeparator).compactMap { record -> FileCommit? in
            let lines = record.components(separatedBy: "\n")
            guard let header = lines.first else { return nil }
            let fields = header.components(separatedBy: fieldSeparator)
            guard fields.count >= 4, !fields[0].isEmpty, let seconds = TimeInterval(fields[2]) else { return nil }
            let path = lines.dropFirst().first { !$0.isEmpty } ?? ""
            return FileCommit(sha: fields[0], author: fields[1], date: Date(timeIntervalSince1970: seconds),
                              subject: fields[3...].joined(separator: fieldSeparator), path: path)
        }
    }

    /// Commits and saved versions merged, newest first (ties: commits first).
    static func timeline(commits: [FileCommit], versions: [LocalHistory.Version]) -> [TimelineItem] {
        let items = commits.map { TimelineItem(kind: .commit($0)) } + versions.map { TimelineItem(kind: .saved($0)) }
        return items.enumerated().sorted { lhs, rhs in
            lhs.element.date != rhs.element.date ? lhs.element.date > rhs.element.date : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// The commits of `file`, or [] outside a repository or when git fails.
    static func commits(of file: String) async -> [FileCommit] {
        guard let repository = GitBlame.repositoryRoot(containing: (file as NSString).deletingLastPathComponent),
              file.hasPrefix(repository + "/") else { return [] }
        let relative = String(file.dropFirst(repository.count + 1))
        let output = try? await ProcessGitBackend()
            .runGitCommand(args: logArguments(relativePath: relative), workingDirectory: repository).stdout
        return output.map(parseLog) ?? []
    }

    /// The text of the file as of `commit`, or nil when git cannot show it.
    static func contents(of commit: FileCommit, file: String) async -> String? {
        guard let repository = GitBlame.repositoryRoot(containing: (file as NSString).deletingLastPathComponent),
              !commit.path.isEmpty else { return nil }
        return try? await ProcessGitBackend()
            .runGitCommand(args: ["show", "\(commit.sha):\(commit.path)"], workingDirectory: repository).stdout
    }
}
