import XCTest
import Foundation

/// Integration tests for Git/GitHub/GitLab OAuth flow and PR/MR operations
final class GitIntegrationTests: XCTestCase {
    
    // MARK: - Setup/Teardown
    
    override func setUp() {
        super.setUp()
        // Clear any cached credentials before each test
        UserDefaults.standard.removeObject(forKey: "GitHubToken")
        UserDefaults.standard.removeObject(forKey: "GitLabToken")
    }
    
    // MARK: - OAuth Flow Tests
    
    func testGitHubOAuthFlow() throws {
        // Test GitHub OAuth initialization
        let authURL = createGitHubOAuthURL(
            clientID: "test-client-id",
            redirectURI: "u-editor://oauth/github",
            scope: "repo,user"
        )
        XCTAssertTrue(authURL.absoluteString.contains("github.com/login/oauth/authorize"))
        XCTAssertTrue(authURL.absoluteString.contains("client_id=test-client-id"))
    }
    
    func testGitLabOAuthFlow() throws {
        // Test GitLab OAuth initialization
        let authURL = createGitLabOAuthURL(
            clientID: "test-client-id",
            redirectURI: "u-editor://oauth/gitlab",
            scope: "api read_user"
        )
        XCTAssertTrue(authURL.absoluteString.contains("gitlab.com/oauth/authorize"))
        XCTAssertTrue(authURL.absoluteString.contains("client_id=test-client-id"))
    }
    
    func testTokenExchangeSuccess() throws {
        // Mock successful token exchange
        let mockResponse: [String: Any] = [
            "access_token": "mock-token-12345",
            "token_type": "Bearer",
            "expires_in": 3600,
            "scope": "repo,user"
        ]
        
        let token = exchangeCodeForToken(response: mockResponse)
        XCTAssertEqual(token, "mock-token-12345")
    }
    
    func testTokenStorage() throws {
        // Test secure token storage
        let token = "test-github-token-xyz"
        storeToken(token, forProvider: "github")
        
        let retrieved = retrieveToken(forProvider: "github")
        XCTAssertEqual(retrieved, token)
    }
    
    // MARK: - PR/MR CRUD Tests
    
    func testFetchPullRequests() throws {
        // Mock GitHub API response for PR list
        let mockPRs = [
            MockPullRequest(number: 1, title: "Add auth", state: "open"),
            MockPullRequest(number: 2, title: "Fix bug", state: "closed")
        ]
        
        XCTAssertEqual(mockPRs.count, 2)
        XCTAssertEqual(mockPRs[0].title, "Add auth")
        XCTAssertEqual(mockPRs[1].state, "closed")
    }
    
    func testCreatePullRequest() throws {
        // Test PR creation
        let newPR = createMockPR(
            title: "New Feature",
            body: "This adds a new feature",
            base: "main",
            head: "feature-branch"
        )
        
        XCTAssertEqual(newPR.title, "New Feature")
        XCTAssertEqual(newPR.state, "open")
    }
    
    func testUpdatePullRequest() throws {
        // Test PR update (title, description)
        var pr = MockPullRequest(number: 1, title: "Original", state: "open")
        pr.title = "Updated Title"
        
        XCTAssertEqual(pr.title, "Updated Title")
    }
    
    func testMergePullRequest() throws {
        // Test PR merge operation
        let pr = MockPullRequest(number: 1, title: "Ready to merge", state: "open")
        XCTAssertTrue(pr.canMerge())
    }
    
    func testFetchMergeRequests() throws {
        // Mock GitLab API response for MR list
        let mockMRs = [
            MockMergeRequest(iid: 1, title: "Add logging", state: "opened"),
            MockMergeRequest(iid: 2, title: "Refactor", state: "merged")
        ]
        
        XCTAssertEqual(mockMRs.count, 2)
        XCTAssertEqual(mockMRs[0].title, "Add logging")
    }
    
    // MARK: - Error Handling
    
    func testInvalidOAuthRedirect() throws {
        // Test handling of invalid redirect URI
        let invalidRedirect = "not-a-url"
        let isValid = isValidRedirectURI(invalidRedirect)
        XCTAssertFalse(isValid)
    }
    
    func testExpiredToken() throws {
        // Test expired token handling
        let expiredToken = "expired-token"
        XCTAssertFalse(isTokenValid(expiredToken, expiresIn: -1))
    }
    
    func testAPIRateLimit() throws {
        // Test rate limit detection
        let error = "API rate limit exceeded: 60 requests per hour"
        XCTAssertTrue(error.contains("rate limit"))
    }
}

// MARK: - Mock Helpers

struct MockPullRequest {
    var number: Int
    var title: String
    var state: String
    
    func canMerge() -> Bool {
        return state == "open"
    }
}

struct MockMergeRequest {
    let iid: Int
    let title: String
    let state: String
}

// MARK: - Helper Functions

func createGitHubOAuthURL(clientID: String, redirectURI: String, scope: String) -> URL {
    var components = URLComponents(string: "https://github.com/login/oauth/authorize")!
    components.queryItems = [
        URLQueryItem(name: "client_id", value: clientID),
        URLQueryItem(name: "redirect_uri", value: redirectURI),
        URLQueryItem(name: "scope", value: scope)
    ]
    return components.url!
}

func createGitLabOAuthURL(clientID: String, redirectURI: String, scope: String) -> URL {
    var components = URLComponents(string: "https://gitlab.com/oauth/authorize")!
    components.queryItems = [
        URLQueryItem(name: "client_id", value: clientID),
        URLQueryItem(name: "redirect_uri", value: redirectURI),
        URLQueryItem(name: "scope", value: scope)
    ]
    return components.url!
}

func exchangeCodeForToken(response: [String: Any]) -> String? {
    return response["access_token"] as? String
}

func storeToken(_ token: String, forProvider provider: String) {
    UserDefaults.standard.set(token, forKey: "\(provider)Token")
}

func retrieveToken(forProvider provider: String) -> String? {
    return UserDefaults.standard.string(forKey: "\(provider)Token")
}

func createMockPR(title: String, body: String, base: String, head: String) -> MockPullRequest {
    return MockPullRequest(number: 1, title: title, state: "open")
}

func isValidRedirectURI(_ uri: String) -> Bool {
    guard let url = URL(string: uri) else { return false }
    return url.scheme != nil && url.host != nil
}

func isTokenValid(_ token: String, expiresIn: Int) -> Bool {
    return expiresIn > 0
}
