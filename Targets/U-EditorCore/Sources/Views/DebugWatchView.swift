import SwiftUI
#if os(macOS)

/// Debug panel ▸ Watch and Evaluate: expressions re-evaluated at every pause in the selected frame, and a field that
/// evaluates once (DAP `evaluate`).
struct DebugWatchView: View {
    let controller: DebuggerController?
    let frameId: Int?
    var isPaused: Bool
    var pauseCount: Int

    /// Watch expressions, one per line (kept across sessions).
    @AppStorage("debug.watchExpressions") private var storedWatches = ""
    @State private var results: [String: String] = [:]
    @State private var newWatch = ""
    @State private var expression = ""
    @State private var log: [LogEntry] = []

    private struct LogEntry: Identifiable {
        let id = UUID()
        let expression: String
        let result: String
        let failed: Bool
    }

    private var watches: [String] {
        storedWatches.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    private struct Reload: Equatable {
        var frameId: Int?
        var pause: Int
        var isPaused: Bool
        var watches: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Watch").font(.headline).padding([.horizontal, .top], 8).accessibilityAddTraits(.isHeader)
            List {
                ForEach(watches, id: \.self) { watch in
                    HStack(alignment: .firstTextBaseline) {
                        Text(watch).font(.callout.monospaced())
                        Text(results[watch] ?? (isPaused ? "…" : "—"))
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                        IconButton("Remove Watch", systemImage: "minus.circle") { remove(watch) }
                            .buttonStyle(.borderless)
                    }
                }
                TextField("Add Expression", text: $newWatch, prompt: Text("Add expression"))
                    .textFieldStyle(.plain)
                    .font(.callout.monospaced())
                    .onSubmit(addWatch)
            }
            .listStyle(.inset)
            Divider()
            Text("Evaluate").font(.headline).padding([.horizontal, .top], 8).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(log) { entry in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("› " + entry.expression).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(entry.result)
                                .font(.callout.monospaced())
                                .foregroundStyle(entry.failed ? Color.red : Color.primary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            TextField("Evaluate", text: $expression, prompt: Text(isPaused ? "Expression" : "Pause the program to evaluate"))
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospaced())
                .disabled(!isPaused || controller == nil)
                .onSubmit(evaluateOnce)
                .padding(8)
        }
        .task(id: Reload(frameId: frameId, pause: pauseCount, isPaused: isPaused, watches: storedWatches)) {
            await reloadWatches()
        }
    }

    private func addWatch() {
        let value = newWatch.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, !watches.contains(value) else { return }
        storedWatches = (watches + [value]).joined(separator: "\n")
        newWatch = ""
    }

    private func remove(_ watch: String) {
        storedWatches = watches.filter { $0 != watch }.joined(separator: "\n")
    }

    private func reloadWatches() async {
        guard isPaused, let controller else {
            results = [:]
            return
        }
        var updated: [String: String] = [:]
        for watch in watches {
            do {
                updated[watch] = try await controller.evaluate(watch, frameId: frameId).result
            } catch {
                updated[watch] = error.localizedDescription
            }
        }
        if !Task.isCancelled { results = updated }
    }

    private func evaluateOnce() {
        let value = expression.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty, let controller else { return }
        expression = ""
        Task {
            do {
                let response = try await controller.evaluate(value, frameId: frameId, context: "repl")
                log.append(LogEntry(expression: value, result: response.result, failed: false))
            } catch {
                log.append(LogEntry(expression: value, result: error.localizedDescription, failed: true))
            }
        }
    }
}
#endif
