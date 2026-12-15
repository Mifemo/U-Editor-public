import SwiftUI
#if os(macOS)
import AppKit

/// Navigator ▸ Dependencies: the Xcode scheme picker (when the folder has a workspace or project) and the
/// dependencies of each package manager found, with "Check for Updates" asking the managers' own CLIs.
struct DependencyPanelView: View {
    @ObservedObject var model: DependencyModel
    @ObservedObject var xcode: XcodeSchemeModel
    let root: String
    /// Opens a manifest (absolute path) in the editor.
    var onOpen: (String) -> Void
    /// "build", "test" or "clean" for the chosen scheme.
    var onXcodeAction: (String) -> Void

    var body: some View {
        List {
            if let container = xcode.container { xcodeSection(container) }
            if model.sections.isEmpty && !model.isChecking {
                Text("No Dependencies").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(model.sections) { section in
                Section {
                    ForEach(section.items) { item in row(item, section: section) }
                } header: {
                    HStack {
                        Text(section.ecosystem.displayName)
                        Spacer()
                        Text("\(section.items.count)").foregroundStyle(.secondary)
                            .accessibilityLabel("\(section.items.count) dependencies")
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                toolbar
                if let message = model.message ?? xcode.message { banner(message) }
            }
        }
        .task(id: root) {
            model.reload(root: root)
            xcode.load(root: root)
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: HIGMetrics.controlSpacing) {
            Button {
                model.checkForUpdates()
            } label: {
                Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
            }
            .controlSize(.small)
            .disabled(model.isChecking || model.sections.isEmpty)
            if model.isChecking { ProgressView().controlSize(.small) }
            Spacer(minLength: 0)
            if model.lastChecked != nil {
                Text(model.outdatedCount == 0 ? "All up to date" : "\(model.outdatedCount) outdated")
                    .font(.caption).foregroundStyle(.secondary)
            }
            IconButton("Reload Dependencies", systemImage: "arrow.clockwise") {
                model.reload(root: root)
                xcode.load(root: root)
            }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 6)
    }

    private func banner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            Text(message).font(.callout).textSelection(.enabled).lineLimit(6)
            Spacer(minLength: 0)
            IconButton("Dismiss Message", systemImage: "xmark") {
                model.message = nil
                xcode.message = nil
            }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 6)
        .background(.quaternary)
        .accessibilityElement(children: .contain)
    }

    // MARK: Rows

    private func row(_ item: DependencyItem, section: DependencySection) -> some View {
        HStack(spacing: 6) {
            Text(item.name).lineLimit(1).truncationMode(.middle)
            if item.isDev { Text("dev").font(.caption2).foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            if !item.declared.isEmpty {
                Text(item.declared).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
            }
            if let latest = item.latest {
                Label(latest, systemImage: "arrow.up.circle.fill")
                    .font(.caption.monospaced())
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText(item))
        .contextMenu {
            Button("Copy Name") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.name, forType: .string)
            }
            Button("Open \(section.manifest)") { onOpen((root as NSString).appendingPathComponent(section.manifest)) }
        }
    }

    private func accessibilityText(_ item: DependencyItem) -> String {
        var text = item.name
        if !item.declared.isEmpty { text += ", version \(item.declared)" }
        if let latest = item.latest { text += ", update available: \(latest)" }
        if item.isDev { text += ", development" }
        return text
    }

    // MARK: Xcode

    private func xcodeSection(_ container: String) -> some View {
        Section {
            if xcode.schemes.isEmpty {
                HStack {
                    Text(xcode.isLoading ? "Reading Schemes…" : "No Schemes").font(.callout).foregroundStyle(.secondary)
                    if xcode.isLoading { ProgressView().controlSize(.small) }
                }
            } else {
                Picker("Scheme", selection: Binding(get: { xcode.selected }, set: { xcode.select($0) })) {
                    ForEach(xcode.schemes, id: \.self) { Text($0).tag($0) }
                }
                HStack(spacing: HIGMetrics.controlSpacing) {
                    Button("Build") { onXcodeAction("build") }
                    Button("Test") { onXcodeAction("test") }
                    Button("Clean") { onXcodeAction("clean") }
                }
                .controlSize(.small)
                .disabled(xcode.selected.isEmpty)
            }
        } header: {
            HStack {
                Text("Xcode · \(container)").lineLimit(1).truncationMode(.middle)
                Spacer()
                IconButton("Open in Xcode", systemImage: "hammer") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: (root as NSString).appendingPathComponent(container)))
                }
            }
        }
    }
}
#endif
