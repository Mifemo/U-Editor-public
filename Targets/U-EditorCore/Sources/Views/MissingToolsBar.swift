import SwiftUI
#if os(macOS)

/// The bar above the editor that offers to install the tools of the open file's language (language server,
/// formatter, linter). It doesn't block anything: it can be dismissed for now or for good, and it comes back only for
/// another language (or after "Ask Again" in Settings › Languages).
struct MissingToolsBar: View {
    let prompt: MissingToolsPrompt
    var onCopy: () -> Void
    var onNotNow: () -> Void
    var onDontAskAgain: () -> Void

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Image(systemName: "wrench.and.screwdriver")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(prompt.message)
                .lineLimit(2)
                .truncationMode(.tail)
            Spacer(minLength: HIGMetrics.controlSpacing)
            if prompt.canCopy {
                Button(prompt.hasInstallCommand ? "Copy Install Commands" : "Copy Install Instructions", action: onCopy)
            }
            Button("Languages Settings…") {
                SettingsWindow.select(.languages)
                openSettings()
            }
            Menu("Dismiss") {
                Button("Not Now", action: onNotNow)
                Button("Don’t Ask Again for \(prompt.packName)", action: onDontAskAgain)
            }
            .fixedSize()
        }
        .controlSize(.small)
        .padding(.horizontal, HIGMetrics.barPadding)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Missing Tools")
    }
}
#endif
