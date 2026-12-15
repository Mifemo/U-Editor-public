import Foundation
import LanguageKit

// MARK: - Filtering and ordering (pure)

/// The text filter and the order of the Docker panel's lists.
enum DockerListFilter {
    /// True when `query` is empty or one of `fields` contains it (ignoring case and diacritics).
    static func matches(_ query: String, fields: [String]) -> Bool {
        let text = query.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return true }
        return fields.contains { $0.localizedCaseInsensitiveContains(text) }
    }

    /// Running containers first, then by name.
    static func containers(_ list: [DockerContainer], query: String) -> [DockerContainer] {
        list.filter { matches(query, fields: [$0.name, $0.image, $0.state, $0.status, $0.ports, $0.composeProject ?? ""]) }
            .sorted { lhs, rhs in
                if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    static func images(_ list: [DockerImage], query: String) -> [DockerImage] {
        list.filter { matches(query, fields: [$0.repository, $0.tag, $0.id]) }
    }

    static func volumes(_ list: [DockerVolume], query: String) -> [DockerVolume] {
        list.filter { matches(query, fields: [$0.name, $0.driver]) }
    }

    static func networks(_ list: [DockerNetwork], query: String) -> [DockerNetwork] {
        list.filter { matches(query, fields: [$0.name, $0.driver, $0.scope]) }
    }
}

/// A Compose project of the panel: one that Docker knows (`docker compose ls`) or a compose file of the project folder
/// that was never started.
struct DockerComposeEntry: Identifiable, Equatable {
    var id: String
    var name: String
    /// Docker's project name; nil for a compose file that has no containers yet.
    var projectName: String?
    var files: [String]
    var status: String
    var isRunning: Bool
    var services: [DockerComposeService]

    /// The project's entries: the projects Docker lists, then the project folder's compose files that no project
    /// uses, in the order given.
    static func entries(projects: [DockerComposeProject], services: [String: [DockerComposeService]],
                        workspaceFiles: [String]) -> [DockerComposeEntry] {
        var result: [DockerComposeEntry] = projects.map { project in
            DockerComposeEntry(id: "project:" + project.name, name: project.name, projectName: project.name,
                               files: project.configFiles, status: project.status, isRunning: project.isRunning,
                               services: services[project.name] ?? [])
        }
        let known = Set(projects.flatMap { $0.configFiles })
        for file in workspaceFiles where !known.contains(file) {
            result.append(DockerComposeEntry(id: "file:" + file, name: (file as NSString).lastPathComponent,
                                             projectName: nil, files: [file], status: "Not Created", isRunning: false,
                                             services: []))
        }
        return result
    }
}

#if os(macOS)
import Combine

// MARK: - Model

/// What the Docker panel shows and does: lists from `docker … --format json`, container actions, and the dev container
/// of the open project. All `docker` calls run off the main thread.
@MainActor
final class DockerModel: ObservableObject {
    enum Availability: Equatable {
        case unknown
        case ready
        case failed(DockerFailure)
    }

    @Published private(set) var availability: Availability = .unknown
    @Published private(set) var containers: [DockerContainer] = []
    @Published private(set) var images: [DockerImage] = []
    @Published private(set) var volumes: [DockerVolume] = []
    @Published private(set) var networks: [DockerNetwork] = []
    @Published private(set) var composeEntries: [DockerComposeEntry] = []
    @Published private(set) var dockerfiles: [String] = []
    @Published private(set) var isRefreshing = false
    /// Ids (containers, images, …) with a call in progress.
    @Published private(set) var busyItems: Set<String> = []
    /// What the last call reported when it failed; shown above the lists until dismissed.
    @Published var message: String?

    @Published private(set) var devContainerConfigs: [DevContainerConfig] = []
    /// The dev container this window runs tasks and terminals in.
    @Published private(set) var activeDevContainer: DevContainerPlan?
    @Published private(set) var isStartingDevContainer = false

    private(set) var dockerPath: String?
    private var searchPath = ""
    private var workspace = ""
    private var refreshAgain = false

    // MARK: Refresh

    /// Reads all lists again. A call while a refresh runs makes it run once more afterwards.
    func refresh(workspace: String) async {
        self.workspace = workspace
        if isRefreshing {
            refreshAgain = true
            return
        }
        isRefreshing = true
        repeat {
            refreshAgain = false
            await load()
        } while refreshAgain
        isRefreshing = false
    }

    private func load() async {
        devContainerConfigs = workspace.isEmpty ? [] : DevContainerFile.find(workspace: workspace).compactMap {
            DevContainerFile.load(path: $0)
        }
        var projectDockerfiles: [String] = []
        var workspaceComposeFiles: [String] = []
        if !workspace.isEmpty {
            let found = DockerFiles.find(in: workspace)
            projectDockerfiles = found.dockerfiles
            workspaceComposeFiles = found.composeFiles
        }
        dockerfiles = projectDockerfiles

        guard let docker = await resolveDocker() else {
            availability = .failed(.notInstalled)
            clearLists()
            return
        }
        let path = searchPath
        let snapshot = await Task.detached(priority: .utility) {
            DockerModel.snapshot(docker: docker, path: path)
        }.value
        if let failure = snapshot.failure {
            availability = .failed(failure)
            clearLists()
            return
        }
        availability = .ready
        containers = snapshot.containers
        images = snapshot.images
        volumes = snapshot.volumes
        networks = snapshot.networks
        composeEntries = DockerComposeEntry.entries(projects: snapshot.projects, services: snapshot.services,
                                                    workspaceFiles: workspaceComposeFiles)
    }

    private func clearLists() {
        containers = []
        images = []
        volumes = []
        networks = []
        composeEntries = []
    }

    /// The path of the `docker` program, looking for it when not yet known; nil when it is not installed.
    func resolvedDockerPath() async -> String? {
        await resolveDocker()
    }

    private func resolveDocker() async -> String? {
        if let dockerPath, FileManager.default.isExecutableFile(atPath: dockerPath) { return dockerPath }
        let shellPath = await ShellEnvironment.resolved()?["PATH"]
        searchPath = DockerCLI.searchPath(shellPath: shellPath)
        let probe = ToolProbe(extraDirectories: DockerCLI.extraDirectories + ToolProbe.defaultExtraDirectories,
                              pathOverride: shellPath)
        dockerPath = probe.find("docker")
        return dockerPath
    }

    private struct Snapshot: Sendable {
        var failure: DockerFailure?
        var containers: [DockerContainer] = []
        var images: [DockerImage] = []
        var volumes: [DockerVolume] = []
        var networks: [DockerNetwork] = []
        var projects: [DockerComposeProject] = []
        var services: [String: [DockerComposeService]] = [:]
    }

    /// All lists, read one after the other. Stops at the first failure of the container list (the daemon is not
    /// running); the other lists are best effort.
    private nonisolated static func snapshot(docker: String, path: String) -> Snapshot {
        var snapshot = Snapshot()
        let containerResult = call(docker, DockerCLI.containersArguments, path: path)
        if let failure = failure(of: containerResult) {
            snapshot.failure = failure
            return snapshot
        }
        snapshot.containers = DockerCLI.parseContainers(containerResult.stdout)
        snapshot.images = DockerCLI.parseImages(call(docker, DockerCLI.imagesArguments, path: path).stdout)
        snapshot.volumes = DockerCLI.parseVolumes(call(docker, DockerCLI.volumesArguments, path: path).stdout)
        snapshot.networks = DockerCLI.parseNetworks(call(docker, DockerCLI.networksArguments, path: path).stdout)
        // Without the Compose plugin this fails; the panel then simply has no Compose section content.
        let projectResult = call(docker, DockerCLI.composeProjectsArguments, path: path)
        if projectResult.exitCode == 0 {
            snapshot.projects = DockerCLI.parseComposeProjects(projectResult.stdout)
            for project in snapshot.projects.prefix(12) where !project.configFiles.isEmpty {
                let arguments = DockerCLI.composeServicesArguments(files: project.configFiles, projectName: project.name)
                let result = call(docker, arguments, path: path)
                if result.exitCode == 0 { snapshot.services[project.name] = DockerCLI.parseComposeServices(result.stdout) }
            }
        }
        return snapshot
    }

    private nonisolated static func call(_ docker: String, _ arguments: [String], path: String,
                                         timeout: TimeInterval = 20) -> ToolResult {
        ToolRunner.run(executable: docker, arguments: arguments, environment: ["PATH": path], timeout: timeout)
    }

    private nonisolated static func failure(of result: ToolResult) -> DockerFailure? {
        if let launchError = result.launchError { return .other(launchError) }
        if result.timedOut { return .other("Docker didn’t answer in time.") }
        if result.exitCode == 0 { return nil }
        return DockerCLI.classify(stderr: result.stderr)
    }

    // MARK: Actions

    func containerAction(_ action: DockerContainerAction, _ container: DockerContainer) {
        perform(DockerCLI.arguments(for: action, container: container.id), item: container.id,
                failure: "Couldn’t \(action.rawValue) “\(container.name)”")
    }

    func removeImage(_ image: DockerImage) {
        perform(DockerCLI.removeImageArguments(image.reference), item: image.id,
                failure: "Couldn’t remove “\(image.displayName)”")
    }

    func removeVolume(_ volume: DockerVolume) {
        perform(DockerCLI.removeVolumeArguments(volume.name), item: "volume:" + volume.name,
                failure: "Couldn’t remove volume “\(volume.name)”")
    }

    func removeNetwork(_ network: DockerNetwork) {
        perform(DockerCLI.removeNetworkArguments(network.name), item: "network:" + network.id,
                failure: "Couldn’t remove network “\(network.name)”")
    }

    /// Start, stop or restart of a whole Compose project or one of its services, without a terminal.
    func composeAction(_ action: DockerComposeAction, entry: DockerComposeEntry, service: String? = nil) {
        let arguments = DockerCLI.composeArguments(files: entry.files, action: action, service: service,
                                                   projectName: entry.projectName)
        perform(arguments, item: entry.id + (service.map { ":" + $0 } ?? ""),
                failure: "Couldn’t \(action.rawValue) “\(service ?? entry.name)”")
    }

    /// Runs one `docker` call in the background, then reads the lists again. A failure goes to `message`.
    func perform(_ arguments: [String], item: String, failure title: String, timeout: TimeInterval = 120) {
        guard let docker = dockerPath else { return }
        let path = searchPath
        busyItems.insert(item)
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                DockerModel.call(docker, arguments, path: path, timeout: timeout)
            }.value
            busyItems.remove(item)
            if let failure = DockerModel.failure(of: result) {
                message = title + ": " + (result.launchError ?? failure.hint)
            } else {
                message = nil
            }
            await refresh(workspace: workspace)
        }
    }

    /// The command line of a `docker` call for a terminal tab; nil while Docker is not found.
    func terminalCommand(_ arguments: [String]) -> String? {
        guard let dockerPath else { return nil }
        return DockerCLI.commandLine(executable: dockerPath, arguments: arguments)
    }

    // MARK: Dev containers

    /// The container of `config`, when it exists (any state).
    func container(for config: DevContainerConfig) -> DockerContainer? {
        guard !workspace.isEmpty, let plan = DevContainerRuntime.plan(for: config, workspace: workspace),
              case .container(let name) = plan.target else { return nil }
        return containers.first { $0.name == name }
    }

    /// Brings the dev container of `config` up (starting, or creating it from its image, Dockerfile or Compose file)
    /// and makes it the one tasks and terminals use. `log` receives the progress lines.
    func openDevContainer(_ config: DevContainerConfig, log: @escaping @MainActor (String) -> Void) async {
        guard !isStartingDevContainer else { return }
        guard !workspace.isEmpty, let plan = DevContainerRuntime.plan(for: config, workspace: workspace) else {
            message = "“\(config.name)” names no image, Dockerfile or Compose service."
            return
        }
        guard let docker = await resolveDocker() else {
            availability = .failed(.notInstalled)
            message = DockerFailure.notInstalled.hint
            return
        }
        isStartingDevContainer = true
        defer { isStartingDevContainer = false }
        let path = searchPath

        var steps: [[String]] = plan.createSteps
        var created = true
        if case .container(let name) = plan.target {
            let state = await Task.detached(priority: .userInitiated) { () -> ToolResult in
                DockerModel.call(docker, ["ps", "-a", "--filter", "name=^/\(name)$", "--format", "{{json .}}"], path: path)
            }.value
            if let existing = DockerCLI.parseContainers(state.stdout).first(where: { $0.name == name }) {
                created = false
                if existing.isRunning {
                    steps = []
                } else if let start = plan.startArguments {
                    steps = [start]
                }
            }
        }
        for step in steps {
            log("▶️ docker " + step.joined(separator: " "))
            let status = await DockerModel.stream(executable: docker, arguments: step, path: path) { line in
                Task { @MainActor in log(line) }
            }
            guard status == 0 else {
                log("❌ docker exited with code \(status)")
                message = "Couldn’t start the dev container “\(config.name)”. The console shows what Docker said."
                await refresh(workspace: workspace)
                return
            }
        }
        // The lifecycle command of a fresh container (not for Compose: its services may have been created before).
        if created, case .container = plan.target, let command = config.postCreateCommand {
            log("▶️ postCreateCommand: \(command)")
            let arguments = DevContainerRuntime.commandArguments(plan: plan, commandLine: command, localDirectory: nil)
            let status = await DockerModel.stream(executable: docker, arguments: arguments, path: path) { line in
                Task { @MainActor in log(line) }
            }
            if status != 0 { log("⚠️ postCreateCommand exited with code \(status)") }
        }
        activeDevContainer = plan
        message = nil
        log("✅ Dev container “\(config.name)” is ready: tasks and new terminals of this window run in it")
        await refresh(workspace: workspace)
    }

    /// Back to running tasks locally; the container keeps running.
    func reopenLocally() {
        activeDevContainer = nil
    }

    /// Stops the active dev container and reopens locally.
    func stopDevContainer() {
        guard let plan = activeDevContainer else { return }
        perform(plan.stopArguments, item: "devcontainer", failure: "Couldn’t stop the dev container “\(plan.config.name)”")
        activeDevContainer = nil
    }

    /// `command` as the command line that runs it in the active dev container (for Run Task); nil when no dev container
    /// is active. `localDirectory` is the folder on this machine the command runs in.
    func devContainerCommand(_ command: String, localDirectory: String) -> String? {
        guard let plan = activeDevContainer, let dockerPath else { return nil }
        let arguments = DevContainerRuntime.commandArguments(plan: plan, commandLine: command, localDirectory: localDirectory)
        return DockerCLI.commandLine(executable: dockerPath, arguments: arguments)
    }

    /// An interactive shell in the active dev container, as a terminal command line.
    func devContainerShellCommand() -> String? {
        guard let plan = activeDevContainer else { return nil }
        return terminalCommand(DevContainerRuntime.shellArguments(plan: plan))
    }

    // MARK: Streaming

    /// Collects the lines of a process that is still running, so a long `docker build` shows progress.
    private final class LineBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) -> [String] {
            lock.lock()
            defer { lock.unlock() }
            data.append(chunk)
            var lines: [String] = []
            while let newline = data.firstIndex(of: 10) {
                lines.append(String(decoding: data[data.startIndex..<newline], as: UTF8.self))
                data.removeSubrange(data.startIndex...newline)
            }
            return lines
        }

        func rest() -> String? {
            lock.lock()
            defer { lock.unlock() }
            guard !data.isEmpty else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            data.removeAll()
            return text
        }
    }

    /// Runs `docker` and passes each output line (both streams) to `onLine` while it runs. Returns the exit status
    /// (-1 when the process could not be started).
    private nonisolated static func stream(executable: String, arguments: [String], path: String,
                                           onLine: @escaping @Sendable (String) -> Void) async -> Int32 {
        await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = path
            process.environment = environment
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.standardInput = FileHandle.nullDevice
            let buffer = LineBuffer()
            let handle = pipe.fileHandleForReading
            handle.readabilityHandler = { file in
                let chunk = file.availableData
                if chunk.isEmpty {
                    file.readabilityHandler = nil
                    return
                }
                for line in buffer.append(chunk) { onLine(line) }
            }
            process.terminationHandler = { finished in
                let status = finished.terminationStatus
                // The reader may still be delivering the last chunk.
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
                    handle.readabilityHandler = nil
                    if let tail = try? handle.readToEnd(), !tail.isEmpty {
                        for line in buffer.append(tail) { onLine(line) }
                    }
                    if let rest = buffer.rest() { onLine(rest) }
                    continuation.resume(returning: status)
                }
            }
            do {
                try process.run()
            } catch {
                onLine("Couldn’t start docker: " + error.localizedDescription)
                continuation.resume(returning: -1)
            }
        }
    }
}

#endif
