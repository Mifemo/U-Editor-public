import SwiftUI
#if os(macOS)
import AppKit

/// The panes of the Settings window. Views open it with `@Environment(\.openSettings)` after choosing a pane with
/// `SettingsWindow.select(_:)` (the window shows the last pane people used).
enum SettingsWindow {
    enum Pane: Int {
        case general, appearance, editor, preview, ai, console, accounts, languages
    }

    static let selectedTabKey = "settings.selectedTab"

    /// The pane the Settings window shows when it opens next.
    static func select(_ pane: Pane) {
        UserDefaults.standard.set(pane.rawValue, forKey: selectedTabKey)
    }
}

/// Settings › Accounts: personal access tokens for GitHub and GitLab (stored in the Keychain after the host confirmed
/// them), used by Git › Pull Requests.
struct AccountsSettingsTab: View {
    @AppStorage(PullRequestService.gitLabHostKey) private var gitLabHost = ""

    var body: some View {
        Form {
            AccountSection(kind: .gitHub, title: "GitHub",
                           help: "A classic token with the “repo” scope, or a fine-grained token with read access to pull requests.")
            Section("GitLab") {
                TextField("Server", text: $gitLabHost, prompt: Text("gitlab.com"))
                Text("Leave empty for gitlab.com; enter the host of a self-hosted GitLab (for example gitlab.example.org).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            AccountSection(kind: .gitLab, title: "GitLab account",
                           help: "A personal access token with the “read_api” scope.")
        }
        .formStyle(.grouped)
    }
}

/// One host: who is signed in, or a field for a token that is verified before it is saved.
private struct AccountSection: View {
    let kind: RemoteRepository.Kind
    let title: String
    let help: String

    @State private var token = ""
    @State private var login: String?
    @State private var isWorking = false
    @State private var error: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section(title) {
            if let login {
                HStack {
                    Label("Signed in as \(login)", systemImage: "checkmark.seal.fill")
                        .foregroundColor(.green)
                    Spacer()
                    Button("Sign Out", role: .destructive) { Task { await signOut() } }
                }
            } else {
                SecureField("Access token", text: $token)
                Text(help).font(.caption).foregroundColor(.secondary)
                HStack {
                    Button("Verify and Save") { Task { await save() } }
                        .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                    if let url = PullRequestService.tokenCreationURL(for: kind) {
                        Button("Create a Token…") { openURL(url) }
                    }
                    if isWorking { ProgressView().scaleEffect(0.5).frame(width: 14, height: 14) }
                }
            }
            if let error {
                Text(error).font(.caption).foregroundColor(.red)
            }
        }
        .task { await loadState() }
    }

    private func loadState() async {
        if await PullRequestService.token(for: kind) != nil {
            login = UserDefaults.standard.string(forKey: PullRequestService.loginKey(kind)) ?? "token saved"
        } else {
            login = nil
        }
    }

    private func save() async {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let name = try await PullRequestService.verify(token: trimmed, kind: kind)
            try await AuthenticationManager().saveToken(trimmed, provider: PullRequestService.authProvider(for: kind))
            UserDefaults.standard.set(name, forKey: PullRequestService.loginKey(kind))
            token = ""
            login = name
            error = nil
        } catch {
            self.error = "The token was not accepted: \(error.localizedDescription)"
        }
    }

    private func signOut() async {
        do {
            try await AuthenticationManager().deleteToken(provider: PullRequestService.authProvider(for: kind))
            UserDefaults.standard.removeObject(forKey: PullRequestService.loginKey(kind))
            login = nil
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
#endif
