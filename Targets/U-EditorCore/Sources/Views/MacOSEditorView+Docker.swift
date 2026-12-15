import SwiftUI
import LanguageKit
#if os(macOS)
import AppKit

/// Docker: the navigator panel, Dockerfile and compose file commands (Product ▸ Docker) and the dev container of the
/// project. Long-running work (logs, builds, `compose up`) happens in a terminal tab so its output can be read and
/// interrupted with ⌃C.
extension MacOSEditorView {
    // MARK: Panel

    var dockerPanel: some View {
        DockerPanelView(
            model: docker,
            root: currentProjectPath,
            onTerminal: { command, title in runInTerminal(command, title: title) },
            onOpenFile: { path in openFile(path, atLine: 0) },
            onBuild: { dockerfile, andRun in buildDockerImage(dockerfile: dockerfile, andRun: andRun) },
            onOpenDevContainer: { config in openDevContainer(config) },
            onDevContainerTerminal: { openDevContainerTerminal() },
            onReopenLocally: { reopenLocally() },
            onStopDevContainer: { stopDevContainer() })
    }

    /// Runs `command` in a new terminal tab named `title` and shows the terminal.
    func runInTerminal(_ command: String, title: String, directory: String? = nil) {
        showBottomPanel(.terminal)
        let session = terminalSessions.add(workingDirectory: directory ?? terminalWorkingDirectory,
                                           fontSize: consoleFontSize)
        session.pinTitle(title)
        session.send(command + "\n")
    }

    // MARK: Commands

    /// Product ▸ Docker (the `ueDockerCommand` notification) and the command palette.
    func dockerCommand(_ raw: String) {
        switch raw {
        case "show": showSidebarTab(.docker)
        case "build": buildDockerImageFromEditor(andRun: false)
        case "buildAndRun": buildDockerImageFromEditor(andRun: true)
        case "composeUp": runComposeFromEditor(.up)
        case "composeDown": runComposeFromEditor(.down)
        case "reopenInContainer": reopenInDevContainerFromMenu()
        case "terminalInContainer": openDevContainerTerminal()
        case "reopenLocally": reopenLocally()
        case "stopDevContainer": stopDevContainer()
        default: break
        }
    }

    var dockerPaletteCommands: [PaletteCommand] {
        var commands = [
            PaletteCommand(id: "view.docker", title: "Show Docker", category: "View") { dockerCommand("show") },
            PaletteCommand(id: "docker.build", title: "Build Image…", category: "Docker") { dockerCommand("build") },
            PaletteCommand(id: "docker.buildAndRun", title: "Build and Run Image…", category: "Docker") {
                dockerCommand("buildAndRun")
            },
            PaletteCommand(id: "docker.composeUp", title: "Compose Up", category: "Docker") { dockerCommand("composeUp") },
            PaletteCommand(id: "docker.composeDown", title: "Compose Down", category: "Docker") { dockerCommand("composeDown") },
            PaletteCommand(id: "docker.terminal", title: "Open Terminal in Dev Container", category: "Docker") {
                dockerCommand("terminalInContainer")
            },
            PaletteCommand(id: "docker.local", title: "Reopen Locally", category: "Docker") { dockerCommand("reopenLocally") },
            PaletteCommand(id: "docker.stop", title: "Stop Dev Container", category: "Docker") { dockerCommand("stopDevContainer") },
        ]
        let configs = docker.devContainerConfigs
        if configs.isEmpty {
            commands.append(PaletteCommand(id: "docker.reopen", title: "Reopen in Container", category: "Docker") {
                dockerCommand("reopenInContainer")
            })
        }
        for config in configs {
            commands.append(PaletteCommand(id: "docker.reopen.\(config.path)",
                                           title: configs.count > 1 ? "Reopen in Container: \(config.name)" : "Reopen in Container",
                                           category: "Docker") { openDevContainer(config) })
        }
        return commands
    }

    // MARK: Dockerfiles and compose files

    /// The Dockerfile to build: the open one, else the first of the project folder.
    private func dockerfileForBuild() -> String? {
        if let file = selectedFile, DockerFiles.isDockerfile((file as NSString).lastPathComponent) { return file }
        guard isProjectOpen else { return nil }
        return DockerFiles.find(in: currentProjectPath).dockerfiles.first
    }

    /// The compose file to start or stop: the open one, else the first of the project folder.
    private func composeFileForRun() -> String? {
        if let file = selectedFile, DockerFiles.isComposeFile((file as NSString).lastPathComponent) { return file }
        guard isProjectOpen else { return nil }
        return DockerFiles.find(in: currentProjectPath).composeFiles.first
    }

    private func buildDockerImageFromEditor(andRun: Bool) {
        guard let dockerfile = dockerfileForBuild() else {
            showErrorAlert("There is no Dockerfile to build",
                           detail: "Open a Dockerfile, or open a folder that has one.")
            return
        }
        buildDockerImage(dockerfile: dockerfile, andRun: andRun)
    }

