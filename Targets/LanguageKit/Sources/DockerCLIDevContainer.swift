import Foundation

// MARK: - devcontainer.json

/// What a `devcontainer.json` asks for, reduced to what U-Editor can run with the `docker` command line: an image, a
/// Dockerfile build or a Compose service.
public struct DevContainerConfig: Sendable, Equatable {
    public enum Source: Sendable, Equatable {
        case image(String)
        /// `dockerfile` and `context` are absolute paths.
        case dockerfile(dockerfile: String, context: String, args: [String: String])
        /// `files` are absolute paths.
        case compose(files: [String], service: String)
        case none
    }

    /// Absolute path of the `devcontainer.json`.
    public var path: String
    public var name: String
    public var source: Source
    /// Folder inside the container the project is mounted at, when the file sets it.
    public var workspaceFolder: String?
    /// User the tools (shell, tasks) run as in the container.
    public var remoteUser: String?
    /// User the container itself runs as.
    public var containerUser: String?
    public var containerEnv: [String: String]
    public var remoteEnv: [String: String]
    public var forwardPorts: [Int]
    /// The `postCreateCommand` as one shell command line.
    public var postCreateCommand: String?
    public var runArgs: [String]
    public var mounts: [String]

    public init(path: String, name: String, source: Source, workspaceFolder: String? = nil, remoteUser: String? = nil,
                containerUser: String? = nil, containerEnv: [String: String] = [:], remoteEnv: [String: String] = [:],
                forwardPorts: [Int] = [], postCreateCommand: String? = nil, runArgs: [String] = [],
                mounts: [String] = []) {
        self.path = path
        self.name = name
        self.source = source
        self.workspaceFolder = workspaceFolder
        self.remoteUser = remoteUser
        self.containerUser = containerUser
        self.containerEnv = containerEnv
        self.remoteEnv = remoteEnv
        self.forwardPorts = forwardPorts
        self.postCreateCommand = postCreateCommand
        self.runArgs = runArgs
        self.mounts = mounts
    }

    /// Folder of the `devcontainer.json`.
    public var folder: String { DockerPathText.parent(path) }
}

public enum DevContainerFile {
    /// Where a project keeps its configuration, relative to the project folder (the order of the specification).
    public static let relativePaths = [".devcontainer/devcontainer.json", ".devcontainer.json"]

    /// Existing configuration files of `workspace`: the two standard places, then
    /// `.devcontainer/<folder>/devcontainer.json` one level down (sorted).
    public static func find(workspace: String) -> [String] {
        let manager = FileManager.default
        var found: [String] = []
        for relative in relativePaths {
            let path = DockerPathText.appending(workspace, relative)
            if manager.fileExists(atPath: path) { found.append(path) }
        }
        let root = DockerPathText.appending(workspace, ".devcontainer")
        if let children = try? manager.contentsOfDirectory(atPath: root) {
            for child in children.sorted() {
                let path = DockerPathText.appending(root, child + "/devcontainer.json")
                if manager.fileExists(atPath: path) { found.append(path) }
            }
        }
        return found
    }

    /// Reads and parses the file at `path`.
    public static func load(path: String) -> DevContainerConfig? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        return parse(text, path: path)
    }

    /// Parses JSON with comments. Nil when the text is not a JSON object.
    public static func parse(_ text: String, path: String) -> DevContainerConfig? {
        let plain = LaunchConfigurationFile.strippingComments(text)
        guard let data = plain.data(using: .utf8),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              let object = root.objectValue else { return nil }
        let folder = DockerPathText.parent(path)

        func string(_ key: String) -> String? {
            if case .string(let value)? = object[key], !value.isEmpty { return value }
            return nil
        }
        func stringMap(_ value: JSONValue?) -> [String: String] {
            guard let members = value?.objectValue else { return [:] }
            var result: [String: String] = [:]
            for (key, member) in members {
                if case .string(let text) = member { result[key] = text }
            }
            return result
        }
        func stringList(_ value: JSONValue?) -> [String] {
            guard case .array(let items)? = value else { return [] }
            return items.compactMap { item -> String? in
                if case .string(let text) = item { return text }
                return nil
            }
        }
        func absolute(_ relative: String) -> String {
            DockerFiles.resolve(relative, relativeTo: folder)
        }

        var source: DevContainerConfig.Source = .none
        let build = object["build"]?.objectValue
        var dockerfileName: String?
        if case .string(let text)? = build?["dockerfile"], !text.isEmpty { dockerfileName = text } else { dockerfileName = string("dockerFile") }
        if let composeValue = object["dockerComposeFile"], let service = string("service") {
            var files: [String] = []
            if case .string(let single) = composeValue { files = [single] } else { files = stringList(composeValue) }
            if !files.isEmpty { source = .compose(files: files.map(absolute), service: service) }
        } else if let dockerfile = dockerfileName {
            var context = "."
            if case .string(let text)? = build?["context"] { context = text } else if let text = string("context") { context = text }
            source = .dockerfile(dockerfile: absolute(dockerfile), context: absolute(context), args: stringMap(build?["args"]))
        } else if let image = string("image") {
            source = .image(image)
        }

        var ports: [Int] = []
        if case .array(let items)? = object["forwardPorts"] {
            for item in items {
                switch item {
                case .number(let number): ports.append(Int(number))
                case .string(let text):
                    // "db:5432" forwards a port of another service; only the number matters here.
                    if let last = text.split(separator: ":").last, let port = Int(last) { ports.append(port) }
                default: break
                }
            }
        }

        // Without a name: the project folder (the file usually sits in its `.devcontainer` folder).
        var fallbackName = DockerPathText.lastComponent(folder)
        if fallbackName == ".devcontainer" { fallbackName = DockerPathText.lastComponent(DockerPathText.parent(folder)) }
        return DevContainerConfig(
            path: path,
            name: string("name") ?? (fallbackName.isEmpty ? "Dev Container" : fallbackName),
            source: source,
            workspaceFolder: string("workspaceFolder"),
            remoteUser: string("remoteUser"),
            containerUser: string("containerUser"),
            containerEnv: stringMap(object["containerEnv"]),
            remoteEnv: stringMap(object["remoteEnv"]),
            forwardPorts: ports,
            postCreateCommand: commandLine(from: object["postCreateCommand"]),
            runArgs: stringList(object["runArgs"]),
            mounts: stringList(object["mounts"]))
    }

    /// A lifecycle command (`postCreateCommand`): a string is a shell line, an array is one command with arguments, an
    /// object holds several commands (run one after the other, sorted by key).
    public static func commandLine(from value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .array(let items):
            let words = items.compactMap { item -> String? in
                if case .string(let text) = item { return text }
                return nil
            }
            return words.isEmpty ? nil : ShellQuote.commandLine(words)
        case .object(let members):
            let lines = members.keys.sorted().compactMap { key in commandLine(from: members[key]) }
            return lines.isEmpty ? nil : lines.joined(separator: " && ")
        case .null, .bool, .number:
            return nil
        }
    }
}

