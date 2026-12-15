import SwiftUI
#if os(macOS)
import AppKit

/// Loads the pull/merge requests of the project's remote for the Git panel.
@MainActor
final class PullRequestsViewModel: ObservableObject {
    @Published var repository: RemoteRepository?
    @Published var requests: [PullRequestSummary] = []
    @Published var filter: PullRequestService.Filter = .open
    @Published var isLoading = false
    @Published var error: String?
    @Published var needsSignIn = false
    @Published var message: String?
    @Published var selection: PullRequestSummary.ID?

    let repositoryPath: String
    /// Called after a checkout so the Git panel refreshes its branch and files.
    var onCheckout: (() async -> Void)?

    init(repositoryPath: String) {
        self.repositoryPath = repositoryPath
    }

    var selected: PullRequestSummary? { requests.first { $0.id == selection } }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        needsSignIn = false
        do {
            let repository = try await PullRequestService.repository(repositoryPath: repositoryPath)
            self.repository = repository
            requests = try await PullRequestService.list(repository, filter: filter)
            if selection.map({ id in !requests.contains { $0.id == id } }) ?? false { selection = nil }
            error = nil
        } catch PullRequestService.ServiceError.notSignedIn(let kind) {
            requests = []
            needsSignIn = true
            error = PullRequestService.ServiceError.notSignedIn(kind).errorDescription
        } catch {
            requests = []
            self.error = error.localizedDescription
        }
    }

    func checkout(_ request: PullRequestSummary) async {
        guard let repository else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let branch = try await PullRequestService.checkout(request, kind: repository.kind, repositoryPath: repositoryPath)
            message = "Checked out \(branch)"
            error = nil
            await onCheckout?()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Git panel › Pull Requests: the open (or closed, or all) pull requests of GitHub repositories and merge requests of
/// GitLab projects, with their description, Open in Browser and Check Out.
struct PullRequestsPanelView: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject var model: PullRequestsViewModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if model.needsSignIn {
                signInPrompt
            } else if let error = model.error, model.requests.isEmpty {
                Text(error)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(20)
            } else if model.requests.isEmpty {
                Text(model.isLoading ? "Loading…" : "No \(model.filter == .all ? "" : model.filter.rawValue.lowercased() + " ")requests")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    List(model.requests, selection: $model.selection) { request in
                        row(request).tag(request.id)
                    }
                    .frame(minWidth: 220)
                    detail.frame(minWidth: 220)
                }
            }
        }
        .task { await model.load() }
        .onChange(of: model.filter) { _ in Task { await model.load() } }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Picker("Show", selection: $model.filter) {
                ForEach(PullRequestService.Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
            if model.isLoading {
                ProgressView().controlSize(.small)
            } else if let message = model.message {
                Text(message).foregroundStyle(.secondary).lineLimit(1)
            } else if let repository = model.repository {
                Text(repository.path).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let url = model.repository?.webURL {
                Button {
                    openURL(url.appendingPathComponent(model.repository?.kind == .gitHub ? "pulls" : "-/merge_requests"))
                } label: {
                    Image(systemName: "safari")
                }
                .buttonStyle(.plain)
                .help("Open in Browser")
            }
            Button {
                Task { await model.load() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .disabled(model.isLoading)
            .help("Refresh")
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var signInPrompt: some View {
        VStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.questionmark").font(.title2).foregroundStyle(.secondary)
            Text(model.error ?? "Sign in to see pull requests.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Accounts Settings…") {
                SettingsWindow.select(.accounts)
                openSettings()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }

    private func row(_ request: PullRequestSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                stateBadge(request.state)
                Text("#\(request.number)").foregroundStyle(.secondary).monospacedDigit()
                Text(request.title).lineLimit(1)
            }
            Text("\(request.author) · \(request.sourceBranch) → \(request.targetBranch)\(relative(request.updatedAt))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Check Out") { Task { await model.checkout(request) } }
            if let url = request.url { Button("Open in Browser") { openURL(url) } }
            Button("Copy Link") { copy(request.url?.absoluteString ?? "") }
            Button("Copy Branch Name") { copy(request.sourceBranch) }
        }
    }

    @ViewBuilder private var detail: some View {
        if let request = model.selected {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(request.title).font(.headline).textSelection(.enabled)
                    Spacer()
                    stateBadge(request.state)
                }
                Text("#\(request.number) by \(request.author) · \(request.sourceBranch) → \(request.targetBranch)")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Check Out") { Task { await model.checkout(request) } }
                        .disabled(model.isLoading)
                    if let url = request.url {
                        Button("Open in Browser") { openURL(url) }
                    }
                }
                Divider()
                ScrollView {
                    Text(request.body.isEmpty ? "No description." : request.body)
                        .foregroundColor(request.body.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
        } else {
            ContentUnavailableView("No Request Selected", systemImage: "arrow.triangle.pull",
                                   description: Text("Select a pull or merge request to see its details."))
        }
    }

    private func stateBadge(_ state: PullRequestSummary.State) -> some View {
        let color: Color
        switch state {
        case .open: color = .green
        case .draft: color = .gray
        case .merged: color = .purple
        case .closed: color = .red
        }
        // Text with primary color on a tinted capsule: readable in every appearance, not color alone.
        return Text(state.rawValue.capitalized)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.6)))
    }

    private func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return " · " + formatter.localizedString(for: date, relativeTo: Date())
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
#endif
