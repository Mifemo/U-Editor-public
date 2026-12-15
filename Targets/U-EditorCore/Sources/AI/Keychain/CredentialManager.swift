import Foundation
import os.log

// MARK: - Credential Error Enum

/// User-friendly error enum for credential management operations
public enum CredentialError: LocalizedError, Sendable {
    /// The provided API key is empty
    case keyEmpty
    /// The API key for the provider was not found
    case keyNotFound
    /// Failed to store the API key
    case storageError(String)
    /// Failed to retrieve the API key
    case retrievalError(String)
    /// Failed to delete the API key
    case deletionError(String)
    /// Keychain is unavailable or inaccessible
    case keychainUnavailable
    /// The AI provider is invalid or unsupported
    case invalidProvider
    
    /// User-facing error description
    public var errorDescription: String? {
        switch self {
        case .keyEmpty:
            return "API key cannot be empty"
        case .keyNotFound:
            return "API key not found"
        case .storageError(let reason):
            return "Failed to store API key: \(reason)"
        case .retrievalError(let reason):
            return "Failed to retrieve API key: \(reason)"
        case .deletionError(let reason):
            return "Failed to delete API key: \(reason)"
        case .keychainUnavailable:
            return "Keychain is unavailable"
        case .invalidProvider:
            return "Invalid AI provider"
        }
    }
    
    /// Recovery suggestion for the user
    public var recoverySuggestion: String? {
        switch self {
        case .keyEmpty:
            return "Please provide a non-empty API key"
        case .keyNotFound:
            return "Configure your API key in Preferences"
        case .storageError:
            return "Ensure the device is unlocked and try again"
        case .retrievalError:
            return "Try again or check Keychain access permissions"
        case .deletionError:
            return "The key may have already been deleted"
        case .keychainUnavailable:
            return "This feature is not available. Please try again later"
        case .invalidProvider:
            return "Use a valid AI provider"
        }
    }
}

// MARK: - Credential Manager Actor

