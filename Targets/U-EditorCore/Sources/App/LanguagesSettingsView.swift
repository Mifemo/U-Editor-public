import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Settings › Languages: the external tools the language packs use (language server, formatter, linter, debugger,
/// run and build commands) and whether each is installed, with the install command to copy when it is not. The
/// search is the same one the editor uses (the login shell's PATH plus the usual install folders).
struct LanguagesSettingsTab: View {
    @AppStorage(SettingsKey.packLint) private var packLint = true
    @AppStorage(SettingsKey.missingToolPrompt) private var missingToolPrompt = true

    @State private var rows: [ToolchainRow] = []
    @State private var isChecking = false
    @State private var query = ""
    @State private var onlyMissing = false

    private var shown: [ToolchainRow] {
        ToolchainFilter.apply(rows, query: query, onlyMissing: onlyMissing)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Tooling") {
                    Toggle("Check files with the language’s linter", isOn: $packLint)
                    Toggle("Offer to install missing tools when a file opens", isOn: $missingToolPrompt)
                    LabeledContent("Dismissed offers") {
                        Button("Ask Again") { MissingToolsPromptStore.reset() }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 170)

            filterBar
            toolTable
        }
        .task { await check(fresh: false) }
    }

    // MARK: Filter bar

    private var filterBar: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            TextField("Filter Languages and Tools", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
            Toggle("Only Missing", isOn: $onlyMissing)
            Spacer(minLength: HIGMetrics.controlSpacing)
            if isChecking {
                ProgressView().controlSize(.small)
            } else {
                Text(ToolchainFilter.summary(rows))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Check Again") { Task { await check(fresh: true) } }
                .disabled(isChecking)
        }
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, HIGMetrics.controlSpacing)
    }

    // MARK: Table

    private var toolTable: some View {
        Table(shown) {
            TableColumn("Language") { row in
                Text(row.packName)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Role") { row in
                Text(row.role.title).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120)
            TableColumn("Tool") { row in
                Text(row.foundName ?? row.tool).font(.body.monospaced())
            }
            .width(min: 90, ideal: 150)
            TableColumn("Status") { row in
                ToolStatusLabel(row: row)
            }
            .width(min: 80, ideal: 90)
            TableColumn("Install") { row in
                InstallButton(row: row)
            }
            .width(min: 140, ideal: 170)
        }
        .overlay {
            if rows.isEmpty && isChecking {
                ProgressView("Checking Tools…")
            } else if shown.isEmpty && !rows.isEmpty {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView("Nothing Missing", systemImage: "checkmark.circle",
                                           description: Text("Every tool the language packs use is installed."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .frame(minHeight: 220)
    }

    // MARK: Checking

    @MainActor
    private func check(fresh: Bool) async {
        isChecking = true
        let probe = await ToolchainEnvironment.probe(fresh: fresh)
        let found = await Task.detached(priority: .userInitiated) {
            ToolchainDoctor(probe: probe).rows()
        }.value
        rows = found
        isChecking = false
    }
}

/// Installed / Missing with a symbol, so the state doesn't depend on color.
private struct ToolStatusLabel: View {
    let row: ToolchainRow

    var body: some View {
        if row.isInstalled {
            Label("Installed", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help(row.path ?? "")
        } else {
            Label("Missing", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

/// "Copy Install Command" for a missing tool whose pack gives a command, "Copy Install Instructions" for one that
/// only describes where to get it. Installed tools have nothing to copy.
private struct InstallButton: View {
    let row: ToolchainRow

    var body: some View {
        if !row.isInstalled, let advice = row.install {
            Button(advice.isCommand ? "Copy Install Command" : "Copy Install Instructions") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(advice.text, forType: .string)
            }
            .controlSize(.small)
            .help(advice.text)
            .accessibilityLabel(Text(advice.isCommand ? "Copy install command for \(row.tool)"
                                                      : "Copy install instructions for \(row.tool)"))
        }
    }
}
#endif
