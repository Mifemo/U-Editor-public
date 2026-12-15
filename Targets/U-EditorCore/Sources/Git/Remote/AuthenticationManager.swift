import Foundation

#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Manages OAuth authentication and token storage for Git providers.
/// Uses Keychain on macOS/iOS for secure token storage.
public actor AuthenticationManager: Sendable {
    
    // MARK: - Properties
    
    private let keychainQueue: DispatchQueue = DispatchQueue(label: "com.ureditor.git.keychain", attributes: .concurrent)
    
    /// Supported git hosts with their OAuth and API base URLs.
    public enum Provider: String, CaseIterable, Sendable {
        case gitHub = "github"
        case gitLab = "gitlab"
        case gitea = "gitea"
        
        var oauthBaseURL: String {
            switch self {
            case .gitHub:
                return "https://github.com/login/oauth"
            case .gitLab:
                return "https://gitlab.com/oauth"
            case .gitea:
                return "https://gitea.io/login/oauth/authorize"
            }
        }
        
        var apiBaseURL: String {
            switch self {
            case .gitHub:
                return "https://api.github.com"
            case .gitLab:
                return "https://gitlab.com/api/v4"
            case .gitea:
                return "https://gitea.io/api/v1"
            }
        }
    }
    
    /// An OAuth token with refresh token, expiry and scopes.
    public struct TokenInfo: Codable, Sendable {
        public let accessToken: String
        public let refreshToken: String?
        public let expiresAt: Date?
        public let scopes: [String]
        public let tokenType: String
        
        public var isExpired: Bool {
            guard let expiresAt = expiresAt else { return false }
            return expiresAt < Date()
        }
    }
    
    // MARK: - Public Methods
    
    /// Save a token securely to Keychain.
    public func saveToken(_ token: String, provider: Provider) async throws {
        try await withCheckedThrowingContinuation { continuation in
            keychainQueue.async(flags: .barrier) {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: "com.ureditor.git",
                    kSecAttrAccount as String: provider.rawValue,
                ]
                
                // Delete existing token first
                SecItemDelete(query as CFDictionary)
                
                // Add new token
                var addQuery = query
                addQuery[kSecValueData as String] = token.data(using: .utf8)
                addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                
                let status = SecItemAdd(addQuery as CFDictionary, nil)
                
                if status == errSecSuccess {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: AuthenticationError.keychainError(status))
                }
            }
        }
    }
    
    /// Retrieve a token from Keychain.
    public func getToken(provider: Provider) async throws -> String? {
        return try await withCheckedThrowingContinuation { continuation in
            keychainQueue.async {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: "com.ureditor.git",
                    kSecAttrAccount as String: provider.rawValue,
                    kSecReturnData as String: true,
                ]
                
                var result: AnyObject?
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                
                if status == errSecSuccess, let data = result as? Data {
                    if let token = String(data: data, encoding: .utf8) {
                        continuation.resume(returning: token)
                    } else {
                        continuation.resume(throwing: AuthenticationError.invalidTokenFormat)
                    }
                } else if status == errSecItemNotFound {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(throwing: AuthenticationError.keychainError(status))
                }
            }
        }
    }
    
    /// Delete a token from Keychain.
    public func deleteToken(provider: Provider) async throws {
        return try await withCheckedThrowingContinuation { continuation in
            keychainQueue.async(flags: .barrier) {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: "com.ureditor.git",
                    kSecAttrAccount as String: provider.rawValue,
                ]
                
                let status = SecItemDelete(query as CFDictionary)
                
                if status == errSecSuccess || status == errSecItemNotFound {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: AuthenticationError.keychainError(status))
                }
            }
        }
    }
    
    /// Generate an OAuth authorization URL for the given provider.
    public func generateOAuthURL(
        provider: Provider,
        clientId: String,
        redirectURI: String,
        scopes: [String],
        state: String
    ) -> URL? {
        var components = URLComponents(string: provider.oauthBaseURL)
        
        switch provider {
        case .gitHub:
            // `oauthBaseURL` already ends in `/login/oauth`; assigning `path` would replace it.
            components?.path += "/authorize"
            components?.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "scope", value: scopes.joined(separator: ",")),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "allow_signup", value: "true"),
            ]
            
        case .gitLab:
            components?.path += "/authorize"
            components?.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "response_type", value: "code"),
            ]
            
        case .gitea:
            // `oauthBaseURL` is already the full authorize endpoint.
            components?.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "scope", value: scopes.joined(separator: ",")),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "response_type", value: "code"),
            ]
        }
        
        return components?.url
    }
    
    /// Exchange an OAuth authorization code for an access token.
    /// This is typically done by your backend, but for testing we provide the URL format.
    public func getTokenExchangeURL(
        provider: Provider,
        clientId: String,
        clientSecret: String,
        code: String,
        redirectURI: String
    ) -> URLRequest? {
        guard var url = URL(string: provider.apiBaseURL) else { return nil }
        
        var request: URLRequest?
        
        switch provider {
        case .gitHub:
            url = URL(string: "https://github.com/login/oauth/access_token")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            
            let body: [String: Any] = [
                "client_id": clientId,
                "client_secret": clientSecret,
                "code": code,
                "redirect_uri": redirectURI,
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request = req
            
        case .gitLab:
            url = URL(string: "https://gitlab.com/oauth/token")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            
            // Build the form body with URLComponents so secrets/URIs containing `&`, `=`, `+` or `/` are
            // percent-encoded correctly.
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "grant_type", value: "authorization_code"),
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "client_secret", value: clientSecret),
                URLQueryItem(name: "code", value: code),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
            ]
            let encoded = (form.percentEncodedQuery ?? "")
                .replacingOccurrences(of: "+", with: "%2B")
            req.httpBody = encoded.data(using: .utf8)
            request = req
            
        case .gitea:
            url = URL(string: "https://gitea.io/login/oauth/access_token")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            
            let body: [String: Any] = [
                "grant_type": "authorization_code",
                "client_id": clientId,
                "client_secret": clientSecret,
                "code": code,
                "redirect_uri": redirectURI,
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            request = req
        }
        
        return request
    }
    
    /// Check if a provider is authenticated.
    public func isAuthenticated(provider: Provider) async throws -> Bool {
        return try await getToken(provider: provider) != nil
    }
    
    /// Get all authenticated providers.
    public func getAuthenticatedProviders() async throws -> [Provider] {
        var authenticated: [Provider] = []
        
        for provider in Provider.allCases {
            if try await isAuthenticated(provider: provider) {
                authenticated.append(provider)
            }
        }
        
        return authenticated
    }
}

// MARK: - Error Handling

/// Errors during authentication (Keychain status, invalid token, OAuth error, network, cancelled).
public enum AuthenticationError: LocalizedError, Sendable {
    case keychainError(OSStatus)
    case invalidTokenFormat
    case oauth2Error(String, String?)
    case networkError(Error)
    case cancelled
    
    public var errorDescription: String? {
        switch self {
        case .keychainError(let status):
            return "Keychain error: \(status)"
        case .invalidTokenFormat:
            return "Token is in invalid format"
        case .oauth2Error(let error, let description):
            return "OAuth error: \(error)" + (description.map { " - \($0)" } ?? "")
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .cancelled:
            return "Authentication cancelled by user"
        }
    }
}

// MARK: - OAuth State Management

/// Helper to generate and verify OAuth state tokens.
public struct OAuthStateManager: Sendable {
    /// Generate a random state token for CSRF protection.
    public static func generateState() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        // base64url: standard base64 contains `+`, `/` and `=`, and a `+` in a query string is read back as a
        // space, which would make the returned `state` fail verification.
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    
    /// Verify that the state token matches (CSRF protection).
    public static func verifyState(_ state: String, against stored: String) -> Bool {
        return state == stored
    }
}
