import Foundation

/// GitHub REST API client for PRs, reviews, and repository operations.
/// Uses OAuth tokens or personal access tokens for authentication.
public actor GitHubClient: Sendable {
    private let baseURL = "https://api.github.com"
    private let token: String
    private let session: URLSession
    
    public init(token: String) {
        self.token = token
        let config = URLSessionConfiguration.default
        config.httpShouldUsePipelining = true
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - GitHub Models (nested for scope)
    
    /// GitHub repository as returned by the REST API.
    public struct Repository: Codable, Sendable {
        public let id: Int
        public let name: String
        public let fullName: String
        public let owner: User
        public let `private`: Bool
        public let htmlURL: String
        public let description: String?
        public let defaultBranch: String
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, name, owner, `private`, description
            case fullName = "full_name"
            case htmlURL = "html_url"
            case defaultBranch = "default_branch"
        }
    }
    
    /// GitHub user.
    public struct User: Codable, Sendable {
        public let id: Int
        public let login: String
        public let name: String?
        public let email: String?
        public let avatarURL: String?
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, login, name, email
            case avatarURL = "avatar_url"
        }
    }
    
    /// GitHub pull request. `state` is "open" or "closed"; merged PRs have `mergedAt` set.
    public struct PullRequest: Codable, Sendable {
        public let id: Int
        public let number: Int
        public let title: String
        public let body: String?
        public let state: String // "open", "closed", "merged"
        public let user: User
        public let createdAt: String
        public let updatedAt: String
        public let closedAt: String?
        public let mergedAt: String?
        public let mergedBy: User?
        public let head: Branch
        public let base: Branch
        public let htmlURL: String
        public let draft: Bool
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, number, title, body, state, user, head, base, draft
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case closedAt = "closed_at"
            case mergedAt = "merged_at"
            case mergedBy = "merged_by"
            case htmlURL = "html_url"
        }
    }
    
    /// A PR head or base: ref, commit sha and (possibly missing, e.g. deleted fork) repository.
    public struct Branch: Codable, Sendable {
        public let ref: String
        public let sha: String
        public let repo: Repository?
    }
    
    /// GitHub issue.
    public struct Issue: Codable, Sendable {
        public let id: Int
        public let number: Int
        public let title: String
        public let body: String?
        public let state: String
        public let createdAt: String
        public let labels: [Label]
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, number, title, body, state, labels
            case createdAt = "created_at"
        }
    }
    
    /// Issue/PR label (name and hex color).
    public struct Label: Codable, Sendable {
        public let name: String
        public let color: String
    }
    
    /// A pull request review (approved, changes requested, ...).
    public struct Review: Codable, Sendable {
        public let id: Int
        public let user: User
        public let state: String // "APPROVED", "CHANGES_REQUESTED", "COMMENTED", "DISMISSED", "PENDING"
        public let body: String?
        public let submittedAt: String?
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, user, state, body
            case submittedAt = "submitted_at"
        }
    }
    
    /// A pull request comment. Comments created with `addComment` are listed by `listIssueComments`; `listComments` returns diff review comments.
    public struct Comment: Codable, Sendable {
        public let id: Int
        public let user: User
        public let body: String
        public let createdAt: String
        public let updatedAt: String
        public let htmlURL: String
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, user, body
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case htmlURL = "html_url"
        }
    }
    
    // MARK: - Public Methods
    
    /// Verify that the OAuth token is valid by fetching authenticated user info.
    public func verifyToken() async throws -> User {
        let url = URL(string: "\(baseURL)/user")!
        let request = createRequest(url: url)
        return try await fetch(User.self, request: request)
    }
    
    /// Get repository information.
    public func getRepository(owner: String, repo: String) async throws -> Repository {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)")!
        let request = createRequest(url: url)
        return try await fetch(Repository.self, request: request)
    }
    
    /// List pull requests for a repository.
    public func listPullRequests(
        owner: String,
        repo: String,
        state: String = "all",
        page: Int = 1,
        perPage: Int = 20
    ) async throws -> [PullRequest] {
        var components = URLComponents(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls")!
        components.queryItems = [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(perPage))
        ]
        let request = createRequest(url: components.url!)
        return try await fetch([PullRequest].self, request: request)
    }
    
    /// Get a specific pull request.
    public func getPullRequest(owner: String, repo: String, number: Int) async throws -> PullRequest {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls/\(number)")!
        let request = createRequest(url: url)
        return try await fetch(PullRequest.self, request: request)
    }
    
    /// Create a pull request.
    public func createPullRequest(
        owner: String,
        repo: String,
        title: String,
        body: String?,
        head: String,
        base: String,
        draft: Bool = false
    ) async throws -> PullRequest {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls")!
        var request = createRequest(url: url, method: "POST")
        
        let payload: [String: Any] = [
            "title": title,
            "body": body ?? "",
            "head": head,
            "base": base,
            "draft": draft
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(PullRequest.self, request: request)
    }
    
    /// List reviews for a pull request.
    public func listReviews(owner: String, repo: String, prNumber: Int) async throws -> [Review] {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls/\(prNumber)/reviews")!
        let request = createRequest(url: url)
        return try await fetch([Review].self, request: request)
    }
    
    /// Submit a review (APPROVE, REQUEST_CHANGES, or COMMENT).
    public func submitReview(
        owner: String,
        repo: String,
        prNumber: Int,
        event: String,
        body: String? = nil
    ) async throws -> Review {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls/\(prNumber)/reviews")!
        var request = createRequest(url: url, method: "POST")
        
        var payload: [String: Any] = ["event": event]
        if let body = body {
            payload["body"] = body
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(Review.self, request: request)
    }
    
    /// List comments on a pull request.
    public func listComments(owner: String, repo: String, prNumber: Int) async throws -> [Comment] {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls/\(prNumber)/comments")!
        let request = createRequest(url: url)
        return try await fetch([Comment].self, request: request)
    }
    
    /// List the conversation comments of a pull request (the ones `addComment` creates). `listComments` returns
    /// inline review comments on the diff instead.
    public func listIssueComments(owner: String, repo: String, prNumber: Int) async throws -> [Comment] {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/issues/\(prNumber)/comments")!
        let request = createRequest(url: url)
        return try await fetch([Comment].self, request: request)
    }
    
    /// Add a comment to a pull request.
    public func addComment(
        owner: String,
        repo: String,
        prNumber: Int,
        body: String
    ) async throws -> Comment {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/issues/\(prNumber)/comments")!
        var request = createRequest(url: url, method: "POST")
        
        let payload: [String: Any] = ["body": body]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(Comment.self, request: request)
    }
    
    /// Merge a pull request.
    public func mergePullRequest(
        owner: String,
        repo: String,
        prNumber: Int,
        commitTitle: String? = nil,
        commitMessage: String? = nil,
        mergeMethod: String = "merge" // "merge", "squash", "rebase"
    ) async throws -> [String: Any] {
        let url = URL(string: "\(baseURL)/repos/\(owner)/\(repo)/pulls/\(prNumber)/merge")!
        var request = createRequest(url: url, method: "PUT")
        
        var payload: [String: Any] = ["merge_method": mergeMethod]
        if let commitTitle = commitTitle {
            payload["commit_title"] = commitTitle
        }
        if let commitMessage = commitMessage {
            payload["commit_message"] = commitMessage
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        let (data, response) = try await session.data(for: request)
        try Self.validate(response)
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubClientError.invalidResponse
        }
        
        return json
    }
    
    // MARK: - Private Methods
    
    private func createRequest(url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
    
    /// Maps HTTP status codes to specific errors: 401 -> `invalidToken`, 429 or an exhausted rate limit on 403
    /// -> `rateLimited`, any other non-2xx status -> `invalidResponse`.
    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw GitHubClientError.invalidResponse }
        switch http.statusCode {
        case 200..<300:
            return
        case 401:
            throw GitHubClientError.invalidToken
        case 429:
            throw GitHubClientError.rateLimited
        case 403 where http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0":
            throw GitHubClientError.rateLimited
        default:
            throw GitHubClientError.invalidResponse
        }
    }
    
    private func fetch<T: Decodable>(_ type: T.Type, request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        try Self.validate(response)
        
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw GitHubClientError.decodingError(error)
        }
    }
}

// MARK: - Error Handling

/// Errors of the client: invalid response, decoding, network, invalid token (401), rate limited (429 or exhausted quota).
public enum GitHubClientError: LocalizedError, Sendable {
    case invalidResponse
    case decodingError(Error)
    case networkError(Error)
    case invalidToken
    case rateLimited
    
    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from GitHub API"
        case .decodingError:
            return "Failed to decode GitHub API response"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidToken:
            return "Invalid GitHub authentication token"
        case .rateLimited:
            return "GitHub API rate limit exceeded"
        }
    }
}
