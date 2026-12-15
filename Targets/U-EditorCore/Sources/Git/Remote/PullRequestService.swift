import Foundation

/// The hosted repository behind a git remote URL (`https://github.com/owner/repo.git`, `git@gitlab.com:group/sub/repo.git`,
/// `ssh://git@host:22/owner/repo`).
struct RemoteRepository: Equatable, Sendable {
    enum Kind: String, Sendable {
        case gitHub, gitLab
    }

    var kind: Kind
    /// Host name without port ("github.com", "gitlab.example.org").
    var host: String
    /// Owner or (GitLab) group path, e.g. "group/subgroup".
    var namespace: String
    var name: String

    /// "owner/repo" (GitLab: the full project path).
    var path: String { namespace + "/" + name }
    var webURL: URL? { URL(string: "https://\(host)/\(path)") }

    /// GitLab API root for this host.
    var gitLabAPIBase: String { "https://\(host)/api/v4" }

    /// Parses a remote URL. GitHub is recognized by its host; GitLab by "gitlab" in the host name or by the
    /// self-hosted GitLab server set in Settings › Accounts.
    static func parse(_ remoteURL: String, gitLabHost: String = PullRequestService.configuredGitLabHost) -> RemoteRepository? {
        var text = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var host: String
        var path: String
        if let schemeRange = text.range(of: "://") {
            // https://user@host:port/path or ssh://git@host:port/path
            text = String(text[schemeRange.upperBound...])
            guard let slash = text.firstIndex(of: "/") else { return nil }
            host = String(text[..<slash])
            path = String(text[text.index(after: slash)...])
            if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
            if let colon = host.firstIndex(of: ":") { host = String(host[..<colon]) }
        } else if let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/") {
            // scp-like: git@host:owner/repo.git
            host = String(text[..<colon])
            path = String(text[text.index(after: colon)...])
            if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        } else {
            return nil
        }
        host = host.lowercased()
        if path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let components = path.split(separator: "/").map(String.init)
        guard components.count >= 2, !host.isEmpty else { return nil }

        let kind: Kind
        if host == "github.com" || host == "www.github.com" || host == "ssh.github.com" {
            kind = .gitHub
            host = "github.com"
        } else if host.contains("gitlab") || (!gitLabHost.isEmpty && host == gitLabHost.lowercased()) {
            kind = .gitLab
        } else {
            return nil
        }
        // GitHub repositories are always owner/repo; GitLab projects can be nested in subgroups.
        if kind == .gitHub && components.count != 2 { return nil }
        return RemoteRepository(kind: kind, host: host, namespace: components.dropLast().joined(separator: "/"),
                                name: components[components.count - 1])
    }
}

/// One pull request (GitHub) or merge request (GitLab), as shown in the Git panel.
struct PullRequestSummary: Identifiable, Equatable, Sendable {
    enum State: String, Sendable {
        case open, draft, merged, closed
    }

    /// The PR number (GitHub) or MR iid (GitLab).
    var number: Int
    var title: String
    var body: String
    var author: String
    var state: State
    var sourceBranch: String
    var targetBranch: String
    var createdAt: Date?
    var updatedAt: Date?
    var url: URL?

    var id: Int { number }
}

/// Lists pull/merge requests of the project's remote and checks them out, using the tokens saved in Settings › Accounts.
enum PullRequestService {
    /// Which requests to list.
    enum Filter: String, CaseIterable, Identifiable, Sendable {
        case open = "Open", closed = "Closed", all = "All"
        var id: String { rawValue }
    }

    enum ServiceError: LocalizedError {
        case unsupportedRemote(String)
        case notSignedIn(RemoteRepository.Kind)

        var errorDescription: String? {
            switch self {
            case .unsupportedRemote(let url):
                return "The remote \(url) is not a GitHub or GitLab repository. For a self-hosted GitLab, enter its host in Settings › Accounts."
            case .notSignedIn(let kind):
                return "Add a \(kind == .gitHub ? "GitHub" : "GitLab") access token in Settings › Accounts to see its \(kind == .gitHub ? "pull" : "merge") requests."
            }
        }
    }

    static let gitLabHostKey = "git.gitlabHost"
    static func loginKey(_ kind: RemoteRepository.Kind) -> String { "git.account.\(kind.rawValue).login" }

