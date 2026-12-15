import Foundation

/// "Who changed this line": `git blame` for the caret line, shown in the status bar.
enum GitBlame {
    /// The repository containing `path` (the folder with `.git`, walking up), or nil outside a repository.
    static func repositoryRoot(containing path: String) -> String? {
        var folder = URL(fileURLWithPath: path).standardizedFileURL
        if !folder.hasDirectoryPath { folder.deleteLastPathComponent() }
        while folder.path != "/" && !folder.path.isEmpty {
            if FileManager.default.fileExists(atPath: folder.appendingPathComponent(".git").path) { return folder.path }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    /// Blame for `line` of `file`, or nil when the file is not in a git repository (no process is started then).
    static func summary(forLine line: Int, of file: String) async -> String? {
        guard let repository = repositoryRoot(containing: (file as NSString).deletingLastPathComponent) else { return nil }
        return await summary(forLine: line, of: file, repository: repository)
    }

    static func summary(forLine line: Int, of file: String, repository: String) async -> String? {
        guard file.hasPrefix(repository + "/") else { return nil }
        let relative = String(file.dropFirst(repository.count + 1))
        let arguments = ["blame", "--porcelain", "-L", "\(line + 1),\(line + 1)", "--", relative]
        guard let output = try? await ProcessGitBackend().runGitCommand(args: arguments, workingDirectory: repository).stdout else {
            return nil
        }
        return summary(fromPorcelain: output)
    }

    /// "Ada Lovelace, 3 days ago · Fix parser" from `git blame --porcelain` output.
    static func summary(fromPorcelain output: String, now: Date = Date()) -> String? {
        var sha = ""
        var author = ""
        var time: TimeInterval?
        var subject = ""
        for (index, line) in output.components(separatedBy: "\n").enumerated() {
            if index == 0 {
                sha = String(line.prefix(while: { $0 != " " }))
            } else if line.hasPrefix("author ") {
                author = String(line.dropFirst("author ".count))
            } else if line.hasPrefix("author-time ") {
                time = TimeInterval(line.dropFirst("author-time ".count))
            } else if line.hasPrefix("summary ") {
                subject = String(line.dropFirst("summary ".count))
            }
        }
        guard !sha.isEmpty else { return nil }
        if sha.allSatisfy({ $0 == "0" }) { return "Not committed yet" }
        var text = author
        if let time { text += ", " + relativeDate(Date(timeIntervalSince1970: time), now: now) }
        if !subject.isEmpty { text += " · " + subject }
        return text
    }

    /// The commit behind a blamed line, for the details popover.
    struct Details: Sendable, Equatable {
        let sha: String
        let author: String
        let email: String
        let date: Date?
        let subject: String
        /// Message lines after the subject (may be empty).
        var body = ""
        var shortSha: String { String(sha.prefix(8)) }
    }

    /// Details from `git blame --porcelain` output; nil for an uncommitted line or unreadable output.
    static func details(fromPorcelain output: String) -> Details? {
        var sha = ""
        var author = ""
        var email = ""
        var time: TimeInterval?
        var subject = ""
        for (index, line) in output.components(separatedBy: "\n").enumerated() {
            if index == 0 {
                sha = String(line.prefix(while: { $0 != " " }))
            } else if line.hasPrefix("author ") {
                author = String(line.dropFirst("author ".count))
            } else if line.hasPrefix("author-mail ") {
                email = String(line.dropFirst("author-mail ".count)).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            } else if line.hasPrefix("author-time ") {
                time = TimeInterval(line.dropFirst("author-time ".count))
            } else if line.hasPrefix("summary ") {
                subject = String(line.dropFirst("summary ".count))
            }
        }
        guard !sha.isEmpty, !sha.allSatisfy({ $0 == "0" }) else { return nil }
        return Details(sha: sha, author: author, email: email, date: time.map { Date(timeIntervalSince1970: $0) },
                       subject: subject)
    }

    /// The message of a commit after its subject line (`git show -s --format=%B`), trimmed.
    static func body(fromMessage message: String) -> String {
        var lines = message.components(separatedBy: "\n")
        if !lines.isEmpty { lines.removeFirst() }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Commit details of `line` of `file` (with the message body), or nil outside a repository or for an uncommitted line.
    static func details(forLine line: Int, of file: String) async -> Details? {
        guard let repository = repositoryRoot(containing: (file as NSString).deletingLastPathComponent),
              file.hasPrefix(repository + "/") else { return nil }
        let relative = String(file.dropFirst(repository.count + 1))
        let backend = ProcessGitBackend()
        guard let output = try? await backend.runGitCommand(args: ["blame", "--porcelain", "-L", "\(line + 1),\(line + 1)", "--", relative],
                                                            workingDirectory: repository).stdout,
              var details = GitBlame.details(fromPorcelain: output) else { return nil }
        if let message = try? await backend.runGitCommand(args: ["show", "-s", "--format=%B", details.sha],
                                                          workingDirectory: repository).stdout {
            details.body = body(fromMessage: message)
        }
        return details
    }

    static func relativeDate(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        let minutes = seconds / 60
        if minutes < 60 { return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago" }
        let hours = minutes / 60
        if hours < 24 { return hours == 1 ? "1 hour ago" : "\(hours) hours ago" }
        let days = hours / 24
        if days < 30 { return days == 1 ? "yesterday" : "\(days) days ago" }
        let months = days / 30
        if months < 12 { return months == 1 ? "1 month ago" : "\(months) months ago" }
        let years = days / 365
        return years <= 1 ? "1 year ago" : "\(years) years ago"
    }
}
