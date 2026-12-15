import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Runs the help and package-list commands of `ReplHelp` off the main thread for the Help and Packages panes.
@MainActor
final class ReplInfoModel: ObservableObject {
    @Published private(set) var helpText = ""
    @Published private(set) var packages: [ReplPackage] = []
    @Published private(set) var isLoading = false
    /// An error or hint (tool missing, nothing found), shown instead of the content.
    @Published private(set) var message: String?
    private var task: Task<Void, Never>?

    func lookup(languageId: String, topic: String, interpreter: PythonInterpreter?, projectRoot: String) {
        helpText = ""
        guard let command = ReplHelp.helpCommand(languageId: languageId, topic: topic, interpreter: interpreter) else {
            message = "Enter a name such as os.path or data.frame."
            return
        }
        run(command, languageId: languageId, projectRoot: projectRoot) { [self] text in
            let cleaned = ReplHelp.cleanHelpText(text)
            if cleaned.isEmpty { message = "No help found for “\(topic)”." } else { helpText = cleaned }
        }
    }

    func loadPackages(languageId: String, interpreter: PythonInterpreter?, projectRoot: String) {
        packages = []
        guard let command = ReplHelp.packagesCommand(languageId: languageId, interpreter: interpreter) else {
            message = "No package list for this language."
            return
        }
        run(command, languageId: languageId, projectRoot: projectRoot) { [self] text in
            packages = ReplHelp.parsePackages(text)
            if packages.isEmpty { message = "No packages found." }
        }
    }

    func clear() {
        task?.cancel()
        helpText = ""
        packages = []
        message = nil
        isLoading = false
    }

    private func run(_ command: ReplToolCommand, languageId: String, projectRoot: String,
                     onSuccess: @escaping @MainActor (String) -> Void) {
        task?.cancel()
        message = nil
        isLoading = true
        let root = projectRoot.isEmpty ? nil : projectRoot
        task = Task { [self] in
            let result = await Task.detached {
                ToolRunner.run(executable: command.executable, arguments: command.arguments, workingDirectory: root, timeout: 60)
            }.value
            guard !Task.isCancelled else { return }
            isLoading = false
            if result.launchError != nil || result.exitCode == 127 {
                message = ToolProbe.installHint(tool: command.tool, install: LanguagePackStore.shared.pack(id: languageId)?.lsp?.install)
            } else if result.timedOut {
                message = "Timed out after 60 seconds."
            } else if result.exitCode != 0 && result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                message = detail.isEmpty ? "The command failed." : String(detail.prefix(600))
            } else {
                onSuccess(result.stdout)
            }
        }
    }
}

/// Environment pane ▸ Help: documentation of a name in the language of the REPL, or its web page.
struct ReplHelpView: View {
    @ObservedObject var model: ReplInfoModel
    let languageId: String
    let interpreter: PythonInterpreter?
    let projectRoot: String
    @State private var topic = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                TextField("Look Up", text: $topic)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(lookup)
                    .accessibilityLabel("Help topic")
                Button("Look Up", action: lookup)
                    .disabled(topic.isEmpty)
                Button("Open Documentation") {
                    if let url = ReplHelp.docsURL(languageId: languageId, topic: topic) { NSWorkspace.shared.open(url) }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, HIGMetrics.tightSpacing)
            Divider()
            if model.isLoading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = model.message {
                ContentUnavailableView("No Help", systemImage: "questionmark.circle", description: Text(message))
            } else if model.helpText.isEmpty {
                ContentUnavailableView("Help", systemImage: "questionmark.circle",
                                       description: Text("Look up a function or module, or open the online documentation."))
            } else {
                ScrollView {
                    Text(model.helpText)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(HIGMetrics.controlSpacing)
                }
            }
        }
        .onChange(of: languageId) { _, _ in model.clear() }
    }

    private func lookup() {
        guard !topic.isEmpty else { return }
        model.lookup(languageId: languageId, topic: topic, interpreter: interpreter, projectRoot: projectRoot)
    }
}

/// Environment pane ▸ Packages: what `pip list`, `installed.packages()`, `Pkg.dependencies()` or `pkg list` report.
struct ReplPackagesView: View {
    @ObservedObject var model: ReplInfoModel
    let languageId: String
    let interpreter: PythonInterpreter?
    let projectRoot: String
    @State private var filter = ""

    private var shown: [ReplPackage] {
        filter.isEmpty ? model.packages : model.packages.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: HIGMetrics.controlSpacing) {
                TextField("Filter", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Filter packages")
                Text("\(model.packages.count) packages")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                IconButton("Refresh Packages", systemImage: "arrow.clockwise", action: reload)
            }
            .controlSize(.small)
            .padding(.horizontal, HIGMetrics.controlSpacing)
            .padding(.vertical, HIGMetrics.tightSpacing)
            Divider()
            if model.isLoading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = model.message {
                ContentUnavailableView("No Packages", systemImage: "shippingbox", description: Text(message))
            } else {
                Table(shown) {
                    TableColumn("Package", value: \.name)
                    TableColumn("Version", value: \.version)
                }
            }
        }
        .onAppear { if model.packages.isEmpty && model.message == nil { reload() } }
        .onChange(of: languageId) { _, _ in
            model.clear()
            reload()
        }
    }

    private func reload() {
        model.loadPackages(languageId: languageId, interpreter: interpreter, projectRoot: projectRoot)
    }
}
#endif
