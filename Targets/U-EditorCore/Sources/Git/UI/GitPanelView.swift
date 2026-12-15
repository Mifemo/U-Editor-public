import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Live Git status panel for the active project. Reads via
/// `ProcessGitBackend` (which shells out to `/usr/bin/git`) and lets
/// the user stage/unstage, commit, and view recent history.
@MainActor
final class GitPanelViewModel: ObservableObject {
    @Published var isRepository = false
    @Published var currentBranch: String = ""
    @Published var staged: [StagingFile] = []
    @Published var unstaged: [StagingFile] = []
    @Published var recentCommits: [Commit] = []
    /// The history with its branch graph (`git log --graph --all`).
    @Published var graphRows: [GitGraph.Row] = []
    @Published var lastError: String?
    @Published var isWorking = false
    @Published var commitMessage: String = ""
    @Published var isGeneratingMessage = false
    @Published var activeDiff: FileDiff?
    @Published var isLoadingDiff = false
    @Published var branches: [Branch] = []
    /// The last finished remote/stash operation ("Pushed to origin", …).
    @Published var statusMessage: String?

    /// The repository's top-level folder (the project folder may be a subfolder of it): git reports paths relative
    /// to the root, so every command runs there.
    private(set) var repositoryPath: String
    private let backend: GitServiceProtocol

    init(repositoryPath: String) {
        self.repositoryPath = repositoryPath
        self.backend = (try? GitServiceFactory.createGitService()) ?? ProcessGitBackend()
    }

