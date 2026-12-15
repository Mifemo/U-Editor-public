import SwiftUI
#if os(macOS)
import AppKit
import UniformTypeIdentifiers

/// The Welcome window (Window ▸ Welcome to U-Editor, ⇧⌘1), modelled on Xcode's: the app icon, name and version,
/// a few large actions, a "show at launch" checkbox, and the recent projects and files.
///
/// HIG Windows / Launching: a compact, fixed-size window that is not part of state restoration; it closes as soon
/// as something is opened, and the work happens in an editor window.
struct WelcomeWindowView: View {
    @ObservedObject var recents = RecentItemsStore.shared
    @AppStorage(SettingsKey.showWelcomeAtLaunch) private var showAtLaunch = true
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @State private var showTemplates = false
    @State private var isDropTargeted = false
    @State private var selection: String?

    var body: some View {
        HStack(spacing: 0) {
            actionsPane
                .frame(width: 440)
            recentsPane
                .frame(width: 320)
        }
        .frame(height: 460)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: HIGMetrics.floatingPanelRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { perform(.open(url.path)) }
                }
            }
            return true
        }
        .sheet(isPresented: $showTemplates) {
            TemplatePickerView(onPick: { template in
                showTemplates = false
                perform(.newDocument(template))
            }, onCancel: { showTemplates = false })
        }
        .onAppear {
            EditorWindows.openWindowAction = openWindow
            // Files opened from Finder before this window appeared: hand them to an editor window.
            if !AppDelegate.pendingURLs.isEmpty { EditorWindows.ensureEditorWindow() }
        }
        // Another editor window opened (for example from Finder): the Welcome window has done its job.
        .onReceive(NotificationCenter.default.publisher(for: .ueEditorWindowDidOpen)) { _ in
            dismissWindow(id: EditorWindows.welcomeId)
        }
    }

    // MARK: Left: app identity and actions

    private var actionsPane: some View {
        VStack(spacing: 0) {
            Spacer(minLength: HIGMetrics.groupSpacing)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            Text("U-Editor")
                .font(.largeTitle.weight(.semibold))
                .padding(.top, HIGMetrics.controlSpacing)
            Text(Self.versionText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            VStack(spacing: HIGMetrics.controlSpacing) {
                actionButton("New File", systemImage: "doc.badge.plus") { perform(.newDocument(nil)) }
                actionButton("New From Template…", systemImage: "doc.on.doc") { showTemplates = true }
                actionButton("Open…", systemImage: "doc") { chooseFile() }
                actionButton("Open Folder…", systemImage: "folder") { chooseFolder() }
                actionButton("New Project…", systemImage: "folder.badge.plus") { perform(.newProject) }
            }
            .frame(width: 280)
            .padding(.top, HIGMetrics.groupSpacing)

            Spacer(minLength: HIGMetrics.groupSpacing)

            Toggle("Show this window when U-Editor launches", isOn: $showAtLaunch)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .padding(.bottom, HIGMetrics.groupSpacing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    static var versionText: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).map { "Version \($0)" }
            ?? "Development Build"
    }

    // MARK: Right: recent items

    @ViewBuilder private var recentsPane: some View {
        let projects = recents.existingProjects
        let files = recents.existingFiles
        Group {
            if projects.isEmpty && files.isEmpty {
                ContentUnavailableView("No Recent Items", systemImage: "clock",
                                       description: Text("Projects and files you open appear here."))
            } else {
                // Double-click or Return opens the selection (HIG: lists support selection and the keyboard).
                List(selection: $selection) {
                    if !projects.isEmpty {
                        Section("Projects") {
                            ForEach(projects, id: \.self) { path in recentRow(path: path, isFolder: true) }
                        }
                    }
                    if !files.isEmpty {
                        Section("Files") {
                            ForEach(files, id: \.self) { path in recentRow(path: path, isFolder: false) }
                        }
                    }
                }
                .listStyle(.sidebar)
                .contextMenu(forSelectionType: String.self) { paths in
                    if let path = paths.first {
                        Button("Open") { perform(.open(path)) }
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                        }
                        Divider()
                        Button("Remove from Recents") { recents.remove(path) }
                    }
                } primaryAction: { paths in
                    if let path = paths.first { perform(.open(path)) }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(.background.secondary)
    }

    private func recentRow(path: String, isFolder: Bool) -> some View {
        let name = (path as NSString).lastPathComponent
        let parent = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        return Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Text(parent)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } icon: {
            Image(systemName: isFolder ? "folder" : FileIcons.symbol(forFileNamed: name))
        }
        .help(path)
        .tag(path)
    }

    // MARK: Opening

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            perform(.open(url.path))
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            perform(.open(url.path))
        }
    }

    /// Hands the request to an editor window and closes the Welcome window.
    private func perform(_ request: WindowRequest) {
        EditorWindows.dispatch(request, openWindow: openWindow)
        dismissWindow(id: EditorWindows.welcomeId)
    }
}

/// Grid of `NewFileTemplate`s, documents first, then code.
struct TemplatePickerView: View {
    /// The user's templates (shown first, under My Templates).
    var userTemplates: [NewFileTemplate] = NewFileTemplate.userTemplates(projectRoot: nil)
    var onPick: (NewFileTemplate) -> Void
    var onCancel: () -> Void

    @State private var selection: NewFileTemplate = .default
    @State private var search = ""

    private var filtered: [NewFileTemplate] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let all = userTemplates + NewFileTemplate.all
        guard !query.isEmpty else { return all }
        return all.filter {
            $0.title.lowercased().contains(query) || $0.fileExtension.contains(query) || $0.subtitle.lowercased().contains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("New From Template")
                    .font(.headline)
                Spacer()
                TextField("Search Templates", text: $search, prompt: Text("Search"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
            }
            .padding(14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(NewFileTemplate.Category.allCases, id: \.self) { category in
                        let items = filtered.filter { $0.category == category }
                        if !items.isEmpty {
                            Text(category.rawValue)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                                ForEach(items) { template in
                                    tile(template)
                                }
                            }
                        }
                    }
                }
                .padding(14)
            }
            Divider()
            HStack {
                Text(selection.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Create") { onPick(selection) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 620, height: 520)
    }

    /// A template tile: a button that selects it (double-click or Return creates the document).
    private func tile(_ template: NewFileTemplate) -> some View {
        let isSelected = template == selection
        return Button { selection = template } label: {
            VStack(spacing: 6) {
                Image(systemName: template.symbol)
                    .font(.title)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
                    .frame(height: 30)
                Text(template.title)
                    .font(.callout.weight(.medium))
                Text(".\(template.fileExtension)")
                    .font(.caption)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .frame(maxWidth: .infinity, minHeight: 86)
            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.quaternary),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { onPick(template) })
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityHint("Double-click to create")
    }
}
#endif
