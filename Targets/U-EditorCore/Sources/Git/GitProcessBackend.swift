import Foundation

/// Constants for git operations.
private struct GitConstants {
    static let gitPath = "/usr/bin/git"
}

/// Git service implementation using the `/usr/bin/git` command-line tool.

/// This backend spawns git processes and parses their output.
actor ProcessGitBackend: GitServiceProtocol {
    init() {}
    
    // MARK: - Helper Methods
    
    /// Runs `git <args>` (optionally in `workingDirectory`) and returns stdout/stderr with trailing
    /// newlines removed. Leading whitespace is preserved because porcelain output starts with a significant
    /// space (e.g. ` M file`). Both pipes are drained concurrently (see `ProcessCapture`) so large output
    /// such as `git diff` cannot deadlock. Throws `GitError.commandFailed` for a non-zero exit status.
    func runGitCommand(
        args: [String],
        workingDirectory: String? = nil
    ) async throws -> (stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: GitConstants.gitPath)
        process.arguments = args
        if let workingDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)
        }

        // Never block on interactive input: there is no terminal to type into.
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"   // fail instead of asking for a password
        environment["GIT_EDITOR"] = "true"         // accept default messages instead of opening an editor
        environment["GIT_MERGE_AUTOEDIT"] = "no"
        environment["GIT_PAGER"] = "cat"
        process.environment = environment

        let result = try await ProcessCapture.run(process)
        let stdout = String(decoding: result.stdout, as: UTF8.self)
        let stderr = String(decoding: result.stderr, as: UTF8.self)

        if result.status != 0 {
            throw GitError.commandFailed(
                command: "git " + args.joined(separator: " "),
                exitCode: result.status,
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return (Self.trimTrailingNewlines(stdout), Self.trimTrailingNewlines(stderr))
    }

    /// Rejects ref names that git would parse as options (leading `-`) or that git forbids anyway (whitespace,
    /// control characters, `..`, `~^:?*[\\`). Prevents option injection such as a "branch" named `--upload-pack=...`.
    private static func validatedRef(_ name: String) throws -> String {
        let forbidden = CharacterSet.whitespacesAndNewlines
            .union(.controlCharacters)
            .union(CharacterSet(charactersIn: "~^:?*[\\"))
        if name.isEmpty || name.hasPrefix("-") || name.contains("..")
            || name.rangeOfCharacter(from: forbidden) != nil {
            throw GitError.invalidRefName(name: name)
        }
        return name
    }

    /// Remote URLs must not start with `-`; local-helper transports (`ext::`) can execute commands.
    private static func validatedRemoteURL(_ url: String) throws -> String {
        if url.isEmpty || url.hasPrefix("-") || url.lowercased().hasPrefix("ext::") {
            throw GitError.invalidURL
        }
        return url
    }

    private static func trimTrailingNewlines(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last == "\n" || last == "\r" || last == "\r\n" {
            result.removeLast()
        }
        return String(result)
    }

    // MARK: - Repository Operations
    
    /// True if `path` is inside a git work tree (works for subfolders, worktrees and submodules).
    func isRepository(at path: String) async throws -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        do {
            let (out, _) = try await runGitCommand(args: ["rev-parse", "--is-inside-work-tree"], workingDirectory: path)
            return out == "true"
        } catch {
            return false
        }
    }

    /// Runs `git init` in `path`.
    func initializeRepository(at path: String) async throws {
        _ = try await runGitCommand(args: ["init"], workingDirectory: path)
    }
    
    // MARK: - Branch Operations
    
    /// The current branch name (`rev-parse --abbrev-ref HEAD`); `HEAD` when detached.
    func getCurrentBranch(repositoryPath: String) async throws -> String {
        let (stdout, _) = try await runGitCommand(
            args: ["rev-parse", "--abbrev-ref", "HEAD"],
            workingDirectory: repositoryPath
        )
        return stdout
    }
    
    /// Local branches, plus remote-tracking ones when `includeRemote` is set, with the current-branch flag and last commit sha.
    func listBranches(repositoryPath: String, includeRemote: Bool = false) async throws -> [Branch] {
        var args = ["branch", "-v"]
        if includeRemote {
            args.append("-a")
        }
        
        let (stdout, _) = try await runGitCommand(args: args, workingDirectory: repositoryPath)
        var branches: [Branch] = []
        
        for line in stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let isCurrentBranch = trimmed.hasPrefix("*")
            let cleanName = isCurrentBranch ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed
            
            // "(HEAD detached at 1a2b3c)" is not a branch.
            if cleanName.hasPrefix("(") { continue }
            let components = cleanName.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard components.count > 0 else { continue }
            
            let name = String(components[0])
            let sha = components.count > 1 ? String(components[1]) : nil
            
            let isRemote = name.hasPrefix("remotes/")
            let isLocal = !isRemote
            
            branches.append(Branch(
                name: name,
                isLocal: isLocal,
                isRemote: isRemote,
                isCurrentBranch: isCurrentBranch,
                lastCommitSha: sha
            ))
        }
        
        return branches
    }
    
    /// `git switch <branch>`; the name is validated first.
    func switchBranch(repositoryPath: String, branchName: String) async throws {
        _ = try await runGitCommand(
            args: ["switch", try Self.validatedRef(branchName)],
            workingDirectory: repositoryPath
        )
    }
    
    /// `git branch <name> [<start>]`; creates the branch without switching to it.
    func createBranch(repositoryPath: String, branchName: String, fromBranch: String? = nil) async throws {
        var args = ["branch", try Self.validatedRef(branchName)]
        if let fromBranch {
            args.append(try Self.validatedRef(fromBranch))
        }
        _ = try await runGitCommand(args: args, workingDirectory: repositoryPath)
    }
    
    /// `git branch -d` (or `-D` when `forceDelete` is set).
    func deleteBranch(repositoryPath: String, branchName: String, forceDelete: Bool = false) async throws {
        let flag = forceDelete ? "-D" : "-d"
        _ = try await runGitCommand(
            args: ["branch", flag, try Self.validatedRef(branchName)],
            workingDirectory: repositoryPath
        )
    }
    
    // MARK: - Remote Operations
    
    /// Configured remotes with fetch and push URLs (`git remote -v`).
    func listRemotes(repositoryPath: String) async throws -> [RemoteConfig] {
        let (stdout, _) = try await runGitCommand(args: ["remote", "-v"], workingDirectory: repositoryPath)
        
        var remoteMap: [String: (fetch: String, push: String?)] = [:]
        for line in stdout.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            
            let name = String(parts[0])
            let urlPart = String(parts[1]).split(separator: " ")
            guard let url = urlPart.first else { continue }
            
            let urlStr = String(url)
            if remoteMap[name] == nil {
                remoteMap[name] = (fetch: urlStr, push: nil)
            } else {
                remoteMap[name]?.push = urlStr
            }
        }
        
        return remoteMap.map { name, urls in
            RemoteConfig(name: name, fetchUrl: urls.fetch, pushUrl: urls.push)
        }
    }
    /// `git remote add <name> <url>`; name and URL are validated.
    func addRemote(repositoryPath: String, name: String, url: String) async throws {
        _ = try await runGitCommand(
            args: ["remote", "add", try Self.validatedRef(name), try Self.validatedRemoteURL(url)],
            workingDirectory: repositoryPath
        )
    }
    
    /// `git remote remove <name>`.
    func removeRemote(repositoryPath: String, name: String) async throws {
        _ = try await runGitCommand(
            args: ["remote", "remove", try Self.validatedRef(name)],
            workingDirectory: repositoryPath
        )
    }
    
    // MARK: - Status Operations
    
    /// Branch plus staged/unstaged/untracked counts and the list of conflicted files, from `git status --porcelain`.
    func getRepositoryStatus(repositoryPath: String) async throws -> RepositoryStatus {
        let currentBranch = try await getCurrentBranch(repositoryPath: repositoryPath)
        
        let (statusOutput, _) = try await runGitCommand(
            args: ["status", "--porcelain"],
            workingDirectory: repositoryPath
        )
        
        var stagedChanges = 0
        var unstagedChanges = 0
        var untrackedFiles = 0
        var conflictedFiles: [String] = []
        
        for line in statusOutput.split(separator: "\n") {
            let statusCode = String(line.prefix(2))
            let filePath = String(line.dropFirst(3))
            
            let stagedChar = statusCode.first ?? " "
            let unstagedChar = statusCode.last ?? " "
            
            if stagedChar != " " && stagedChar != "?" {
                stagedChanges += 1
            }
            if unstagedChar != " " && unstagedChar != "?" {
                unstagedChanges += 1
            }
            if statusCode == "??" {
                untrackedFiles += 1
            }
            if statusCode.contains("U") {
                conflictedFiles.append(filePath)
            }
        }
        
        let isDirty = stagedChanges > 0 || unstagedChanges > 0 || untrackedFiles > 0 || !conflictedFiles.isEmpty
        
        return RepositoryStatus(
            currentBranch: currentBranch,
            isDirty: isDirty,
            stagedChanges: stagedChanges,
            unstagedChanges: unstagedChanges,
            untrackedFiles: untrackedFiles,
            conflictedFiles: conflictedFiles
        )
    }
    
    // MARK: - Staging Operations
    
    /// `git add -- <file>`.
    func stageFile(repositoryPath: String, filePath: String) async throws {
        _ = try await runGitCommand(
            args: ["add", "--", filePath],
            workingDirectory: repositoryPath
        )
    }
    
    /// `git restore --staged -- <file>`.
    func unstageFile(repositoryPath: String, filePath: String) async throws {
        _ = try await runGitCommand(
            args: ["restore", "--staged", "--", filePath],
            workingDirectory: repositoryPath
        )
    }
    
    /// `git add .`
    func stageAll(repositoryPath: String) async throws {
        _ = try await runGitCommand(args: ["add", "."], workingDirectory: repositoryPath)
    }
    
    /// `git reset` (unstages everything, keeps working tree changes).
    func unstageAll(repositoryPath: String) async throws {
        _ = try await runGitCommand(args: ["reset"], workingDirectory: repositoryPath)
    }
    
    /// Files in the index that differ from HEAD.
    func getStagedFiles(repositoryPath: String) async throws -> [StagingFile] {
        try await statusFiles(repositoryPath: repositoryPath).staged
    }

    /// Working tree changes that are not staged yet, including untracked files.
    func getUnstagedFiles(repositoryPath: String) async throws -> [StagingFile] {
        try await statusFiles(repositoryPath: repositoryPath).unstaged
    }

    /// Staged and unstaged files from `git status --porcelain=v1 -z` (unquoted paths, renames, untracked files),
    /// with paths relative to the repository root.
    func statusFiles(repositoryPath: String) async throws -> (staged: [StagingFile], unstaged: [StagingFile]) {
        let (stdout, _) = try await runGitCommand(
            args: ["status", "--porcelain=v1", "-z", "--untracked-files=all"],
            workingDirectory: repositoryPath
        )
        return Self.parsePorcelainStatus(stdout)
    }

    /// Parses `git status --porcelain=v1 -z`: "XY path\0" entries (X = index, Y = work tree); renames and copies
    /// are followed by their original path as a separate entry.
    static func parsePorcelainStatus(_ output: String) -> (staged: [StagingFile], unstaged: [StagingFile]) {
        var staged: [StagingFile] = []
        var unstaged: [StagingFile] = []
        let entries = output.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var index = 0
        func status(_ code: Character) -> StagingFile.Status? {
            switch code {
            case "A": return .added
            case "M", "T": return .modified
            case "D": return .deleted
            case "R": return .renamed
            case "C": return .copied
            case "U": return .unmerged
            default: return nil
            }
        }
        while index < entries.count {
            let entry = entries[index]
            index += 1
            guard entry.count > 3 else { continue }
            let x = entry[entry.startIndex]
            let y = entry[entry.index(after: entry.startIndex)]
            let path = String(entry.dropFirst(3))
            // A rename or copy is followed by the original path.
            if x == "R" || x == "C" || y == "R" || y == "C" { index += 1 }
            if x == "?" && y == "?" {
                unstaged.append(StagingFile(path: path, status: .untracked, isStagedForCommit: false))
                continue
            }
            if x == "!" { continue }
            let conflicted = x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D")
            if conflicted {
                unstaged.append(StagingFile(path: path, status: .unmerged, isStagedForCommit: false))
                continue
            }
            if let indexStatus = status(x) {
                staged.append(StagingFile(path: path, status: indexStatus, isStagedForCommit: true))
            }
            if let worktreeStatus = status(y) {
                unstaged.append(StagingFile(path: path, status: worktreeStatus, isStagedForCommit: false))
            }
        }
        return (staged, unstaged)
    }

    // MARK: - Commit Operations
    
    /// Commits the index with `message` (plus an optional description paragraph) and returns the new commit.
    func commit(repositoryPath: String, message: String, description: String? = nil) async throws -> Commit {
        var fullMessage = message
        if let description {
            fullMessage += "\n\n" + description
        }
        
        _ = try await runGitCommand(
            args: ["commit", "-m", fullMessage],
            workingDirectory: repositoryPath
        )
        
        // Get the new commit
        let (stdout, _) = try await runGitCommand(
            args: ["rev-parse", "HEAD"],
            workingDirectory: repositoryPath
        )
        
        return try await getCommit(repositoryPath: repositoryPath, sha: stdout)
    }
    
    /// Replaces the message of the last commit (`commit --amend`); do not use on commits that were already pushed.
    func amendCommit(repositoryPath: String, message: String) async throws -> Commit {
        _ = try await runGitCommand(
            args: ["commit", "--amend", "-m", message],
            workingDirectory: repositoryPath
        )
        
        let (stdout, _) = try await runGitCommand(args: ["rev-parse", "HEAD"], workingDirectory: repositoryPath)
        return try await getCommit(repositoryPath: repositoryPath, sha: stdout)
    }
    
    /// One page of history, newest first (`page` starts at 1).
    func getCommitHistory(repositoryPath: String, page: Int, pageSize: Int) async throws -> [Commit] {
        let skip = max(0, page - 1) * max(1, pageSize)
        let format = "%H%n%aN%n%aE%n%aI%n%cN%n%cE%n%cI%n%B%x00"
        
        let (stdout, _) = try await runGitCommand(
            args: ["log", "--format=\(format)", "-n", "\(pageSize)", "--skip", "\(skip)"],
            workingDirectory: repositoryPath
        )
        
        return parseCommits(from: stdout)
    }
    
    /// Number of commits reachable from HEAD.
    func getCommitCount(repositoryPath: String) async throws -> Int {
        let (stdout, _) = try await runGitCommand(
            args: ["rev-list", "--count", "HEAD"],
            workingDirectory: repositoryPath
        )
        return Int(stdout) ?? 0
    }
    
    /// Details of one commit (author, committer, dates, message).
    func getCommit(repositoryPath: String, sha: String) async throws -> Commit {
        let format = "%H%n%aN%n%aE%n%aI%n%cN%n%cE%n%cI%n%B%x00"
        
        let (stdout, _) = try await runGitCommand(
            args: ["show", "--format=\(format)", try Self.validatedRef(sha), "--"],
            workingDirectory: repositoryPath
        )
        
        let commits = parseCommits(from: stdout)
        guard let commit = commits.first else {
            throw GitError.parseError(context: "commit", details: "Could not parse commit \(sha)")
        }
        
        return commit
    }
    
    // MARK: - Diff Operations
    
    /// Diff of one file: working tree vs index, or between two revisions when both are given.
    func getDiffForFile(
        repositoryPath: String,
        filePath: String,
        oldRevision: String? = nil,
        newRevision: String? = nil
    ) async throws -> FileDiff {
        var args = ["diff"]
        if let oldRevision, let newRevision {
            args.append("\(try Self.validatedRef(oldRevision))...\(try Self.validatedRef(newRevision))")
        }
        args.append(contentsOf: ["--", filePath])
        
        let (stdout, _) = try await runGitCommand(args: args, workingDirectory: repositoryPath)
        return try parseDiff(from: stdout, filePath: filePath)
    }
    
    /// Changes on `branch2` since it diverged from `branch1` (`branch1...branch2`).
    func getDiffBetweenBranches(repositoryPath: String, branch1: String, branch2: String) async throws -> [FileDiff] {
        let (stdout, _) = try await runGitCommand(
            args: ["diff", "\(try Self.validatedRef(branch1))...\(try Self.validatedRef(branch2))", "--"],
            workingDirectory: repositoryPath
        )
        
        return try parseDiffOutput(from: stdout)
    }
    
    /// Diff of everything staged (`diff --cached`).
    func getDiffStagedChanges(repositoryPath: String) async throws -> [FileDiff] {
        let (stdout, _) = try await runGitCommand(args: ["diff", "--cached"], workingDirectory: repositoryPath)
        return try parseDiffOutput(from: stdout)
    }
    
    /// Diff of working tree changes that are not staged.
    func getDiffUnstagedChanges(repositoryPath: String) async throws -> [FileDiff] {
        let (stdout, _) = try await runGitCommand(args: ["diff"], workingDirectory: repositoryPath)
        return try parseDiffOutput(from: stdout)
    }
    
    // MARK: - Remote Operations (Fetch/Push/Pull)
    
    /// `git fetch <remote> [<branch>]`.
    func fetch(repositoryPath: String, remoteName: String, branch: String? = nil) async throws {
        var args = ["fetch", try Self.validatedRef(remoteName)]
        if let branch {
            args.append(try Self.validatedRef(branch))
        }
        _ = try await runGitCommand(args: args, workingDirectory: repositoryPath)
    }
    
    /// `git pull <remote> [<branch>]` (merge strategy, never opens an editor).
    func pull(repositoryPath: String, remoteName: String, branch: String? = nil) async throws {
        var args = ["pull", try Self.validatedRef(remoteName)]
        if let branch {
            args.append(try Self.validatedRef(branch))
        }
        _ = try await runGitCommand(args: args, workingDirectory: repositoryPath)
    }
    
    /// `git push [--force-with-lease] <remote> [<branch>]`.
    func push(repositoryPath: String, remoteName: String, branch: String? = nil, forcePush: Bool = false) async throws {
        var args = ["push"]
        if forcePush {
            // `--force-with-lease` refuses to overwrite remote commits the user has not seen, unlike `--force`.
            args.append("--force-with-lease")
        }
        args.append(try Self.validatedRef(remoteName))
        if let branch {
            args.append(try Self.validatedRef(branch))
        }
        _ = try await runGitCommand(args: args, workingDirectory: repositoryPath)
    }
    
    // MARK: - Merge Operations
    
    /// `git merge <branch>`; conflicts leave the repository in a merging state.
    func merge(repositoryPath: String, branchName: String) async throws {
        _ = try await runGitCommand(args: ["merge", try Self.validatedRef(branchName)], workingDirectory: repositoryPath)
    }
    
    /// Paths with unresolved merge conflicts.
    func getConflictedFiles(repositoryPath: String) async throws -> [String] {
        let status = try await getRepositoryStatus(repositoryPath: repositoryPath)
        return status.conflictedFiles
    }
    
    /// Resolves one file by taking ours/theirs or writing manual content, then stages it. `.both` is not supported.
    func resolveConflict(repositoryPath: String, filePath: String, side: ConflictResolutionSide) async throws {
        switch side {
        case .current:
            _ = try await runGitCommand(args: ["checkout", "--ours", "--", filePath], workingDirectory: repositoryPath)
        case .incoming:
            _ = try await runGitCommand(args: ["checkout", "--theirs", "--", filePath], workingDirectory: repositoryPath)
        case .manual(let content):
            let repoRoot = URL(fileURLWithPath: repositoryPath).standardizedFileURL
            let target = repoRoot.appendingPathComponent(filePath).standardizedFileURL
            // Refuse `../` paths that would write outside the repository.
            guard target.path.hasPrefix(repoRoot.path + "/") else {
                throw GitError.fileNotFound(path: filePath)
            }
            try content.write(toFile: target.path, atomically: true, encoding: .utf8)
        case .both:
            // Keep both versions: our lines followed by theirs, conflict markers removed.
            let repoRoot = URL(fileURLWithPath: repositoryPath).standardizedFileURL
            let target = repoRoot.appendingPathComponent(filePath).standardizedFileURL
            guard target.path.hasPrefix(repoRoot.path + "/") else {
                throw GitError.fileNotFound(path: filePath)
            }
            let text = try String(contentsOf: target, encoding: .utf8)
            let sections = Conflict3WayParser().parse(text)
            var lines: [String] = []
            for section in sections {
                switch section.type {
                case .normal:
                    lines.append(section.content)
                case .ours, .theirs:
                    // Empty sides (a side that deleted everything) add nothing.
                    if !section.content.isEmpty { lines.append(section.content) }
                case .base:
                    break
                }
            }
            try lines.joined(separator: "\n").write(to: target, atomically: true, encoding: .utf8)
        }
        _ = try await runGitCommand(args: ["add", "--", filePath], workingDirectory: repositoryPath)
    }
    
    /// Commits the merge when no conflicts remain.
    func completeMerge(repositoryPath: String) async throws {
        // Get current merge status
        let status = try await getRepositoryStatus(repositoryPath: repositoryPath)
        if status.conflictedFiles.isEmpty {
            // All conflicts resolved, complete the merge with a commit
            _ = try await commit(repositoryPath: repositoryPath, message: "Merge completed")
        }
    }
    
    /// `git merge --abort`.
    func abortMerge(repositoryPath: String) async throws {
        _ = try await runGitCommand(args: ["merge", "--abort"], workingDirectory: repositoryPath)
    }
    
    // MARK: - Parsing Helpers
    
    /// Parses `git log` output produced with the NUL-terminated format used here.
    func parseCommits(from output: String) -> [Commit] {
        let commits = output.split(separator: "\0", omittingEmptySubsequences: true)
        var result: [Commit] = []
        
        for commitBlock in commits {
            let lines = commitBlock.split(separator: "\n", omittingEmptySubsequences: false)
            guard lines.count >= 7 else { continue }
            
            let sha = String(lines[0])
            let authorName = String(lines[1])
            let authorEmail = String(lines[2])
            let authorDateStr = String(lines[3])
            let committerName = String(lines[4])
            let committerEmail = String(lines[5])
            let committerDateStr = String(lines[6])
            
            let message = lines.count > 7 ? String(lines[7...].joined(separator: "\n")) : ""
            
            let authorDate = ISO8601DateFormatter().date(from: authorDateStr) ?? Date()
            let committerDate = ISO8601DateFormatter().date(from: committerDateStr) ?? Date()
            
            let author = Author(name: authorName, email: authorEmail, timestamp: authorDate)
            let committer = Author(name: committerName, email: committerEmail, timestamp: committerDate)
            
            result.append(Commit(sha: sha, author: author, committer: committer, message: message))
        }
        
        return result
    }
    
    /// Parses the diff of a single file.
    func parseDiff(from output: String, filePath: String) throws -> FileDiff {
        let diffs = try parseDiffOutput(from: output)
        return diffs.first ?? FileDiff(filePath: filePath, status: .modified, hunks: [])
    }
    
    /// Parses a multi-file unified diff into `FileDiff`s.
    func parseDiffOutput(from output: String) throws -> [FileDiff] {
        var diffs: [FileDiff] = []
        var currentFileDiff: FileDiff?
        var currentHunk: DiffHunk?
        var currentLines: [DiffLine] = []
        var lineNumber = 0
        
        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            let lineStr = String(line)
            
            if lineStr.hasPrefix("diff --git") {
                // Save previous diff if any
                if let fileDiff = currentFileDiff {
                    if currentHunk != nil {
                        currentHunk = nil
                    }
                    diffs.append(fileDiff)
                }
                
                // Parse new file path
                let parts = lineStr.split(separator: " ")
                let filePath = parts.count > 3 ? String(parts[parts.count - 1]) : "unknown"
                currentFileDiff = FileDiff(filePath: filePath, status: .modified, hunks: [])
                currentLines = []
                lineNumber = 0
            } else if lineStr.hasPrefix("@@") {
                // Save previous hunk if any
                if let hunk = currentHunk, let fileDiff = currentFileDiff {
                    var mutableDiff = fileDiff
                    var hunks = mutableDiff.hunks
                    hunks.append(hunk)
                    mutableDiff = FileDiff(filePath: mutableDiff.filePath, oldFilePath: mutableDiff.oldFilePath, status: mutableDiff.status, hunks: hunks)
                    currentFileDiff = mutableDiff
                }
                
                // Parse hunk header
                currentHunk = parseHunkHeader(lineStr)
                currentLines = []
            } else if currentHunk != nil {
                // Parse diff line
                let type: DiffLine.LineType
                let content: String
                
                if lineStr.hasPrefix("+") && !lineStr.hasPrefix("+++") {
                    type = .added
                    content = String(lineStr.dropFirst())
                } else if lineStr.hasPrefix("-") && !lineStr.hasPrefix("---") {
                    type = .removed
                    content = String(lineStr.dropFirst())
                } else if lineStr.hasPrefix(" ") {
                    type = .context
                    content = String(lineStr.dropFirst())
                } else {
                    type = .context
                    content = lineStr
                }
                
                lineNumber += 1
                currentLines.append(DiffLine(lineNumber: lineNumber, type: type, content: content))
            }
        }
        
        // Save last diff
        if let hunk = currentHunk, let fileDiff = currentFileDiff {
            var mutableDiff = fileDiff
            var hunks = mutableDiff.hunks
            hunks.append(hunk)
            mutableDiff = FileDiff(filePath: mutableDiff.filePath, oldFilePath: mutableDiff.oldFilePath, status: mutableDiff.status, hunks: hunks)
            currentFileDiff = mutableDiff
        }
        
        if let fileDiff = currentFileDiff {
            diffs.append(fileDiff)
        }
        
        return diffs
    }
    
    /// Parses an `@@ -a,b +c,d @@` header; returns zeros if it does not match.
    func parseHunkHeader(_ header: String) -> DiffHunk {
        // Parse "@@ -oldStart,oldCount +newStart,newCount @@"
        let regex = try! NSRegularExpression(pattern: "@@ -(\\d+)(?:,(\\d+))? \\+(\\d+)(?:,(\\d+))? @@", options: [])
        let nsString = header as NSString
        
        if let match = regex.firstMatch(in: header, options: [], range: NSRange(location: 0, length: nsString.length)) {
            let oldStart = Int(nsString.substring(with: match.range(at: 1))) ?? 1
            let oldCount = match.range(at: 2).length > 0 ? Int(nsString.substring(with: match.range(at: 2))) ?? 1 : 1
            let newStart = Int(nsString.substring(with: match.range(at: 3))) ?? 1
            let newCount = match.range(at: 4).length > 0 ? Int(nsString.substring(with: match.range(at: 4))) ?? 1 : 1
            
            return DiffHunk(
                oldStartLine: oldStart,
                oldLineCount: oldCount,
                newStartLine: newStart,
                newLineCount: newCount,
                header: header,
                lines: []
            )
        }
        
        return DiffHunk(oldStartLine: 0, oldLineCount: 0, newStartLine: 0, newLineCount: 0, header: header, lines: [])
    }
}
