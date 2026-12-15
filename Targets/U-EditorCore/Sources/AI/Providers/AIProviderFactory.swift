import Foundation

/// Creates and caches one `AIProviderProtocol` instance per `AIProvider` kind.
///
/// API keys are fetched from `CredentialManager` (Keychain) when a provider is first requested; a missing
/// key throws `AIProviderError.providerNotConfigured`. Copilot and Ollama need no key here.
/// Call `invalidateProvider(_:)` after the user changes a key, otherwise the cached instance keeps the old one.
actor AIProviderFactory: Sendable {
    private var providers: [AIProvider: AIProviderProtocol] = [:]
    private let credentialManager: CredentialManager

    init(credentialManager: CredentialManager) {
        self.credentialManager = credentialManager
    }

    /// Returns the cached provider for `type`, creating it on first use.
    func provider(for type: AIProvider) async throws -> AIProviderProtocol {
        if let cached = providers[type] {
            return cached
        }

        let provider = try await createProvider(for: type)
        providers[type] = provider
        return provider
    }

    func invalidateProvider(_ type: AIProvider) {
        providers.removeValue(forKey: type)
    }

    func invalidateAll() {
        providers.removeAll()
    }

    nonisolated func supportedProviders() -> [AIProvider] {
        AIProvider.allCases
    }

    private func createProvider(for type: AIProvider) async throws -> AIProviderProtocol {
        switch type {
        case .claude:
            guard let apiKey = try await credentialManager.getAPIKey(.claude) else {
                throw AIProviderError.providerNotConfigured
            }
            return ClaudeAIProvider(apiKey: apiKey)

        case .gemini:
            guard let apiKey = try await credentialManager.getAPIKey(.gemini) else {
                throw AIProviderError.providerNotConfigured
            }
            return GeminiAIProvider(apiKey: apiKey)

        case .openai:
            guard let apiKey = try await credentialManager.getAPIKey(.openai) else {
                throw AIProviderError.providerNotConfigured
            }
            return OpenAIAIProvider(apiKey: apiKey)

        case .copilot:
            return GitHubCopilotProvider()

        case .ollama:
            return OllamaAIProvider(baseURL: EditorSettings.ollamaURL)

        case .apple:
            guard AppleIntelligence.isAvailable else {
                throw AIProviderError.unsupported(AppleIntelligence.unavailableReason ?? "Apple Intelligence isn't available.")
            }
            return AppleIntelligenceProvider()
        }
    }
}