    /// The self-hosted GitLab server from Settings › Accounts ("" = gitlab.com only).
    static var configuredGitLabHost: String {
        (UserDefaults.standard.string(forKey: gitLabHostKey) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func authProvider(for kind: RemoteRepository.Kind) -> AuthenticationManager.Provider {
        kind == .gitHub ? .gitHub : .gitLab
    }

    /// The API base for GitLab accounts: the configured server, else gitlab.com.
    static var gitLabAPIBase: String {
        let host = configuredGitLabHost
        return host.isEmpty ? "https://gitlab.com/api/v4" : "https://\(host)/api/v4"
    }

    /// The token saved for `kind`, or nil.
    static func token(for kind: RemoteRepository.Kind) async -> String? {
        let token = try? await AuthenticationManager().getToken(provider: authProvider(for: kind))
        return (token?.isEmpty ?? true) ? nil : token
    }

    /// The URL of `origin` (or the first remote) of the repository at `repositoryPath`.
    static func remoteURL(repositoryPath: String) async throws -> String {
        let backend = ProcessGitBackend()
        let remotes = try await backend.runGitCommand(args: ["remote"], workingDirectory: repositoryPath).stdout
            .split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let remote = remotes.contains("origin") ? "origin" : remotes.first else { throw GitPanelError.noRemote }
        return try await backend.runGitCommand(args: ["remote", "get-url", remote], workingDirectory: repositoryPath)
            .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The hosted repository of the project, or an error explaining why there is none.
    static func repository(repositoryPath: String) async throws -> RemoteRepository {
        let url = try await remoteURL(repositoryPath: repositoryPath)
        guard let repository = RemoteRepository.parse(url) else { throw ServiceError.unsupportedRemote(url) }
        return repository
    }

    /// Up to 50 requests of `repository`, most recently updated first.
    static func list(_ repository: RemoteRepository, filter: Filter) async throws -> [PullRequestSummary] {
        guard let token = await token(for: repository.kind) else { throw ServiceError.notSignedIn(repository.kind) }
        var result: [PullRequestSummary]
        switch repository.kind {
        case .gitHub:
            let client = GitHubClient(token: token)
            let state = filter == .open ? "open" : filter == .closed ? "closed" : "all"
            let requests = try await client.listPullRequests(owner: repository.namespace, repo: repository.name,
                                                             state: state, page: 1, perPage: 50)
            result = requests.map { pr in
                PullRequestSummary(
                    number: pr.number, title: pr.title, body: pr.body ?? "", author: pr.user.login,
                    state: pr.mergedAt != nil ? .merged : pr.state == "open" ? (pr.draft ? .draft : .open) : .closed,
                    sourceBranch: pr.head.ref, targetBranch: pr.base.ref,
                    createdAt: parseDate(pr.createdAt), updatedAt: parseDate(pr.updatedAt), url: URL(string: pr.htmlURL))
            }
        case .gitLab:
            let base = repository.host == "gitlab.com" ? "https://gitlab.com/api/v4" : repository.gitLabAPIBase
            let client = GitLabClient(token: token, baseURL: base)
            // GitLab's "closed" excludes merged requests; list everything and filter instead.
            let state = filter == .open ? "opened" : "all"
            let requests = try await client.listMergeRequests(projectId: repository.path, state: state, page: 1, perPage: 50)
            result = requests.map { mr in
                let state: PullRequestSummary.State
                switch mr.state {
                case "opened": state = mr.draft ? .draft : .open
                case "merged": state = .merged
                default: state = .closed
                }
                return PullRequestSummary(
                    number: mr.iid, title: mr.title, body: mr.description ?? "", author: mr.author.username,
                    state: state, sourceBranch: mr.sourceBranch, targetBranch: mr.targetBranch,
                    createdAt: parseDate(mr.createdAt), updatedAt: parseDate(mr.updatedAt), url: URL(string: mr.webURL))
            }
            if filter == .closed { result.removeAll { $0.state == .open || $0.state == .draft } }
        }
        return result.sorted { ($0.updatedAt ?? .distantPast) > ($1.updatedAt ?? .distantPast) }
    }

    /// The local branch a request is checked out to ("pr/12", "mr/7").
    static func localBranch(for request: PullRequestSummary, kind: RemoteRepository.Kind) -> String {
        (kind == .gitHub ? "pr/" : "mr/") + String(request.number)
    }

    /// git arguments that fetch the request's head into its local branch (works for forks too).
    static func fetchArguments(for request: PullRequestSummary, kind: RemoteRepository.Kind, remote: String = "origin") -> [String] {
        let ref = kind == .gitHub ? "pull/\(request.number)/head" : "merge-requests/\(request.number)/head"
        return ["fetch", remote, "+\(ref):\(localBranch(for: request, kind: kind))"]
    }

    /// Fetches the request and switches to its local branch.
    static func checkout(_ request: PullRequestSummary, kind: RemoteRepository.Kind, repositoryPath: String) async throws -> String {
        let backend = ProcessGitBackend()
        let remotes = try await backend.runGitCommand(args: ["remote"], workingDirectory: repositoryPath).stdout
        let remote = remotes.split(separator: "\n").contains("origin") ? "origin"
            : (remotes.split(separator: "\n").first.map(String.init) ?? "origin")
        let branch = localBranch(for: request, kind: kind)
        let current = try? await backend.getCurrentBranch(repositoryPath: repositoryPath)
        if current == branch {
            // git refuses to fetch into the checked-out branch: pull the head instead.
            let ref = kind == .gitHub ? "pull/\(request.number)/head" : "merge-requests/\(request.number)/head"
            _ = try await backend.runGitCommand(args: ["pull", "--ff-only", remote, ref], workingDirectory: repositoryPath)
        } else {
            _ = try await backend.runGitCommand(args: fetchArguments(for: request, kind: kind, remote: remote),
                                                workingDirectory: repositoryPath)
            _ = try await backend.runGitCommand(args: ["checkout", branch], workingDirectory: repositoryPath)
        }
        return branch
    }

    /// Verifies `token` with the host's API and returns the account name.
    static func verify(token: String, kind: RemoteRepository.Kind) async throws -> String {
        switch kind {
        case .gitHub: return try await GitHubClient(token: token).verifyToken().login
        case .gitLab: return try await GitLabClient(token: token, baseURL: gitLabAPIBase).verifyToken().username
        }
    }

    /// Where to create a token with the scopes the panel needs.
    static func tokenCreationURL(for kind: RemoteRepository.Kind) -> URL? {
        switch kind {
        case .gitHub:
            return URL(string: "https://github.com/settings/tokens/new?scopes=repo&description=U-Editor")
        case .gitLab:
            let host = configuredGitLabHost.isEmpty ? "gitlab.com" : configuredGitLabHost
            return URL(string: "https://\(host)/-/user_settings/personal_access_tokens?name=U-Editor&scopes=read_api")
        }
    }

    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
