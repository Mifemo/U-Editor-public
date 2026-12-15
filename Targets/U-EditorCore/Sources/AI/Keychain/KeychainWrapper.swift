import Foundation
import Security

// MARK: - Keychain Error Enum

/// Comprehensive error enum for Keychain operations
public enum KeychainError: LocalizedError, Equatable {
    case unableToStoreToken
    case unableToRetrieveToken
    case unableToDeleteToken
    case unableToConvertData
    case unexpectedStatus(OSStatus)
    case invalidService
    case keychainUnavailable
    case itemNotFound
    case insufficientPermissions
    case corruptedData
    
    public var errorDescription: String? {
        switch self {
        case .unableToStoreToken:
            return "Unable to store token in Keychain"
        case .unableToRetrieveToken:
            return "Unable to retrieve token from Keychain"
        case .unableToDeleteToken:
            return "Unable to delete token from Keychain"
        case .unableToConvertData:
            return "Unable to convert data between String and Data formats"
        case .unexpectedStatus(let status):
            return "Keychain operation failed with status: \(status)"
        case .invalidService:
            return "Invalid or empty service identifier"
        case .keychainUnavailable:
            return "Keychain is not available on this device"
        case .itemNotFound:
            return "Token not found in Keychain"
        case .insufficientPermissions:
            return "Insufficient permissions to access Keychain"
        case .corruptedData:
            return "Retrieved data is corrupted or invalid"
        }
    }
    
    public var recoverySuggestion: String? {
        switch self {
        case .unableToStoreToken:
            return "Ensure the device is unlocked and Keychain access is available"
        case .unableToRetrieveToken:
            return "Verify the token exists and try again"
        case .unableToDeleteToken:
            return "The token may have already been deleted"
        case .unableToConvertData:
            return "Check token format and encoding"
        case .unexpectedStatus:
            return "Check system Keychain availability and permissions"
        case .invalidService:
            return "Provide a valid, non-empty service identifier"
        case .keychainUnavailable:
            return "This feature is not available on the current device"
        case .itemNotFound:
            return "Create a new token or use a different service identifier"
        case .insufficientPermissions:
            return "Grant Keychain access permissions in system settings"
        case .corruptedData:
            return "Delete the corrupted token and store a new one"
        }
    }
}

// MARK: - Keychain Service Identifiers

/// Keychain service names, one per AI provider (`com.u-editor.ai.<provider>`).
public enum KeychainServiceIdentifier: String, CaseIterable {
    case claude = "com.u-editor.ai.claude"
    case gemini = "com.u-editor.ai.gemini"
    case openai = "com.u-editor.ai.openai"
    case copilot = "com.u-editor.ai.copilot"
    case ollama = "com.u-editor.ai.ollama"
    
    public var value: String {
        self.rawValue
    }
}

// MARK: - KeychainWrapper

/// Thread-safe wrapper for secure Keychain token storage on macOS and iOS
public final class KeychainWrapper {
    // MARK: - Singleton
    
    public static let shared = KeychainWrapper()
    
    // MARK: - Private Properties
    
    private let queue = DispatchQueue(
        label: "com.u-editor.keychain.queue",
        qos: .userInteractive,
        attributes: .concurrent
    )
    
    // MARK: - Initialization
    
    private init() {}
    
    // MARK: - Public Methods
    
    /// Stores a token securely in the Keychain
    /// - Parameters:
    ///   - token: The token string to store
    ///   - service: The service identifier (use KeychainServiceIdentifier values)
    /// - Throws: KeychainError describing any failures
    public func storeToken(_ token: String, service: String) throws {
        try queue.sync(flags: .barrier) {
            try self._storeToken(token, service: service)
        }
    }
    
    /// Retrieves a token from the Keychain
    /// - Parameter service: The service identifier (use KeychainServiceIdentifier values)
    /// - Returns: The token string if found, nil if not found
    /// - Throws: KeychainError for any errors other than item not found
    public func retrieveToken(service: String) throws -> String? {
        return try queue.sync {
            try self._retrieveToken(service: service)
        }
    }
    
    /// Deletes a token from the Keychain
    /// - Parameter service: The service identifier (use KeychainServiceIdentifier values)
    /// - Throws: KeychainError describing any failures
    public func deleteToken(service: String) throws {
        try queue.sync(flags: .barrier) {
            try self._deleteToken(service: service)
        }
    }
    
    /// Checks if a token exists in the Keychain
    /// - Parameter service: The service identifier
    /// - Returns: true if token exists, false otherwise
    public func tokenExists(service: String) -> Bool {
        do {
            let token = try retrieveToken(service: service)
            return token != nil
        } catch {
            return false
        }
    }
    
    /// Updates a token (deletes old one and stores new one)
    /// - Parameters:
    ///   - token: The new token string
    ///   - service: The service identifier
    /// - Throws: KeychainError describing any failures
    public func updateToken(_ token: String, service: String) throws {
        try queue.sync(flags: .barrier) {
            // Attempt to delete existing token (ignore errors)
            try? self._deleteToken(service: service)
            // Store new token
            try self._storeToken(token, service: service)
        }
    }
    