// MARK: - Running it

/// Where `docker exec` goes.
public enum DevContainerTarget: Sendable, Equatable {
    case container(String)
    case composeService(files: [String], service: String)
}

/// The commands that bring a dev container up and run things in it. Every list is the arguments of one `docker` call.
public struct DevContainerPlan: Sendable, Equatable {
    public var config: DevContainerConfig
    public var containerName: String
    /// Absolute path of the project folder on this machine.
    public var workspace: String
    /// Where the project is mounted inside.
    public var workspaceFolder: String
    public var target: DevContainerTarget
    /// `docker build` (Dockerfile source) and `docker run` / `docker compose up`, in this order.
    public var createSteps: [[String]]
    /// Arguments that start an existing, stopped container (not for Compose).
    public var startArguments: [String]?
    public var stopArguments: [String]
    public var user: String?

    public init(config: DevContainerConfig, containerName: String, workspace: String, workspaceFolder: String,
                target: DevContainerTarget, createSteps: [[String]], startArguments: [String]?,
                stopArguments: [String], user: String?) {
        self.config = config
        self.containerName = containerName
        self.workspace = workspace
        self.workspaceFolder = workspaceFolder
        self.target = target
        self.createSteps = createSteps
        self.startArguments = startArguments
        self.stopArguments = stopArguments
        self.user = user
    }
}

public enum DevContainerRuntime {
    /// The program that keeps a container alive without doing anything (works in busybox, dash and bash).
    public static let keepAliveCommand = ["sh", "-c", "trap 'exit 0' TERM; while sleep 3600 & wait $!; do :; done"]

    /// A stable container name for a project folder: `ueditor-<folder>-<8 hex digits of the path's hash>`.
    public static func containerName(workspace: String) -> String {
        let folder = DockerFiles.slug(DockerPathText.lastComponent(workspace), fallback: "project", limit: 24)
        return "ueditor-\(folder)-\(pathHash(workspace))"
    }

