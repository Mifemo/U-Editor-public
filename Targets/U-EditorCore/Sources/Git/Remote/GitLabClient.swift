import Foundation

/// GitLab REST API client for MRs, discussions, and repository operations.
/// Uses OAuth tokens or personal access tokens for authentication.
public actor GitLabClient: Sendable {
    private let baseURL: String
    private let token: String
    private let session: URLSession
    
    /// Initialize GitLab client. Default to gitlab.com; supports self-hosted instances.
    public init(token: String, baseURL: String = "https://gitlab.com/api/v4") {
        self.token = token
        self.baseURL = baseURL
        let config = URLSessionConfiguration.default
        config.httpShouldUsePipelining = true
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config)
    }
    
    // MARK: - GitLab Models (nested for scope)
    
    /// GitLab project.
    public struct Project: Codable, Sendable {
        public let id: Int
        public let name: String
        public let pathWithNamespace: String
        public let description: String?
        public let webURL: String
        public let defaultBranch: String?
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, name, description
            case pathWithNamespace = "path_with_namespace"
            case webURL = "web_url"
            case defaultBranch = "default_branch"
        }
    }
    
    /// GitLab user.
    public struct User: Codable, Sendable {
        public let id: Int
        public let username: String
        public let name: String?
        public let email: String?
        public let avatarURL: String?
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, username, name, email
            case avatarURL = "avatar_url"
        }
    }
    
    /// GitLab merge request.
    public struct MergeRequest: Codable, Sendable {
        public let id: Int
        public let iid: Int // Internal ID per project
        public let title: String
        public let description: String?
        public let state: String // "opened", "closed", "locked", "merged"
        public let author: User
        public let createdAt: String
        public let updatedAt: String
        public let closedAt: String?
        public let mergedAt: String?
        public let mergedBy: User?
        public let sourceBranch: String
        public let targetBranch: String
        public let webURL: String
        public let draft: Bool
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, iid, title, description, state, author, draft
            case createdAt = "created_at"
            case updatedAt = "updated_at"
            case closedAt = "closed_at"
            case mergedAt = "merged_at"
            case mergedBy = "merged_by"
            case sourceBranch = "source_branch"
            case targetBranch = "target_branch"
            case webURL = "web_url"
        }
    }
    
    /// A discussion thread on a merge request.
    public struct Discussion: Codable, Sendable {
        public let id: String
        public let notes: [Note]
    }
    
    /// One comment inside a discussion.
    public struct Note: Codable, Sendable {
        public let id: Int
        public let body: String
        public let author: User
        public let createdAt: String
        public let updatedAt: String
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, body, author
            case createdAt = "created_at"
            case updatedAt = "updated_at"
        }
    }
    
    /// Approval state of a merge request.
    public struct Approval: Codable, Sendable {
        public let id: Int
        public let user: User
        public let createdAt: String
        
        /// Maps Swift property names to their serialized (JSON) keys.
        enum CodingKeys: String, CodingKey {
            case id, user
            case createdAt = "created_at"
        }
    }
    
    // MARK: - Public Methods
    
    /// Verify that the OAuth token is valid by fetching authenticated user info.
    public func verifyToken() async throws -> User {
        let url = URL(string: "\(baseURL)/user")!
        let request = createRequest(url: url)
        return try await fetch(User.self, request: request)
    }
    
    /// Get project information by ID or path.
    public func getProject(id: String) async throws -> Project {
        let encodedId = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id
        let url = URL(string: "\(baseURL)/projects/\(encodedId)")!
        let request = createRequest(url: url)
        return try await fetch(Project.self, request: request)
    }
    
    /// List merge requests for a project.
    public func listMergeRequests(
        projectId: String,
        state: String = "all",
        page: Int = 1,
        perPage: Int = 20
    ) async throws -> [MergeRequest] {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        var components = URLComponents(string: "\(baseURL)/projects/\(encodedId)/merge_requests")!
        components.queryItems = [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(perPage))
        ]
        let request = createRequest(url: components.url!)
        return try await fetch([MergeRequest].self, request: request)
    }
    
    /// Get a specific merge request.
    public func getMergeRequest(projectId: String, mrIid: Int) async throws -> MergeRequest {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)")!
        let request = createRequest(url: url)
        return try await fetch(MergeRequest.self, request: request)
    }
    
    /// Create a merge request.
    public func createMergeRequest(
        projectId: String,
        title: String,
        description: String?,
        sourceBranch: String,
        targetBranch: String,
        draft: Bool = false
    ) async throws -> MergeRequest {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests")!
        var request = createRequest(url: url, method: "POST")
        
        let payload: [String: Any] = [
            "title": title,
            "description": description ?? "",
            "source_branch": sourceBranch,
            "target_branch": targetBranch,
            "draft": draft
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(MergeRequest.self, request: request)
    }
    
    /// List discussions (threads) on a merge request.
    public func listDiscussions(projectId: String, mrIid: Int) async throws -> [Discussion] {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)/discussions")!
        let request = createRequest(url: url)
        return try await fetch([Discussion].self, request: request)
    }
    
    /// Add a note/comment to a merge request discussion.
    public func addNote(
        projectId: String,
        mrIid: Int,
        body: String
    ) async throws -> Note {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)/notes")!
        var request = createRequest(url: url, method: "POST")
        
        let payload: [String: Any] = ["body": body]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(Note.self, request: request)
    }
    
    /// List approvals on a merge request.
    public func listApprovals(projectId: String, mrIid: Int) async throws -> [Approval] {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)/approvals")!
        let request = createRequest(url: url)
        return try await fetch([Approval].self, request: request)
    }
    
    /// Approve a merge request.
    public func approveMergeRequest(projectId: String, mrIid: Int) async throws -> [String: Any] {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)/approve")!
        var request = createRequest(url: url, method: "POST")
        
        let (data, response) = try await session.data(for: request)
        
        try Self.validate(response)
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitLabClientError.invalidResponse
        }
        
        return json
    }
    
    /// Merge a merge request.
    public func mergeMergeRequest(
        projectId: String,
        mrIid: Int,
        commitMessage: String? = nil,
        shouldRemoveSourceBranch: Bool = false,
        mergeWhenPipelineSucceeds: Bool = false
    ) async throws -> MergeRequest {
        let encodedId = projectId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? projectId
        let url = URL(string: "\(baseURL)/projects/\(encodedId)/merge_requests/\(mrIid)/merge")!
        var request = createRequest(url: url, method: "PUT")
        
        var payload: [String: Any] = [
            "should_remove_source_branch": shouldRemoveSourceBranch,
            "merge_when_pipeline_succeeds": mergeWhenPipelineSucceeds
        ]
        if let commitMessage = commitMessage {
            payload["commit_message"] = commitMessage
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        return try await fetch(MergeRequest.self, request: request)
    }
    
    // MARK: - Private Methods
    
    private func createRequest(url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
    
    /// Maps HTTP status codes to specific errors: 401 -> `invalidToken`, 429 -> `rateLimited`, other non-2xx -> `invalidResponse`.
    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw GitLabClientError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return
        case 401: throw GitLabClientError.invalidToken
        case 429: throw GitLabClientError.rateLimited
        default: throw GitLabClientError.invalidResponse
        }
    }

    private func fetch<T: Decodable>(_ type: T.Type, request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        
        try Self.validate(response)
        
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw GitLabClientError.decodingError(error)
        }
    }
}

// MARK: - Error Handling

/// Errors of the GitLab client.
public enum GitLabClientError: LocalizedError, Sendable {
    case invalidResponse
    case decodingError(Error)
    case networkError(Error)
    case invalidToken
    case rateLimited
    
    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from GitLab API"
        case .decodingError:
            return "Failed to decode GitLab API response"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidToken:
            return "Invalid GitLab authentication token"
        case .rateLimited:
            return "GitLab API rate limit exceeded"
        }
    }
}