/// Thread-safe manager for AI provider credentials
/// 
/// CredentialManager is an actor that provides a user-friendly high-level API for storing,
/// retrieving, and managing API keys for different AI providers. It abstracts the complexity
/// of Keychain operations and provides consistent error handling across the application.
/// 
/// **Usage:**
/// ```swift
/// // Store a Claude API key
/// try await CredentialManager.shared.setAPIKey("sk-...", provider: .claude)
/// 
/// // Retrieve the key
/// let key = try await CredentialManager.shared.getAPIKey(.claude)
/// 
/// // Check if configured
/// let isConfigured = await CredentialManager.shared.isConfigured(.claude)
/// 
/// // Delete the key
/// try await CredentialManager.shared.deleteAPIKey(.claude)
/// 
/// // Use convenience methods
/// try await CredentialManager.shared.setClaudeKey("sk-...")
/// let key = try await CredentialManager.shared.getClaudeKey()
/// ```
public actor CredentialManager: Sendable {
    /// Shared singleton instance
    public static let shared = CredentialManager()
    
    // MARK: - Private Properties
    
    private let logger = Logger(subsystem: "com.u-editor.core.credentials", category: "CredentialManager")
    private let keychain = KeychainWrapper.shared
    
    // MARK: - Initialization
    
    private init() {
        logger.debug("CredentialManager initialized")
    }
    
    // MARK: - Core Public Methods
    
    /// Sets an API key for the specified provider
    /// 
    /// - Parameters:
    ///   - key: The API key to store (will be trimmed)
    ///   - provider: The AI provider
    /// - Throws: CredentialError if validation fails or storage fails
    /// 
    /// - Important: The key is trimmed of leading and trailing whitespace
    public func setAPIKey(_ key: String, provider: AIProvider) async throws {
        logger.debug("Setting credentials for provider: \(provider.rawValue)")
        
        // Validate input
        let trimmedKey = key.trimmingCharacters(in: .whitespaces)
        guard !trimmedKey.isEmpty else {
            logger.error("API key is empty for provider: \(provider.rawValue)")
            throw CredentialError.keyEmpty
        }
        
        // Convert provider to service identifier
        guard let service = serviceIdentifier(for: provider) else {
            logger.error("Invalid provider: \(provider.rawValue)")
            throw CredentialError.invalidProvider
        }
        
        // Store in Keychain
        do {
            try keychain.storeToken(trimmedKey, service: service)
            logger.debug("Successfully stored credentials for provider: \(provider.rawValue)")
        } catch let keychainError as KeychainError {
            logger.error("Failed to store credentials for provider \(provider.rawValue): \(keychainError.localizedDescription)")
            throw translateKeychainError(keychainError, operation: "storage")
        } catch {
            logger.error("Unexpected error storing credentials: \(error.localizedDescription)")
            throw CredentialError.storageError(error.localizedDescription)
        }
    }
    
    /// Retrieves an API key for the specified provider
    /// 
    /// - Parameter provider: The AI provider
    /// - Returns: The API key if found, nil if not found
    /// - Throws: CredentialError if retrieval fails (but not for missing keys)
    /// 
    /// - Note: Returns nil if key is not found (not an error condition)
    public func getAPIKey(_ provider: AIProvider) async throws -> String? {
        logger.debug("Retrieving credentials for provider: \(provider.rawValue)")
        
        guard let service = serviceIdentifier(for: provider) else {
            logger.error("Invalid provider: \(provider.rawValue)")
            throw CredentialError.invalidProvider
        }
        
        do {
            let key = try keychain.retrieveToken(service: service)
            if key != nil {
                logger.debug("Successfully retrieved credentials for provider: \(provider.rawValue)")
            } else {
                logger.debug("No credentials found for provider: \(provider.rawValue)")
            }
            return key
        } catch let keychainError as KeychainError {
            logger.error("Failed to retrieve credentials for provider \(provider.rawValue): \(keychainError.localizedDescription)")
            throw translateKeychainError(keychainError, operation: "retrieval")
        } catch {
            logger.error("Unexpected error retrieving credentials: \(error.localizedDescription)")
            throw CredentialError.retrievalError(error.localizedDescription)
        }
    }
    
    /// Deletes an API key for the specified provider
    /// 
    /// - Parameter provider: The AI provider
    /// - Throws: CredentialError if deletion fails
    /// 
    /// - Note: Safe to call even if the key doesn't exist
    public func deleteAPIKey(_ provider: AIProvider) async throws {
        logger.debug("Deleting credentials for provider: \(provider.rawValue)")
        
        guard let service = serviceIdentifier(for: provider) else {
            logger.error("Invalid provider: \(provider.rawValue)")
            throw CredentialError.invalidProvider
        }
        
        do {
            try keychain.deleteToken(service: service)
            logger.debug("Successfully deleted credentials for provider: \(provider.rawValue)")
        } catch let keychainError as KeychainError {
            logger.error("Failed to delete credentials for provider \(provider.rawValue): \(keychainError.localizedDescription)")
            throw translateKeychainError(keychainError, operation: "deletion")
        } catch {
            logger.error("Unexpected error deleting credentials: \(error.localizedDescription)")
            throw CredentialError.deletionError(error.localizedDescription)
        }
    }
    
    /// Checks if an API key is configured for the specified provider
    /// 
    /// - Parameter provider: The AI provider
    /// - Returns: true if a key exists, false otherwise
    /// 
    /// - Note: This method does not throw; it silently returns false on error
    public func isConfigured(_ provider: AIProvider) async -> Bool {
        logger.debug("Checking if configured for provider: \(provider.rawValue)")
        
        guard let service = serviceIdentifier(for: provider) else {
            logger.error("Invalid provider: \(provider.rawValue)")
            return false
        }
        
        let exists = keychain.tokenExists(service: service)
        logger.debug("Provider \(provider.rawValue) configured: \(exists)")
        return exists
    }
    
    /// Deletes all API keys for all configured providers
    /// 
    /// - Throws: CredentialError if any deletion fails
    /// 
    /// - Note: Attempts to delete all keys even if some fail
    public func clearAllCredentials() async throws {
        logger.debug("Clearing all credentials")
        
        var errors: [CredentialError] = []
        
        for provider in AIProvider.allCases {
            do {
                try await deleteAPIKey(provider)
            } catch let error as CredentialError {
                logger.error("Failed to clear credentials for provider \(provider.rawValue): \(error.localizedDescription)")
                errors.append(error)
            }
        }
        
        if !errors.isEmpty {
            logger.error("Failed to clear all credentials. Errors: \(errors.count)")
            throw errors.first ?? CredentialError.deletionError("Unknown error clearing credentials")
        }
        
        logger.debug("Successfully cleared all credentials")
    }
    
    // MARK: - Claude Convenience Methods
    
    /// Sets Claude API key
    public func setClaudeKey(_ key: String) async throws {
        try await setAPIKey(key, provider: .claude)
    }
    
    /// Retrieves Claude API key
    public func getClaudeKey() async throws -> String? {
        try await getAPIKey(.claude)
    }
    
    /// Deletes Claude API key
    public func deleteClaudeKey() async throws {
        try await deleteAPIKey(.claude)
    }
    
    /// Checks if Claude is configured
    public func isClaudeConfigured() async -> Bool {
        await isConfigured(.claude)
    }
    
    // MARK: - Gemini Convenience Methods
    
    /// Sets Gemini API key
    public func setGeminiKey(_ key: String) async throws {
        try await setAPIKey(key, provider: .gemini)
    }
    
    /// Retrieves Gemini API key
    public func getGeminiKey() async throws -> String? {
        try await getAPIKey(.gemini)
    }
    
    /// Deletes Gemini API key
    public func deleteGeminiKey() async throws {
        try await deleteAPIKey(.gemini)
    }
    
    /// Checks if Gemini is configured
    public func isGeminiConfigured() async -> Bool {
        await isConfigured(.gemini)
    }
    
    // MARK: - OpenAI Convenience Methods
    
    /// Sets OpenAI API key
    public func setOpenAIKey(_ key: String) async throws {
        try await setAPIKey(key, provider: .openai)
    }
    
    /// Retrieves OpenAI API key
    public func getOpenAIKey() async throws -> String? {
        try await getAPIKey(.openai)
    }
    
    /// Deletes OpenAI API key
    public func deleteOpenAIKey() async throws {
        try await deleteAPIKey(.openai)
    }
    
    /// Checks if OpenAI is configured
    public func isOpenAIConfigured() async -> Bool {
        await isConfigured(.openai)
    }
    
    // MARK: - GitHub Copilot Convenience Methods
    
    /// Sets GitHub Copilot API key
    public func setCopilotKey(_ key: String) async throws {
        try await setAPIKey(key, provider: .copilot)
    }
    
    /// Retrieves GitHub Copilot API key
    public func getCopilotKey() async throws -> String? {
        try await getAPIKey(.copilot)
    }
    
    /// Deletes GitHub Copilot API key
    public func deleteCopilotKey() async throws {
        try await deleteAPIKey(.copilot)
    }
    
    /// Checks if GitHub Copilot is configured
    public func isCopilotConfigured() async -> Bool {
        await isConfigured(.copilot)
    }
    
    // MARK: - Ollama Convenience Methods
    
    /// Sets Ollama API key
    public func setOllamaKey(_ key: String) async throws {
        try await setAPIKey(key, provider: .ollama)
    }
    
    /// Retrieves Ollama API key
    public func getOllamaKey() async throws -> String? {
        try await getAPIKey(.ollama)
    }
    
    /// Deletes Ollama API key
    public func deleteOllamaKey() async throws {
        try await deleteAPIKey(.ollama)
    }
    
    /// Checks if Ollama is configured
    public func isOllamaConfigured() async -> Bool {
        await isConfigured(.ollama)
    }
    
    // MARK: - Private Helper Methods
    
    /// Maps AIProvider to KeychainServiceIdentifier
    private func serviceIdentifier(for provider: AIProvider) -> String? {
        switch provider {
        case .claude:
            return KeychainServiceIdentifier.claude.value
        case .gemini:
            return KeychainServiceIdentifier.gemini.value
        case .openai:
            return KeychainServiceIdentifier.openai.value
        case .copilot:
            return KeychainServiceIdentifier.copilot.value
        case .ollama:
            return KeychainServiceIdentifier.ollama.value
        case .apple:
            return nil
        }
    }
    
    /// Translates KeychainError to user-friendly CredentialError
    private func translateKeychainError(_ error: KeychainError, operation: String) -> CredentialError {
        switch error {
        case .itemNotFound:
            return .keyNotFound
        case .keychainUnavailable:
            return .keychainUnavailable
        case .unableToStoreToken:
            return .storageError("Unable to store in Keychain")
        case .unableToRetrieveToken:
            return .retrievalError("Unable to retrieve from Keychain")
        case .unableToDeleteToken:
            return .deletionError("Unable to delete from Keychain")
        case .unableToConvertData:
            return .storageError("Data encoding error")
        case .unexpectedStatus(let status):
            return .storageError("Keychain error (\(status))")
        case .invalidService:
            return .storageError("Invalid service identifier")
        case .insufficientPermissions:
            return .keychainUnavailable
        case .corruptedData:
            return .retrievalError("Corrupted data in Keychain")
        }
    }
}
