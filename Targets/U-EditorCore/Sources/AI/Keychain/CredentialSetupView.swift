import SwiftUI
import os.log

#if os(iOS)
import UIKit
#else
import AppKit
#endif

// MARK: - Main CredentialSetupView

/// API keys of the AI providers, stored in the Keychain (Settings › AI › Manage API Keys…, and the chat).
///
/// HIG: a grouped form with a provider picker, a secure field, one prominent action, a destructive delete that asks
/// first, and status shown with a symbol and text. There is no "Test Connection" button: an earlier version only
/// waited half a second and then claimed success, which the HIG's honesty rules (and people) don't accept.
struct CredentialSetupView: View {
    @State private var selectedProvider: AIProvider = .claude
    @State private var apiKey = ""
    @State private var showKey = false
    @State private var isConfigured: [AIProvider: Bool] = [:]
    @State private var isSaving = false
    @State private var confirmDelete = false
    @State private var confirmDeleteAll = false
    @State private var errorMessage: String?
    @State private var savedProvider: AIProvider?

    private let credentialManager = CredentialManager.shared
    private let logger = Logger(subsystem: "com.u-editor.ui.credentials", category: "CredentialSetupView")

    private var configured: Bool { isConfigured[selectedProvider] ?? false }

    var body: some View {
        Form {
            Section {
                Picker("Provider", selection: $selectedProvider) {
                    // Apple Intelligence needs no key, so it is not listed here.
                    ForEach(AIProvider.allCases.filter { $0 != .apple }, id: \.self) { provider in
                        Label(provider.displayName, systemImage: Self.symbol(for: provider)).tag(provider)
                    }
                }
                LabeledContent("Status") {
                    Label(configured ? "Key Saved in Keychain" : "No Key",
                          systemImage: configured ? "checkmark.circle.fill" : "circle.dashed")
                        .foregroundStyle(configured ? AnyShapeStyle(Color.green) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                }
            } footer: {
                Text(Self.description(for: selectedProvider))
            }

            Section(configured ? "Replace Key" : "Add Key") {
                HStack {
                    Group {
                        if showKey {
                            TextField("API Key", text: $apiKey, prompt: Text(Self.placeholder(for: selectedProvider)))
                        } else {
                            SecureField("API Key", text: $apiKey, prompt: Text(Self.placeholder(for: selectedProvider)))
                        }
                    }
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    IconToggle(showKey ? "Hide Key" : "Show Key", systemImage: showKey ? "eye.slash" : "eye", isOn: $showKey)
                }
                HStack {
                    Button(isSaving ? "Saving…" : "Save Key", action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                        .keyboardShortcut(.defaultAction)
                    if isSaving { ProgressView().controlSize(.small) }
                    if savedProvider == selectedProvider {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    if let url = Self.helpURL(for: selectedProvider) {
                        Link("Get an API Key…", destination: url)
                    }
                }
            }

            Section {
                Button("Delete Key…", role: .destructive) { confirmDelete = true }
                    .disabled(!configured)
                Button("Delete All Keys…", role: .destructive) { confirmDeleteAll = true }
                    .disabled(!isConfigured.values.contains(true))
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: loadConfigurationStatus)
        .onChange(of: selectedProvider) {
            apiKey = ""
            showKey = false
            savedProvider = nil
        }
        .confirmationDialog("Delete the \(selectedProvider.displayName) API key?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { Task { await deleteCredential(for: selectedProvider) } }
        } message: {
            Text("The key is removed from your Keychain. AI features that use \(selectedProvider.displayName) stop working until you add a key again.")
        }
        .confirmationDialog("Delete all API keys?", isPresented: $confirmDeleteAll) {
            Button("Delete All", role: .destructive, action: resetAllCredentials)
        } message: {
            Text("Every AI provider key is removed from your Keychain.")
        }
        .alert("Couldn’t Update the Keychain", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Private Methods

    private func loadConfigurationStatus() {
        Task {
            for provider in AIProvider.allCases {
                isConfigured[provider] = await credentialManager.isConfigured(provider)
            }
        }
    }

    private func save() {
        let key = apiKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        let provider = selectedProvider
        isSaving = true
        Task {
            do {
                try await credentialManager.setAPIKey(key, provider: provider)
                apiKey = ""
                savedProvider = provider
                loadConfigurationStatus()
                logger.debug("Saved credentials for provider: \(provider.rawValue)")
            } catch {
                errorMessage = "The \(provider.displayName) key couldn’t be saved: \(error.localizedDescription)"
                logger.error("Failed to save configuration: \(error.localizedDescription)")
            }
            isSaving = false
        }
    }

    private func deleteCredential(for provider: AIProvider) async {
        do {
            try await credentialManager.deleteAPIKey(provider)
            apiKey = ""
            savedProvider = nil
            loadConfigurationStatus()
        } catch {
            errorMessage = "The \(provider.displayName) key couldn’t be deleted: \(error.localizedDescription)"
            logger.error("Failed to delete credential for \(provider.rawValue): \(error.localizedDescription)")
        }
    }

    private func resetAllCredentials() {
        Task {
            do {
                try await credentialManager.clearAllCredentials()
                apiKey = ""
                savedProvider = nil
                loadConfigurationStatus()
            } catch {
                errorMessage = "The keys couldn’t be deleted: \(error.localizedDescription)"
                logger.error("Failed to reset all credentials: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Provider details

    /// SF Symbols only (no brand marks, which are not SF Symbols).
    static func symbol(for provider: AIProvider) -> String {
        switch provider {
        case .claude: return "sparkle"
        case .gemini: return "sparkles"
        case .openai: return "bolt"
        case .copilot: return "chevron.left.forwardslash.chevron.right"
        case .ollama: return "server.rack"
        case .apple: return "apple.intelligence"
        }
    }

    static func description(for provider: AIProvider) -> String {
        switch provider {
        case .claude: return "Claude models by Anthropic."
        case .gemini: return "Gemini models by Google."
        case .openai: return "GPT models by OpenAI."
        case .copilot: return "GitHub Copilot."
        case .ollama: return "Models that run on this Mac with Ollama; no key is needed for a local server."
        case .apple: return AppleIntelligence.unavailableReason ?? "Apple's on-device model. No key needed; nothing leaves this Mac."
        }
    }

    static func placeholder(for provider: AIProvider) -> String {
        switch provider {
        case .claude: return "sk-ant-…"
        case .gemini: return "AIza…"
        case .openai: return "sk-…"
        case .copilot: return "ghp_…"
        case .ollama: return "Optional"
        case .apple: return "No key needed"
        }
    }

    static func helpURL(for provider: AIProvider) -> URL? {
        switch provider {
        case .claude: return URL(string: "https://console.anthropic.com/")
        case .gemini: return URL(string: "https://ai.google.dev/")
        case .openai: return URL(string: "https://platform.openai.com/api-keys")
        case .copilot: return URL(string: "https://github.com/settings/tokens")
        case .ollama: return URL(string: "https://ollama.com/")
        case .apple: return nil
        }
    }
}

/// `CredentialSetupView` as a sheet with a title and a Done button.
struct CredentialSetupSheet: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("API Keys")
                .font(.headline)
                .padding(.top, HIGMetrics.groupSpacing)
            CredentialSetupView()
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(HIGMetrics.groupSpacing)
        }
        .frame(width: 480, height: 480)
    }
}