    /// FNV-1a of the path, 8 hex digits (stable between runs, unlike `hashValue`).
    public static func pathHash(_ text: String) -> String {
        var hash: UInt32 = 2166136261
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16777619
        }
        let digits = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 8 - digits.count)) + digits
    }

    /// `${localWorkspaceFolder}`, `${localWorkspaceFolderBasename}`, `${containerWorkspaceFolder}` and
    /// `${containerWorkspaceFolderBasename}` replaced; other placeholders stay.
    public static func expand(_ text: String, workspace: String, workspaceFolder: String) -> String {
        guard text.contains("${") else { return text }
        let replacements: [(String, String)] = [
            ("${localWorkspaceFolderBasename}", DockerPathText.lastComponent(workspace)),
            ("${localWorkspaceFolder}", workspace),
            ("${containerWorkspaceFolderBasename}", DockerPathText.lastComponent(workspaceFolder)),
            ("${containerWorkspaceFolder}", workspaceFolder),
        ]
        var result = text
        for (placeholder, value) in replacements { result = result.replacingOccurrences(of: placeholder, with: value) }
        return result
    }

    /// The plan for `config` and the project folder `workspace`; nil when the file names no image, Dockerfile or
    /// Compose service.
    public static func plan(for config: DevContainerConfig, workspace: String) -> DevContainerPlan? {
        let name = containerName(workspace: workspace)
        let folder = config.workspaceFolder.map { expand($0, workspace: workspace, workspaceFolder: "") }
            ?? "/workspaces/" + DockerPathText.lastComponent(workspace)
        let user = config.remoteUser ?? config.containerUser
        var steps: [[String]] = []
        let target: DevContainerTarget
        var startArguments: [String]?
        var stopArguments = ["stop", name]

        switch config.source {
        case .none:
            return nil
        case .image(let image):
            target = .container(name)
            steps.append(runArguments(config: config, name: name, image: image, workspace: workspace, folder: folder))
            startArguments = ["start", name]
        case .dockerfile(let dockerfile, let context, let args):
            target = .container(name)
            let tag = "ueditor-dev-" + DockerFiles.slug(DockerPathText.lastComponent(workspace), fallback: "project", limit: 30)
                + ":" + pathHash(workspace)
            var build = ["build", "-f", dockerfile, "-t", tag]
            for key in args.keys.sorted() {
                build += ["--build-arg", key + "=" + expand(args[key] ?? "", workspace: workspace, workspaceFolder: folder)]
            }
            build.append(context)
            steps.append(build)
            steps.append(runArguments(config: config, name: name, image: tag, workspace: workspace, folder: folder))
            startArguments = ["start", name]
        case .compose(let files, let service):
            target = .composeService(files: files, service: service)
            steps.append(DockerCLI.composeArguments(files: files, action: .up, service: service))
            stopArguments = DockerCLI.composeArguments(files: files, action: .stop)
        }
        return DevContainerPlan(config: config, containerName: name, workspace: workspace, workspaceFolder: folder,
                                target: target, createSteps: steps, startArguments: startArguments,
                                stopArguments: stopArguments, user: user)
    }

    private static func runArguments(config: DevContainerConfig, name: String, image: String, workspace: String,
                                     folder: String) -> [String] {
        var arguments = ["run", "-d", "--name", name, "-v", workspace + ":" + folder, "-w", folder]
        if let user = config.containerUser, !user.isEmpty { arguments += ["-u", user] }
        for key in config.containerEnv.keys.sorted() {
            arguments += ["-e", key + "=" + expand(config.containerEnv[key] ?? "", workspace: workspace, workspaceFolder: folder)]
        }
        for port in config.forwardPorts { arguments += ["-p", "\(port):\(port)"] }
        for mount in config.mounts { arguments += ["--mount", expand(mount, workspace: workspace, workspaceFolder: folder)] }
        arguments += config.runArgs.map { expand($0, workspace: workspace, workspaceFolder: folder) }
        arguments.append(image)
        arguments += keepAliveCommand
        return arguments
    }

    /// `docker exec` (or `docker compose exec`) of `command` in the dev container.
    public static func execArguments(plan: DevContainerPlan, command: [String], workingDirectory: String? = nil,
                                     interactive: Bool = false) -> [String] {
        var arguments: [String]
        switch plan.target {
        case .container:
            arguments = ["exec"]
            if interactive { arguments.append("-it") }
        case .composeService(let files, _):
            arguments = DockerCLI.composePrefix(files: files) + ["exec"]
            if !interactive { arguments.append("-T") }
        }
        arguments += ["-w", workingDirectory ?? plan.workspaceFolder]
        if let user = plan.user, !user.isEmpty { arguments += ["-u", user] }
        for key in plan.config.remoteEnv.keys.sorted() {
            let value = expand(plan.config.remoteEnv[key] ?? "", workspace: plan.workspace, workspaceFolder: plan.workspaceFolder)
            arguments += ["-e", key + "=" + value]
        }
        switch plan.target {
        case .container(let name): arguments.append(name)
        case .composeService(_, let service): arguments.append(service)
        }
        return arguments + command
    }

    /// An interactive shell in the dev container.
    public static func shellArguments(plan: DevContainerPlan) -> [String] {
        execArguments(plan: plan, command: ["sh", "-c", "command -v bash >/dev/null 2>&1 && exec bash -l || exec sh -l"],
                      interactive: true)
    }

    /// `docker exec` of a shell command line: how Run Task works in the container.
    public static func commandArguments(plan: DevContainerPlan, commandLine: String, localDirectory: String?) -> [String] {
        let directory = localDirectory.map {
            containerPath(forLocal: $0, workspace: plan.workspace, workspaceFolder: plan.workspaceFolder)
        }
        return execArguments(plan: plan, command: ["sh", "-lc", commandLine], workingDirectory: directory)
    }

    /// The path inside the container of a path in the project; the project folder itself for paths outside it.
    public static func containerPath(forLocal path: String, workspace: String, workspaceFolder: String) -> String {
        let base = workspace.hasSuffix("/") ? String(workspace.dropLast()) : workspace
        if path == base { return workspaceFolder }
        if path.hasPrefix(base + "/") { return workspaceFolder + String(path.dropFirst(base.count)) }
        return workspaceFolder
    }
}