    // MARK: - Private Methods
    
    /// Validates service identifier
    private func validateService(_ service: String) throws {
        guard !service.isEmpty else {
            throw KeychainError.invalidService
        }
    }
    
    /// Internal store implementation
    private func _storeToken(_ token: String, service: String) throws {
        try validateService(service)
        
        guard let tokenData = token.data(using: .utf8) else {
            throw KeychainError.unableToConvertData
        }
        
        // Create query dictionary
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token",
            kSecValueData as String: tokenData,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        
        // Delete existing item first (if any)
        SecItemDelete(query as CFDictionary)
        
        // Add new item
        let status = SecItemAdd(query as CFDictionary, nil)
        
        guard status == errSecSuccess else {
            if status == errSecDuplicateItem {
                // Item already exists, try to update
                let updateQuery: [String: Any] = [
                    kSecValueData as String: tokenData
                ]
                let updateStatus = SecItemUpdate(query as CFDictionary, updateQuery as CFDictionary)
                guard updateStatus == errSecSuccess else {
                    throw KeychainError.unexpectedStatus(updateStatus)
                }
                return
            }
            throw KeychainError.unexpectedStatus(status)
        }
    }
    
    /// Internal retrieve implementation
    private func _retrieveToken(service: String) throws -> String? {
        try validateService(service)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                throw KeychainError.corruptedData
            }
            guard let token = String(data: data, encoding: .utf8) else {
                throw KeychainError.unableToConvertData
            }
            return token
            
        case errSecItemNotFound:
            return nil
            
        case errSecUserCanceled:
            throw KeychainError.insufficientPermissions
            
        case errSecAuthFailed:
            throw KeychainError.insufficientPermissions
            
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }
    
    /// Internal delete implementation
    private func _deleteToken(service: String) throws {
        try validateService(service)
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "token"
        ]
        
        let status = SecItemDelete(query as CFDictionary)
        
        switch status {
        case errSecSuccess:
            break
            
        case errSecItemNotFound:
            // Item already deleted or never existed
            break
            
        default:
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

// MARK: - Convenience Extensions

/// Convenience overloads that take a `KeychainServiceIdentifier`.
extension KeychainWrapper {
    /// Stores a token for Claude service
    public func storeClaudeToken(_ token: String) throws {
        try storeToken(token, service: KeychainServiceIdentifier.claude.value)
    }
    
    /// Retrieves Claude token
    public func retrieveClaudeToken() throws -> String? {
        try retrieveToken(service: KeychainServiceIdentifier.claude.value)
    }
    
    /// Deletes Claude token
    public func deleteClaudeToken() throws {
        try deleteToken(service: KeychainServiceIdentifier.claude.value)
    }
    
    /// Stores a token for Gemini service
    public func storeGeminiToken(_ token: String) throws {
        try storeToken(token, service: KeychainServiceIdentifier.gemini.value)
    }
    
    /// Retrieves Gemini token
    public func retrieveGeminiToken() throws -> String? {
        try retrieveToken(service: KeychainServiceIdentifier.gemini.value)
    }
    
    /// Deletes Gemini token
    public func deleteGeminiToken() throws {
        try deleteToken(service: KeychainServiceIdentifier.gemini.value)
    }
    
    /// Stores a token for OpenAI service
    public func storeOpenAIToken(_ token: String) throws {
        try storeToken(token, service: KeychainServiceIdentifier.openai.value)
    }
    
    /// Retrieves OpenAI token
    public func retrieveOpenAIToken() throws -> String? {
        try retrieveToken(service: KeychainServiceIdentifier.openai.value)
    }
    
    /// Deletes OpenAI token
    public func deleteOpenAIToken() throws {
        try deleteToken(service: KeychainServiceIdentifier.openai.value)
    }
    
    /// Stores a token for Copilot service
    public func storeCopilotToken(_ token: String) throws {
        try storeToken(token, service: KeychainServiceIdentifier.copilot.value)
    }
    
    /// Retrieves Copilot token
    public func retrieveCopilotToken() throws -> String? {
        try retrieveToken(service: KeychainServiceIdentifier.copilot.value)
    }
    
    /// Deletes Copilot token
    public func deleteCopilotToken() throws {
        try deleteToken(service: KeychainServiceIdentifier.copilot.value)
    }
    
    /// Stores a token for Ollama service
    public func storeOllamaToken(_ token: String) throws {
        try storeToken(token, service: KeychainServiceIdentifier.ollama.value)
    }
    
    /// Retrieves Ollama token
    public func retrieveOllamaToken() throws -> String? {
        try retrieveToken(service: KeychainServiceIdentifier.ollama.value)
    }
    
    /// Deletes Ollama token
    public func deleteOllamaToken() throws {
        try deleteToken(service: KeychainServiceIdentifier.ollama.value)
    }
}
