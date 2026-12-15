import SwiftUI
#if os(macOS)
import AppKit

/// Runs test commands for the Test Explorer and keeps what it found.
@MainActor
final class TestExplorerModel: ObservableObject {
    @Published private(set) var framework: TestFramework?
    @Published private(set) var tests: [TestItem] = []
    @Published private(set) var status: [String: TestStatus] = [:]
    @Published private(set) var isBusy = false
    @Published private(set) var output = ""
    @Published private(set) var message: String?
    private var process: Process?
    private(set) var root = ""

    func load(root: String) {
        guard root != self.root else { return }
        self.root = root
        framework = TestFramework.detect(in: root)
        tests = []
        status = [:]
        output = ""
        message = nil
        if framework != nil { discover() }
    }

    func discover() {
        guard let framework else { return }
        run(framework.listCommand) { [weak self] text, _ in
            guard let self else { return }
            tests = framework.parseList(text)
            message = tests.isEmpty ? "No tests found. The output may explain why." : nil
        }
    }

    func runAll() {
        guard let framework else { return }
        status = [:]
        run(framework.runAllCommand) { [weak self] text, exitCode in
            guard let self else { return }
            status = framework.parseResults(text)
            message = exitCode == 0 ? nil : "The test run failed (exit code \(exitCode))."
        }
    }

    func run(_ test: TestItem) {
        guard let framework else { return }
        status[test.id] = nil
        run(framework.runCommand(for: test)) { [weak self] text, exitCode in
            guard let self else { return }
            let results = framework.parseResults(text)
            status[test.id] = results[test.id] ?? (exitCode == 0 ? .passed : .failed)
        }
    }

    func stop() {
        process?.terminate()
    }

    private func run(_ command: String, completion: @escaping @MainActor (String, Int32) -> Void) {
        guard !isBusy else { return }
        isBusy = true
        output = "$ \(command)\n"
        let root = self.root
        Task {
            let environment = await ShellEnvironment.resolved()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-lc", command]
            process.currentDirectoryURL = URL(fileURLWithPath: root)
            if let environment { process.environment = environment }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            self.process = process
            let result: (String, Int32) = await Task.detached {
                do {
                    try process.run()
                } catch {
                    return (error.localizedDescription, -1)
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                return (String(decoding: data, as: UTF8.self), process.terminationStatus)
            }.value
            self.process = nil
            output += result.0
            isBusy = false
            completion(result.0, result.1)
        }
    }

    var summary: String {
        let values = Array(status.values)
        let passed = values.filter { $0 == .passed }.count
        let failed = values.filter { $0 == .failed }.count
        if values.isEmpty { return tests.count == 1 ? "1 test" : "\(tests.count) tests" }
        return "\(passed) passed, \(failed) failed"
    }
}

/// Sidebar ▸ Tests: the project's tests (SwiftPM, pytest, Cargo, Go) with Run All, Run per test and pass/fail icons.
struct TestExplorerView: View {
    let root: String
    @ObservedObject var model: TestExplorerModel
    @State private var showOutput = false

    private struct Group: Identifiable {
        let name: String
        let tests: [TestItem]
        var id: String { name }
    }

    private var groups: [Group] {
        var order: [String] = []
        var byGroup: [String: [TestItem]] = [:]
        for test in model.tests {
            if byGroup[test.group] == nil { order.append(test.group) }
            byGroup[test.group, default: []].append(test)
        }
        return order.map { Group(name: $0, tests: byGroup[$0] ?? []) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let framework = model.framework {
                HStack(spacing: HIGMetrics.tightSpacing) {
                    Text(framework.rawValue).font(.headline)
                    Spacer()
                    if model.isBusy {
                        ProgressView().controlSize(.small)
                        IconButton("Stop", systemImage: "stop.fill") { model.stop() }
                    } else {
                        IconButton("Find Tests", systemImage: "arrow.clockwise") { model.discover() }
                        IconButton("Run All Tests", systemImage: "play.fill") { model.runAll() }
                    }
                }
                .padding(.horizontal, HIGMetrics.controlSpacing)
                .padding(.vertical, 4)
                Divider()
                List {
                    ForEach(groups) { group in
                        Section(group.name) {
                            ForEach(group.tests) { test in
                                row(test)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .overlay {
                    if model.tests.isEmpty && !model.isBusy {
                        ContentUnavailableView("No Tests", systemImage: "checkmark.diamond",
                                               description: Text(model.message ?? "Click Find Tests."))
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(model.summary).monospacedDigit()
                        Spacer()
                        Toggle("Output", isOn: $showOutput).toggleStyle(.button).controlSize(.small)
                    }
                    if let message = model.message, !model.tests.isEmpty {
                        Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if showOutput {
                        ScrollView {
                            Text(model.output)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 160)
                    }
                }
                .font(.callout)
                .padding(HIGMetrics.controlSpacing)
            } else {
                ContentUnavailableView("No Test Setup Found", systemImage: "checkmark.diamond",
                                       description: Text("Swift packages, pytest, Cargo and Go modules are supported."))
            }
        }
        .onAppear { model.load(root: root) }
        .onChange(of: root) { model.load(root: $0) }
    }

    private func row(_ test: TestItem) -> some View {
        HStack(spacing: 6) {
            statusIcon(model.status[test.id])
            Text(test.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .help(test.id)
        .contextMenu {
            Button("Run “\(test.name)”") { model.run(test) }
                .disabled(model.isBusy)
        }
        .onTapGesture(count: 2) { if !model.isBusy { model.run(test) } }
    }

    /// Symbol and color, so the result doesn't depend on color alone.
    @ViewBuilder
    private func statusIcon(_ status: TestStatus?) -> some View {
        switch status {
        case .passed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Passed")
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red).accessibilityLabel("Failed")
        case .skipped:
            Image(systemName: "minus.circle").foregroundStyle(.secondary).accessibilityLabel("Skipped")
        case nil:
            Image(systemName: "circle").foregroundStyle(.tertiary).accessibilityLabel("Not run")
        }
    }
}
#endif