    /// Asks for the image name, then builds (and runs) in a terminal tab. The context is the Dockerfile's folder.
    func buildDockerImage(dockerfile: String, andRun: Bool) {
        guard saveNamedDocuments() else { return }
        guard let tag = promptForImageTag(suggested: DockerFiles.suggestedTag(forDockerfile: dockerfile), andRun: andRun) else {
            return
        }
        guard DockerFiles.isValidImageReference(tag) else {
            showErrorAlert("“\(tag)” isn’t a valid image name",
                           detail: "Use lowercase letters, digits and . _ - / and an optional :tag, for example myapp:latest.")
            return
        }
        let context = (dockerfile as NSString).deletingLastPathComponent
        Task { @MainActor in
            guard let executable = await docker.resolvedDockerPath() else {
                showDockerMissing()
                return
            }
            var command = DockerCLI.commandLine(
                executable: executable,
                arguments: DockerCLI.buildArguments(dockerfile: dockerfile, context: context, tag: tag))
            if andRun {
                let text = (try? String(contentsOfFile: dockerfile, encoding: .utf8)) ?? ""
                let ports = DockerFiles.exposedPorts(inDockerfile: text)
                command += " && " + DockerCLI.commandLine(executable: executable,
                                                           arguments: DockerCLI.runArguments(image: tag, ports: ports))
            }
            runInTerminal(command, title: (andRun ? "Build and Run: " : "Build: ") + tag, directory: context)
        }
    }

    private func promptForImageTag(suggested: String, andRun: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = andRun ? "Build and Run Image" : "Build Image"
        alert.informativeText = "Name and tag of the image, for example myapp:latest."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = suggested
        field.setAccessibilityLabel("Image Name")
        alert.accessoryView = field
        alert.addButton(withTitle: andRun ? "Build and Run" : "Build")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let tag = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return tag.isEmpty ? nil : tag
    }

    private func runComposeFromEditor(_ action: DockerComposeAction) {
        guard let file = composeFileForRun() else {
            showErrorAlert("There is no compose file",
                           detail: "Open a compose file (compose.yaml or docker-compose.yml), or open a folder that has one.")
            return
        }
        guard saveNamedDocuments() else { return }
        let directory = (file as NSString).deletingLastPathComponent
        let name = (file as NSString).lastPathComponent
        Task { @MainActor in
            guard let executable = await docker.resolvedDockerPath() else {
                showDockerMissing()
                return
            }
            let arguments = DockerCLI.composeArguments(files: [file], action: action)
            let title = (action == .up ? "Compose Up: " : "Compose Down: ") + name
            runInTerminal(DockerCLI.commandLine(executable: executable, arguments: arguments), title: title,
                          directory: directory)
        }
    }

    private func showDockerMissing() {
        showErrorAlert(DockerFailure.notInstalled.title, detail: DockerFailure.notInstalled.hint)
    }

    // MARK: Dev container

    /// Product ▸ Docker ▸ Reopen in Container: the project's devcontainer.json (the first, when there are several).
    private func reopenInDevContainerFromMenu() {
        guard isProjectOpen else {
            showErrorAlert("There is no project folder", detail: "Open the folder that has a .devcontainer folder first.")
            return
        }
        let configs = DevContainerFile.find(workspace: currentProjectPath).compactMap { DevContainerFile.load(path: $0) }
        guard let config = configs.first else {
            showErrorAlert("This project has no dev container",
                           detail: "Add .devcontainer/devcontainer.json with an image, a Dockerfile or a compose service.")
            return
        }
        openDevContainer(config)
    }

    /// Starts the dev container of `config` and runs tasks and new terminals of this window in it from then on.
    func openDevContainer(_ config: DevContainerConfig) {
        guard isProjectOpen else { return }
        showBottomPanel(.console)
        consoleOutput.append("▶️ Opening the dev container “\(config.name)”…")
        let root = currentProjectPath
        Task { @MainActor in
            await docker.refresh(workspace: root)
            await docker.openDevContainer(config) { line in consoleOutput.append(line) }
            if docker.activeDevContainer == nil, let problem = docker.message {
                showErrorAlert("Couldn’t open the dev container", detail: problem)
            }
        }
    }

    func openDevContainerTerminal() {
        guard let command = docker.devContainerShellCommand() else {
            showErrorAlert("No dev container is open",
                           detail: "Choose Product ▸ Docker ▸ Reopen in Container first.")
            return
        }
        runInTerminal(command, title: "Dev Container: " + (docker.activeDevContainer?.config.name ?? ""))
    }

    func reopenLocally() {
        guard docker.activeDevContainer != nil else { return }
        docker.reopenLocally()
        consoleOutput.append("↩︎ Tasks and new terminals run on this Mac again (the container keeps running)")
    }

    func stopDevContainer() {
        guard docker.activeDevContainer != nil else { return }
        docker.stopDevContainer()
        consoleOutput.append("⏹️ Stopping the dev container; tasks run on this Mac again")
    }
}
#endif
