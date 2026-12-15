import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

extension DevContainerConfig {
    /// One line for the panel: where the container comes from.
    var sourceSummary: String {
        switch source {
        case .image(let image): return "Image " + image
        case .dockerfile(let dockerfile, _, _): return "Dockerfile " + (dockerfile as NSString).lastPathComponent
        case .compose(_, let service): return "Compose service " + service
        case .none: return "Names no image or Dockerfile"
        }
    }
}

/// Navigator ▸ Docker: containers, images, volumes, networks and Compose projects of the local Docker, the project's
/// Dockerfiles and its dev container. Logs, shells, builds and `compose up` open a terminal tab.
struct DockerPanelView: View {
    @ObservedObject var model: DockerModel
    /// The project folder (empty in Document mode).
    let root: String
    var onTerminal: (_ command: String, _ title: String) -> Void
    var onOpenFile: (_ path: String) -> Void
    var onBuild: (_ dockerfile: String, _ andRun: Bool) -> Void
    var onOpenDevContainer: (_ config: DevContainerConfig) -> Void
    var onDevContainerTerminal: () -> Void
    var onReopenLocally: () -> Void
    var onStopDevContainer: () -> Void

    @State private var query = ""
    @State private var collapsed: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let message = model.message { banner(message) }
            content
                .frame(maxHeight: .infinity)
        }
        .task(id: root) {
            await model.refresh(workspace: root)
            // Containers change outside the app too: look again while the panel is open.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                if Task.isCancelled { break }
                await model.refresh(workspace: root)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: HIGMetrics.tightSpacing) {
                Text("Docker").font(.headline)
                Spacer()
                if model.isRefreshing { ProgressView().controlSize(.small) }
                IconButton("Refresh Docker", systemImage: "arrow.clockwise") {
                    Task { await model.refresh(workspace: root) }
                }
            }
            if case .ready = model.availability {
                TextField("Filter", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.bottom, 6)
    }

    private func banner(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
                .lineLimit(5)
            Spacer(minLength: 0)
            IconButton("Dismiss Message", systemImage: "xmark") { model.message = nil }
        }
        .padding(.horizontal, HIGMetrics.controlSpacing)
        .padding(.vertical, 6)
        .background(.quaternary)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var content: some View {
        switch model.availability {
        case .unknown:
            ProgressView("Checking Docker…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let failure):
            ContentUnavailableView {
                Label(failure.title, systemImage: failure == .notInstalled ? "shippingbox" : "exclamationmark.triangle")
            } description: {
                Text(failure.hint)
            } actions: {
                Button("Check Again") { Task { await model.refresh(workspace: root) } }
                if failure == .notInstalled, let url = URL(string: "https://www.docker.com/products/docker-desktop/") {
                    Link("Get Docker Desktop", destination: url)
                }
            }
        case .ready:
            lists
        }
    }

    // MARK: Lists

    private var lists: some View {
        let containers = DockerListFilter.containers(model.containers, query: query)
        let images = DockerListFilter.images(model.images, query: query)
        let volumes = DockerListFilter.volumes(model.volumes, query: query)
        let networks = DockerListFilter.networks(model.networks, query: query)
        let showDevContainers = !model.devContainerConfigs.isEmpty || model.activeDevContainer != nil
        return List {
            if showDevContainers {
                section("dev", "Dev Container", count: devContainerConfigs.count) {
                    ForEach(devContainerConfigs, id: \.path) { devContainerRow($0) }
                }
            }
            section("containers", "Containers", count: containers.count) {
                if containers.isEmpty { emptyRow(query.isEmpty ? "No Containers" : "No Matching Containers") }
                ForEach(containers) { containerRow($0) }
            }
            section("compose", "Compose", count: model.composeEntries.count) {
                if model.composeEntries.isEmpty { emptyRow("No Compose Projects") }
                ForEach(model.composeEntries) { composeRow($0) }
            }
            if !model.dockerfiles.isEmpty {
                section("dockerfiles", "Dockerfiles", count: model.dockerfiles.count) {
                    ForEach(model.dockerfiles, id: \.self) { dockerfileRow($0) }
                }
            }
            section("images", "Images", count: images.count) {
                if images.isEmpty { emptyRow(query.isEmpty ? "No Images" : "No Matching Images") }
                ForEach(images) { imageRow($0) }
            }
            section("volumes", "Volumes", count: volumes.count) {
                if volumes.isEmpty { emptyRow(query.isEmpty ? "No Volumes" : "No Matching Volumes") }
                ForEach(volumes) { volumeRow($0) }
            }
            section("networks", "Networks", count: networks.count) {
                if networks.isEmpty { emptyRow(query.isEmpty ? "No Networks" : "No Matching Networks") }
                ForEach(networks) { networkRow($0) }
            }
        }
        .listStyle(.sidebar)
    }

    /// The project's dev container files, plus the active one when its file is gone.
    private var devContainerConfigs: [DevContainerConfig] {
        var configs = model.devContainerConfigs
        if let active = model.activeDevContainer?.config, !configs.contains(where: { $0.path == active.path }) {
            configs.append(active)
        }
        return configs
    }

    private func section<Content: View>(_ key: String, _ title: String, count: Int,
                                        @ViewBuilder content: @escaping () -> Content) -> some View {
        Section(isExpanded: Binding(
            get: { !collapsed.contains(key) },
            set: { expanded in
                if expanded { collapsed.remove(key) } else { collapsed.insert(key) }
            }
        )) {
            content()
        } header: {
            HStack(spacing: HIGMetrics.tightSpacing) {
                Text(title)
                Spacer(minLength: HIGMetrics.tightSpacing)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }

    /// Title, a second line in `.secondary`, and a leading symbol; the standard look of every row.
    private func rowLabel(symbol: String, color: Color = .secondary, title: String, subtitle: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Containers

    private func containerRow(_ container: DockerContainer) -> some View {
        let look = appearance(of: container)
        return HStack(spacing: 4) {
            rowLabel(symbol: look.symbol, color: look.color, title: container.name,
                     subtitle: container.image + " · " + container.status)
            containerButton(container)
        }
        .help(container.shortID + (container.ports.isEmpty ? "" : " · " + container.ports))
        .accessibilityElement(children: .contain)
        .contextMenu { containerMenu(container) }
    }

    /// Symbol and color of a state; the symbol and the status text carry the meaning, the color only adds to it.
    private func appearance(of container: DockerContainer) -> (symbol: String, color: Color) {
        switch container.state {
        case "running": return ("circle.fill", .green)
        case "paused": return ("pause.circle.fill", .orange)
        case "restarting": return ("arrow.triangle.2.circlepath.circle.fill", .orange)
        case "dead": return ("exclamationmark.circle.fill", .red)
        default: return ("stop.circle", .secondary)
        }
    }

    @ViewBuilder private func containerButton(_ container: DockerContainer) -> some View {
        if model.busyItems.contains(container.id) {
            ProgressView().controlSize(.small)
        } else if container.isPaused {
            IconButton("Unpause \(container.name)", systemImage: "play.fill") { model.containerAction(.unpause, container) }
        } else if container.isRunning {
            IconButton("Stop \(container.name)", systemImage: "stop.fill") { model.containerAction(.stop, container) }
        } else {
            IconButton("Start \(container.name)", systemImage: "play.fill") { model.containerAction(.start, container) }
        }
    }

    @ViewBuilder private func containerMenu(_ container: DockerContainer) -> some View {
        if container.isPaused {
            Button("Unpause") { model.containerAction(.unpause, container) }
        } else if container.isRunning {
            Button("Stop") { model.containerAction(.stop, container) }
            Button("Restart") { model.containerAction(.restart, container) }
            Button("Pause") { model.containerAction(.pause, container) }
        } else {
            Button("Start") { model.containerAction(.start, container) }
        }
        Divider()
        Button("Show Logs") { showLogs(container) }
        Button("Open Shell in Terminal") { openShell(container) }
            .disabled(!container.isRunning)
        ForEach(container.publishedPorts, id: \.self) { port in
            Button("Open localhost:\(port) in Browser") { openBrowser(port: port) }
        }
        Divider()
        Button("Copy Container ID") { copy(container.id) }
        Button("Copy Container Name") { copy(container.name) }
        Divider()
        Button("Remove…", role: .destructive) { confirmRemove(container) }
    }

    private func showLogs(_ container: DockerContainer) {
        if let command = model.terminalCommand(DockerCLI.logsArguments(container: container.id)) {
            onTerminal(command, "Logs: " + container.name)
        }
    }

    private func openShell(_ container: DockerContainer) {
        if let command = model.terminalCommand(DockerCLI.shellArguments(container: container.id)) {
            onTerminal(command, container.name)
        }
    }

    private func openBrowser(port: Int) {
        if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func confirmRemove(_ container: DockerContainer) {
        let stopped = container.isRunning ? "It is running and is stopped first. " : ""
        Alerts.confirmDestructive("Remove the container “\(container.name)”?",
                                  message: stopped + "The container and its writable layer are deleted. This can’t be undone.",
                                  actionTitle: "Remove") { confirmed in
            if confirmed { model.containerAction(.remove, container) }
        }
    }

    // MARK: Compose

    @ViewBuilder private func composeRow(_ entry: DockerComposeEntry) -> some View {
        if entry.services.isEmpty {
            composeHeader(entry)
        } else {
            DisclosureGroup {
                ForEach(entry.services) { serviceRow($0, in: entry) }
            } label: {
                composeHeader(entry)
            }
        }
    }

    private func composeHeader(_ entry: DockerComposeEntry) -> some View {
        HStack(spacing: 4) {
            rowLabel(symbol: "square.stack.3d.up", color: entry.isRunning ? .green : .secondary,
                     title: entry.name, subtitle: entry.status)
            if model.busyItems.contains(entry.id) {
                ProgressView().controlSize(.small)
            } else if entry.isRunning {
                IconButton("Compose Down \(entry.name)", systemImage: "stop.fill") { compose(.down, entry) }
            } else {
                IconButton("Compose Up \(entry.name)", systemImage: "play.fill") { compose(.up, entry) }
            }
        }
        .help(entry.files.joined(separator: "\n"))
        .accessibilityElement(children: .contain)
        .contextMenu {
            Button("Compose Up") { compose(.up, entry) }
            Button("Compose Down") { compose(.down, entry) }
            Divider()
            Button("Restart") { model.composeAction(.restart, entry: entry) }
                .disabled(entry.projectName == nil)
            Button("Stop") { model.composeAction(.stop, entry: entry) }
                .disabled(entry.projectName == nil)
            Button("Build Images") { compose(.build, entry) }
            Button("Show Logs") { compose(.logs, entry, title: "Logs: " + entry.name) }
            Divider()
            if let file = entry.files.first {
                Button("Open Compose File") { onOpenFile(file) }
            }
        }
    }

    private func serviceRow(_ service: DockerComposeService, in entry: DockerComposeEntry) -> some View {
        let symbol = service.isRunning ? "circle.fill" : "stop.circle"
        let busy = model.busyItems.contains(entry.id + ":" + service.service)
        return HStack(spacing: 4) {
            rowLabel(symbol: symbol, color: service.isRunning ? .green : .secondary, title: service.service,
                     subtitle: service.status + (service.health.isEmpty ? "" : " · " + service.health))
            if busy {
                ProgressView().controlSize(.small)
            } else if service.isRunning {
                IconButton("Stop \(service.service)", systemImage: "stop.fill") {
                    model.composeAction(.stop, entry: entry, service: service.service)
                }
            } else {
                IconButton("Start \(service.service)", systemImage: "play.fill") {
                    model.composeAction(.start, entry: entry, service: service.service)
                }
            }
        }
        .help(service.name + (service.ports.isEmpty ? "" : " · " + service.ports))
        .accessibilityElement(children: .contain)
        .contextMenu {
            if service.isRunning {
                Button("Stop") { model.composeAction(.stop, entry: entry, service: service.service) }
                Button("Restart") { model.composeAction(.restart, entry: entry, service: service.service) }
            } else {
                Button("Start") { model.composeAction(.start, entry: entry, service: service.service) }
            }
            Divider()
            Button("Show Logs") { compose(.logs, entry, service: service.service, title: "Logs: " + service.service) }
            Button("Open Shell in Terminal") {
                if let command = model.terminalCommand(DockerCLI.shellArguments(container: service.id)) {
                    onTerminal(command, service.name)
                }
            }
            .disabled(!service.isRunning)
        }
    }

    /// Runs a Compose command in a terminal tab (Up, Down, Build and Logs show progress and output).
    private func compose(_ action: DockerComposeAction, _ entry: DockerComposeEntry, service: String? = nil,
                         title: String? = nil) {
        let arguments = DockerCLI.composeArguments(files: entry.files, action: action, service: service,
                                                   projectName: entry.projectName)
        if let command = model.terminalCommand(arguments) {
            onTerminal(command, title ?? "Compose \(action.rawValue.capitalized): " + entry.name)
        }
    }

    // MARK: Dockerfiles, images, volumes, networks

    private func dockerfileRow(_ path: String) -> some View {
        let name = (path as NSString).lastPathComponent
        return HStack(spacing: 4) {
            rowLabel(symbol: "doc.text", title: name, subtitle: DockerFiles.suggestedTag(forDockerfile: path))
            IconButton("Build Image from \(name)", systemImage: "hammer") { onBuild(path, false) }
        }
        .help(path)
        .accessibilityElement(children: .contain)
        .contextMenu {
            Button("Build Image…") { onBuild(path, false) }
            Button("Build and Run Image…") { onBuild(path, true) }
            Divider()
            Button("Open Dockerfile") { onOpenFile(path) }
        }
    }

    private func imageRow(_ image: DockerImage) -> some View {
        HStack(spacing: 4) {
            rowLabel(symbol: "shippingbox", title: image.displayName, subtitle: image.size + " · " + image.createdSince)
            if model.busyItems.contains(image.id) {
                ProgressView().controlSize(.small)
            } else {
                IconButton("Run \(image.displayName)", systemImage: "play.fill") { run(image) }
            }
        }
        .help(image.id)
        .accessibilityElement(children: .contain)
        .contextMenu {
            Button("Run in Terminal") { run(image) }
            Button("Copy Image Reference") { copy(image.reference) }
            Divider()
            Button("Remove…", role: .destructive) {
                Alerts.confirmDestructive("Remove the image “\(image.displayName)”?",
                                          message: "Containers that use it must be removed first. The image can be pulled or built again.",
                                          actionTitle: "Remove") { confirmed in
                    if confirmed { model.removeImage(image) }
                }
            }
        }
    }

    private func run(_ image: DockerImage) {
        if let command = model.terminalCommand(DockerCLI.runArguments(image: image.reference)) {
            onTerminal(command, "Run: " + image.displayName)
        }
    }

    private func volumeRow(_ volume: DockerVolume) -> some View {
        rowLabel(symbol: "externaldrive", title: volume.name, subtitle: volume.driver)
            .help(volume.name)
            .accessibilityElement(children: .combine)
            .contextMenu {
                Button("Copy Volume Name") { copy(volume.name) }
                Divider()
                Button("Remove…", role: .destructive) {
                    Alerts.confirmDestructive("Remove the volume “\(volume.name)”?",
                                              message: "The data in it is deleted. This can’t be undone.",
                                              actionTitle: "Remove") { confirmed in
                        if confirmed { model.removeVolume(volume) }
                    }
                }
            }
    }

    private func networkRow(_ network: DockerNetwork) -> some View {
        rowLabel(symbol: "network", title: network.name,
                 subtitle: [network.driver, network.scope].filter { !$0.isEmpty }.joined(separator: " · "))
            .help(network.id)
            .accessibilityElement(children: .combine)
            .contextMenu {
                Button("Copy Network Name") { copy(network.name) }
                Divider()
                Button("Remove…", role: .destructive) {
                    Alerts.confirmDestructive("Remove the network “\(network.name)”?",
                                              message: "Containers connected to it must be disconnected first.",
                                              actionTitle: "Remove") { confirmed in
                        if confirmed { model.removeNetwork(network) }
                    }
                }
                .disabled(network.isBuiltIn)
            }
    }

    // MARK: Dev container

    private func devContainerRow(_ config: DevContainerConfig) -> some View {
        let isActive = model.activeDevContainer?.config.path == config.path
        let running = model.container(for: config)?.isRunning ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                rowLabel(symbol: isActive ? "checkmark.circle.fill" : "cube",
                         color: isActive ? .green : .secondary,
                         title: config.name,
                         subtitle: isActive ? "Active · " + config.sourceSummary : config.sourceSummary)
                if model.isStartingDevContainer { ProgressView().controlSize(.small) }
            }
            HStack(spacing: HIGMetrics.tightSpacing) {
                if isActive {
                    Button("Open Terminal") { onDevContainerTerminal() }
                    Button("Reopen Locally") { onReopenLocally() }
                    Button("Stop") { onStopDevContainer() }
                } else {
                    Button(running ? "Attach" : "Reopen in Container") { onOpenDevContainer(config) }
                        .disabled(model.isStartingDevContainer)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .help(config.path)
        .accessibilityElement(children: .contain)
        .contextMenu {
            if isActive {
                Button("Open Terminal in Dev Container") { onDevContainerTerminal() }
                Button("Reopen Locally") { onReopenLocally() }
                Button("Stop Dev Container") { onStopDevContainer() }
            } else {
                Button(running ? "Attach to Dev Container" : "Reopen in Container") { onOpenDevContainer(config) }
                    .disabled(model.isStartingDevContainer)
            }
            Divider()
            Button("Open devcontainer.json") { onOpenFile(config.path) }
        }
    }
}
#endif
