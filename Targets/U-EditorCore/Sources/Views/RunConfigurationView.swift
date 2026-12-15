import SwiftUI
#if os(macOS)

/// Product ▸ Run Configuration…: custom Build and Run commands for the project folder (empty = automatic).
struct RunConfigurationView: View {
    let folder: String
    var activeFile: String?
    var onClose: () -> Void

    @State private var build = ""
    @State private var run = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Run Configuration").font(.title3.weight(.semibold))
            Text((folder as NSString).abbreviatingWithTildeInPath)
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text("Build command").font(.caption.weight(.semibold))
                TextField(automatic(RunPlan.buildPlan(workingDirectory: folder, activeFile: activeFile)), text: $build)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Run command").font(.caption.weight(.semibold))
                TextField(automatic(RunPlan.runPlan(workingDirectory: folder, activeFile: activeFile)), text: $run)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
            }
            Text("Commands run in your login shell in the project folder, so tools from Homebrew, nvm, cargo… are found. Leave a field empty to use the detected command (shown in gray).")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Reset") {
                    build = ""
                    run = ""
                }
                Spacer()
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    RunConfigurationStore.save(build: build, run: run, for: folder)
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            let saved = RunConfigurationStore.commands(for: folder)
            build = saved.build
            run = saved.run
        }
    }

    private func automatic(_ plan: RunPlan?) -> String {
        guard let plan else { return "none detected" }
        return "automatic: \(plan.summary)"
    }
}
#endif
