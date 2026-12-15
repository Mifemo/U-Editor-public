import SwiftUI
#if os(macOS)

/// What a breakpoint does besides stopping (DAP condition, hit condition, log message).
struct BreakpointOptions: Equatable {
    var condition = ""
    var hitCondition = ""
    /// A logpoint: prints the message (with {expressions}) instead of stopping.
    var logMessage = ""

    var isPlain: Bool { condition.isEmpty && hitCondition.isEmpty && logMessage.isEmpty }
}

struct BreakpointEditTarget: Identifiable {
    let id = UUID()
    let path: String
    /// 1-based.
    let line: Int
    var options: BreakpointOptions
}

/// Debug ▸ Edit Breakpoint…: a sheet with the breakpoint's condition, hit count and log message.
struct BreakpointEditorSheet: View {
    let target: BreakpointEditTarget
    var onSave: (BreakpointOptions) -> Void
    var onClose: () -> Void

    @State private var options = BreakpointOptions()

    var body: some View {
        VStack(alignment: .leading, spacing: HIGMetrics.controlSpacing) {
            Text("Breakpoint at \((target.path as NSString).lastPathComponent):\(target.line)")
                .font(.headline)
            Form {
                TextField("Condition", text: $options.condition, prompt: Text("count > 10"))
                    .help("Stop only when this expression is true.")
                TextField("Hit count", text: $options.hitCondition, prompt: Text("3"))
                    .help("Stop only after the breakpoint was reached this many times (adapter-specific syntax, e.g. “>= 3”).")
                TextField("Log message", text: $options.logMessage, prompt: Text("value is {value}"))
                    .help("Print this message instead of stopping; {expressions} are evaluated.")
            }
            .formStyle(.grouped)
            .font(.body.monospaced())
            HStack {
                Button("Clear") { options = BreakpointOptions() }
                    .disabled(options.isPlain)
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Done") {
                    onSave(options)
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(HIGMetrics.barPadding)
        .frame(width: 440)
        .onAppear { options = target.options }
    }
}

extension String {
    /// nil for an empty string (optional protocol fields).
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
#endif