    /// Reloads branch, staged and unstaged files and the 10 latest commits in parallel.
    func refresh() async {
        guard !repositoryPath.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let repo = try await backend.isRepository(at: repositoryPath)
            isRepository = repo
            guard repo else { return }
            if let root = try? await git(["rev-parse", "--show-toplevel"]).trimmingCharacters(in: .whitespacesAndNewlines),
               !root.isEmpty, root != repositoryPath {
                repositoryPath = root
            }
            async let branch = backend.getCurrentBranch(repositoryPath: repositoryPath)
            async let stagedFiles = backend.getStagedFiles(repositoryPath: repositoryPath)
            async let unstagedFiles = backend.getUnstagedFiles(repositoryPath: repositoryPath)
            async let history = backend.getCommitHistory(repositoryPath: repositoryPath, page: 0, pageSize: 10)
            self.currentBranch = (try? await branch) ?? ""
            self.staged = (try? await stagedFiles) ?? []
            self.unstaged = (try? await unstagedFiles) ?? []
            self.recentCommits = (try? await history) ?? []
            self.graphRows = GitGraph.parse((try? await git(GitGraph.arguments)) ?? "")
            self.branches = (try? await backend.listBranches(repositoryPath: repositoryPath, includeRemote: false)) ?? []
            self.lastError = nil
        } catch {
            self.lastError = error.localizedDescription
        }
    }

    /// Stages one file, then refreshes.
    func stage(_ file: StagingFile) async {
        await runMutation { try await self.backend.stageFile(repositoryPath: self.repositoryPath, filePath: file.path) }
    }

    /// Unstages one file, then refreshes.
    func unstage(_ file: StagingFile) async {
        await runMutation { try await self.backend.unstageFile(repositoryPath: self.repositoryPath, filePath: file.path) }
    }

    /// Stages everything, then refreshes.
    func stageAll() async {
        await runMutation { try await self.backend.stageAll(repositoryPath: self.repositoryPath) }
    }

    /// Commits the staged changes with the trimmed message; the message field is cleared only if the commit succeeded.
    func commit() async {
        let msg = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !msg.isEmpty else { return }
        await runMutation {
            _ = try await self.backend.commit(repositoryPath: self.repositoryPath, message: msg, description: nil)
        }
        if lastError == nil {
            commitMessage = ""
        }
    }

    /// Writes a commit message for the staged changes with the AI (on-device Apple Intelligence when available).
    func generateCommitMessage() async {
        isGeneratingMessage = true
        defer { isGeneratingMessage = false }
        do {
            let diff = try await git(["diff", "--cached", "--no-color"])
            guard !diff.isEmpty else { return }
            let stat = try await git(["diff", "--cached", "--stat", "--no-color"])
            commitMessage = try await AIActions.commitMessage(diff: diff, stat: stat)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Loads the staged or unstaged diff and selects the entry for `file` (falling back to the first file).
    func loadDiff(for file: StagingFile, staged: Bool) async {
        isLoadingDiff = true
        defer { isLoadingDiff = false }
        do {
            let diffs: [FileDiff]
            if staged {
                diffs = try await backend.getDiffStagedChanges(repositoryPath: repositoryPath)
            } else {
                diffs = try await backend.getDiffUnstagedChanges(repositoryPath: repositoryPath)
            }
            activeDiff = diffs.first { $0.filePath == file.path } ?? diffs.first
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Branches, remotes, stash

    func switchBranch(_ name: String) async {
        await runMutation { try await self.backend.switchBranch(repositoryPath: self.repositoryPath, branchName: name) }
    }

    func createBranch(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        await runMutation {
            try await self.backend.createBranch(repositoryPath: self.repositoryPath, branchName: trimmed, fromBranch: nil)
            try await self.backend.switchBranch(repositoryPath: self.repositoryPath, branchName: trimmed)
        }
    }

    func initializeRepository() async {
        await runMutation { try await self.backend.initializeRepository(at: self.repositoryPath) }
    }

    /// The remote to talk to: "origin" if it exists, else the first remote.
    private func defaultRemote() async throws -> String {
        let remotes = try await backend.listRemotes(repositoryPath: repositoryPath)
        if remotes.contains(where: { $0.name == "origin" }) { return "origin" }
        guard let first = remotes.first else { throw GitPanelError.noRemote }
        return first.name
    }

    func fetch() async {
        await runMutation {
            let remote = try await self.defaultRemote()
            try await self.backend.fetch(repositoryPath: self.repositoryPath, remoteName: remote, branch: nil)
            await self.report("Fetched from \(remote)")
        }
    }

    func pull() async {
        await runMutation {
            let remote = try await self.defaultRemote()
            try await self.backend.pull(repositoryPath: self.repositoryPath, remoteName: remote, branch: nil)
            await self.report("Pulled from \(remote)")
        }
    }

    /// Pushes the current branch to its upstream; the first push of a branch sets the upstream (origin).
    func push() async {
        await runMutation {
            let branch = try await self.backend.getCurrentBranch(repositoryPath: self.repositoryPath)
            if let upstream = try? await self.git(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"])
                .trimmingCharacters(in: .whitespacesAndNewlines), !upstream.isEmpty {
                _ = try await self.git(["push"])
                await self.report("Pushed \(branch) to \(upstream)")
            } else {
                let remote = try await self.defaultRemote()
                _ = try await self.git(["push", "--set-upstream", remote, branch])
                await self.report("Pushed \(branch) to \(remote)")
            }
        }
    }

    func stash() async {
        await runMutation {
            _ = try await self.git(["stash", "push", "--include-untracked"])
            await self.report("Changes stashed")
        }
    }

    func popStash() async {
        await runMutation {
            _ = try await self.git(["stash", "pop"])
            await self.report("Stash applied")
        }
    }

    /// Throws away the working-tree changes of `file` (untracked files are deleted).
    func discard(_ file: StagingFile) async {
        await runMutation {
            if file.status == .untracked {
                let url = URL(fileURLWithPath: self.repositoryPath).appendingPathComponent(file.path)
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            } else {
                _ = try await self.git(["checkout", "--", file.path])
            }
        }
    }

    private func report(_ message: String) {
        statusMessage = message
    }

    private func git(_ arguments: [String]) async throws -> String {
        try await ProcessGitBackend().runGitCommand(args: arguments, workingDirectory: repositoryPath).stdout
    }

    private func runMutation(_ op: @escaping () async throws -> Void) async {
        isWorking = true
        statusMessage = nil
        do {
            try await op()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        isWorking = false
        await refresh()
    }
}

enum GitPanelError: LocalizedError {
    case noRemote
    var errorDescription: String? { "This repository has no remote. Add one with: git remote add origin <url>" }
}

/// The git panel: branch bar, then the change lists and commit box, or the pull/merge requests of the remote.
struct GitPanelView: View {
    @Environment(\.dynamicColors) var colors
    @StateObject private var viewModel: GitPanelViewModel
    @StateObject private var pullRequests: PullRequestsViewModel
    @AppStorage("git.panelSection") private var section = Section.changes

    enum Section: String, CaseIterable, Identifiable {
        case changes = "Changes", pullRequests = "Pull Requests"
        var id: String { rawValue }
    }

    init(repositoryPath: String) {
        _viewModel = StateObject(wrappedValue: GitPanelViewModel(repositoryPath: repositoryPath))
        _pullRequests = StateObject(wrappedValue: PullRequestsViewModel(repositoryPath: repositoryPath))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if viewModel.repositoryPath.isEmpty {
                ContentUnavailableView("No Folder Open", systemImage: "folder",
                                       description: Text("Open a folder to see its Git status."))
            } else if !viewModel.isRepository {
                ContentUnavailableView {
                    Label("Not a Git Repository", systemImage: "arrow.triangle.branch")
                } description: {
                    Text("Create a repository to track changes in this folder.")
                } actions: {
                    Button("Initialize Repository") { Task { await viewModel.initializeRepository() } }
                }
            } else {
                Picker("Git", selection: $section) {
                    ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .padding(.horizontal, HIGMetrics.barPadding)
                .padding(.vertical, 6)
                if section == .changes {
                    content
                } else {
                    PullRequestsPanelView(model: pullRequests)
                }
            }
        }
        .background(colors.backgroundColor)
        .task {
            pullRequests.onCheckout = { [weak viewModel] in await viewModel?.refresh() }
            await viewModel.refresh()
        }
        .sheet(item: Binding(
            get: { viewModel.activeDiff },
            set: { viewModel.activeDiff = $0 }
        )) { diff in
            VStack(spacing: 0) {
                HStack {
                    Text("Changes in “\((diff.filePath as NSString).lastPathComponent)”").font(.headline)
                    Spacer()
                    Button("Done") { viewModel.activeDiff = nil }
                        .keyboardShortcut(.cancelAction)
                }
                .padding(HIGMetrics.barPadding)
                Divider()
                SideBySideDiffView(fileDiff: diff)
            }
            .frame(minWidth: 720, minHeight: 480)
        }
    }

    private var header: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Image(systemName: "arrow.triangle.branch")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if viewModel.currentBranch.isEmpty {
                Text("Git").fontWeight(.semibold)
            } else {
                Menu {
                    // The current branch has a checkmark (HIG Menus: toggled items show their state).
                    ForEach(viewModel.branches) { branch in
                        Toggle(branch.name, isOn: Binding(
                            get: { branch.isCurrentBranch },
                            set: { _ in Task { await viewModel.switchBranch(branch.name) } }
                        ))
                    }
                    Divider()
                    Button("New Branch…") { promptNewBranch() }
                } label: {
                    Text(viewModel.currentBranch)
                        .fontWeight(.semibold)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .disabled(viewModel.isWorking)
                .help("Switch or create a branch")
                .accessibilityLabel("Branch \(viewModel.currentBranch)")
            }
            if viewModel.isWorking {
                ProgressView().controlSize(.small)
            } else if let message = viewModel.statusMessage {
                Text(message).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if viewModel.isRepository {
                ControlGroup {
                    gitButton("arrow.down.circle", "Fetch") { await viewModel.fetch() }
                    gitButton("arrow.down.to.line", "Pull") { await viewModel.pull() }
                    gitButton("arrow.up.to.line", "Push") { await viewModel.push() }
                }
                .fixedSize()
                Menu {
                    Button("Stash Changes") { Task { await viewModel.stash() } }
                    Button("Apply Last Stash") { Task { await viewModel.popStash() } }
                } label: {
                    Label("Stash", systemImage: "tray.and.arrow.down")
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
                .fixedSize()
                .disabled(viewModel.isWorking)
                .help("Stash")
            }
            IconButton("Refresh", systemImage: "arrow.clockwise") { Task { await viewModel.refresh() } }
        }
        .font(.callout)
        .controlSize(.small)
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func gitButton(_ symbol: String, _ title: String, action: @escaping () async -> Void) -> some View {
        IconButton(title, systemImage: symbol) { Task { await action() } }
            .disabled(viewModel.isWorking)
    }

    private func promptNewBranch() {
        let alert = NSAlert()
        alert.messageText = "New Branch"
        alert.informativeText = "Creates the branch from the current commit and switches to it."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "feature/name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue
        Task { await viewModel.createBranch(name) }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let err = viewModel.lastError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }

                fileSection(title: "Staged Changes",
                            files: viewModel.staged,
                            staged: true,
                            actionLabel: "Unstage",
                            actionIcon: "minus.circle") { file in
                    Task { await viewModel.unstage(file) }
                }

                fileSection(title: "Changes",
                            files: viewModel.unstaged,
                            staged: false,
                            actionLabel: "Stage",
                            actionIcon: "plus.circle") { file in
                    Task { await viewModel.stage(file) }
                }

                if !viewModel.unstaged.isEmpty {
                    Button("Stage All") {
                        Task { await viewModel.stageAll() }
                    }
                    .buttonStyle(.borderless)
                }

                commitSection
                historySection
            }
            .padding(HIGMetrics.barPadding)
        }
    }

    @ViewBuilder
    private func fileSection(title: String,
                             files: [StagingFile],
                             staged: Bool,
                             actionLabel: String,
                             actionIcon: String,
                             action: @escaping (StagingFile) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Text("\(files.count)").font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if files.isEmpty {
                Text("No files").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(files) { file in
                    HStack(spacing: 6) {
                        // Clicking the file shows its diff.
                        Button {
                            Task { await viewModel.loadDiff(for: file, staged: staged) }
                        } label: {
                            HStack(spacing: 6) {
                                Text(file.status.rawValue)
                                    .font(.caption.monospaced().weight(.semibold))
                                    .foregroundStyle(colorForStatus(file.status))
                                    .frame(width: 18, alignment: .leading)
                                    .accessibilityLabel(statusName(file.status))
                                Text(file.path)
                                    .font(.callout.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Show Changes")
                        IconButton(actionLabel, systemImage: actionIcon) { action(file) }
                    }
                    .contextMenu {
                        Button("Show Diff") { Task { await viewModel.loadDiff(for: file, staged: staged) } }
                        Button(actionLabel) { action(file) }
                        if !staged {
                            Divider()
                            Button("Discard Changes…") { confirmDiscard(file) }
                        }
                    }
                }
            }
        }
    }

    private var commitSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Commit").font(.headline).accessibilityAddTraits(.isHeader)
            TextField("Commit Message", text: $viewModel.commitMessage, prompt: Text("Commit message"), axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
            HStack(spacing: HIGMetrics.controlSpacing) {
                Button {
                    Task { await viewModel.commit() }
                } label: {
                    Label("Commit", systemImage: "checkmark.circle")
                }
                .disabled(viewModel.staged.isEmpty || viewModel.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button {
                    Task { await viewModel.generateCommitMessage() }
                } label: {
                    Label("Generate Message", systemImage: "sparkles")
                }
                .help("Write a commit message for the staged changes with AI")
                .disabled(viewModel.staged.isEmpty || viewModel.isGeneratingMessage)
                if viewModel.isGeneratingMessage {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Generating commit message")
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("History").font(.headline).accessibilityAddTraits(.isHeader)
            if !viewModel.graphRows.isEmpty {
                graphHistory
            } else {
                commitList
            }
        }
    }

    /// The history with the branch graph drawn in text, as `git log --graph` shows it.
    private var graphHistory: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(viewModel.graphRows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.graph)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    if let sha = row.sha {
                        Text(sha)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tint)
                        Text(row.summary)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: HIGMetrics.controlSpacing)
                        Text("\(row.author) · \(row.date)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var commitList: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(viewModel.recentCommits) { commit in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(commit.shortSha)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tint)
                        Text(commit.summary)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Text(commit.author.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func confirmDiscard(_ file: StagingFile) {
        let message = file.status == .untracked
            ? "The new file is moved to the Trash."
            : "Your changes to this file are lost. This can’t be undone."
        Alerts.confirmDestructive("Discard changes to “\((file.path as NSString).lastPathComponent)”?",
                                  message: message, actionTitle: "Discard Changes") { confirmed in
            if confirmed { Task { await viewModel.discard(file) } }
        }
    }

    private func statusName(_ status: StagingFile.Status) -> String {
        switch status {
        case .added: return "Added"
        case .modified: return "Modified"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .copied: return "Copied"
        case .unmerged: return "Conflict"
        case .untracked: return "Untracked"
        case .unknown: return "Unknown"
        }
    }

    private func colorForStatus(_ status: StagingFile.Status) -> Color {
        switch status {
        case .added: return colors.successColor
        case .modified: return colors.warningColor
        case .deleted: return colors.errorColor
        case .renamed, .copied: return colors.infoColor
        case .unmerged: return colors.errorColor
        case .untracked, .unknown: return .secondary
        }
    }
}
