import Foundation

// MARK: - Models

/// One container of `docker ps -a`.
public struct DockerContainer: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var image: String
    /// `running`, `exited`, `paused`, `created`, `restarting`, `removing` or `dead`.
    public var state: String
    /// Human text such as "Up 2 hours" or "Exited (0) 3 days ago".
    public var status: String
    public var ports: String
    public var command: String
    public var labels: [String: String]

    public init(id: String, name: String, image: String = "", state: String = "", status: String = "",
                ports: String = "", command: String = "", labels: [String: String] = [:]) {
        self.id = id
        self.name = name
        self.image = image
        self.state = state
        self.status = status
        self.ports = ports
        self.command = command
        self.labels = labels
    }

    public var shortID: String { String(id.prefix(12)) }
    public var isRunning: Bool { state == "running" || state == "restarting" }
    public var isPaused: Bool { state == "paused" }

    public var composeProject: String? { labels["com.docker.compose.project"] }
    public var composeService: String? { labels["com.docker.compose.service"] }
    public var composeConfigFiles: [String] {
        (labels["com.docker.compose.project.config_files"] ?? "")
            .split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
    }

    /// Host ports published by the container (`0.0.0.0:8080->80/tcp` gives 8080), sorted, without duplicates.
    public var publishedPorts: [Int] { DockerCLI.hostPorts(in: ports) }
}

/// One image of `docker images`.
public struct DockerImage: Sendable, Equatable, Identifiable {
    public var id: String
    public var repository: String
    public var tag: String
    public var size: String
    public var createdSince: String

    public init(id: String, repository: String, tag: String = "", size: String = "", createdSince: String = "") {
        self.id = id
        self.repository = repository
        self.tag = tag
        self.size = size
        self.createdSince = createdSince
    }

    /// An image nothing refers to by name (`<none>`).
    public var isDangling: Bool { repository == "<none>" || repository.isEmpty }

    /// What `docker run` takes: `repository:tag`, or the ID of an untagged image.
    public var reference: String {
        if isDangling { return id }
        if tag.isEmpty || tag == "<none>" { return repository }
        return repository + ":" + tag
    }

    /// Name for lists: the reference, or the short ID for an untagged image.
    public var displayName: String {
        isDangling ? "<untagged> " + String(id.replacingOccurrences(of: "sha256:", with: "").prefix(12)) : reference
    }
}

/// One volume of `docker volume ls`.
public struct DockerVolume: Sendable, Equatable, Identifiable {
    public var name: String
    public var driver: String
    public var id: String { name }

    public init(name: String, driver: String = "local") {
        self.name = name
        self.driver = driver
    }
}

/// One network of `docker network ls`.
public struct DockerNetwork: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var driver: String
    public var scope: String

    public init(id: String, name: String, driver: String = "", scope: String = "") {
        self.id = id
        self.name = name
        self.driver = driver
        self.scope = scope
    }

    /// `bridge`, `host` and `none` come with Docker and cannot be removed.
    public var isBuiltIn: Bool { name == "bridge" || name == "host" || name == "none" }
}

/// One project of `docker compose ls`.
public struct DockerComposeProject: Sendable, Equatable, Identifiable {
    public var name: String
    /// For example `running(2)` or `exited(1), running(1)`.
    public var status: String
    public var configFiles: [String]
    public var id: String { name }

    public init(name: String, status: String = "", configFiles: [String] = []) {
        self.name = name
        self.status = status
        self.configFiles = configFiles
    }

    public var isRunning: Bool { status.hasPrefix("running") }

    /// Folder of the first compose file.
    public var directory: String? {
        guard let first = configFiles.first else { return nil }
        return DockerPathText.parent(first)
    }
}

/// One service container of `docker compose ps`.
public struct DockerComposeService: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var service: String
    public var state: String
    public var status: String
    public var health: String
    public var image: String
    public var ports: String

    public init(id: String, name: String, service: String, state: String = "", status: String = "",
                health: String = "", image: String = "", ports: String = "") {
        self.id = id
        self.name = name
        self.service = service
        self.state = state
        self.status = status
        self.health = health
        self.image = image
        self.ports = ports
    }

    public var isRunning: Bool { state == "running" || state == "restarting" }
}

// MARK: - Actions

public enum DockerContainerAction: String, CaseIterable, Sendable {
    case start, stop, restart, pause, unpause, remove
}

public enum DockerComposeAction: String, CaseIterable, Sendable {
    case up, down, start, stop, restart, logs, build
}

/// Why a `docker` call failed, in terms a person can act on.
public enum DockerFailure: Sendable, Equatable {
    case notInstalled
    case daemonNotRunning
    case permissionDenied
    case other(String)

    public var title: String {
        switch self {
        case .notInstalled: return "Docker Not Found"
        case .daemonNotRunning: return "Docker Isn’t Running"
        case .permissionDenied: return "Docker Access Denied"
        case .other: return "Docker Reported an Error"
        }
    }

    public var hint: String {
        switch self {
        case .notInstalled: return DockerCLI.installHint
        case .daemonNotRunning:
            return "Start Docker Desktop, OrbStack or Colima (colima start), then check again."
        case .permissionDenied:
            return "Your user can’t reach the Docker socket. Check the Docker context (docker context ls) and the socket’s permissions."
        case .other(let text): return text
        }
    }
}

// MARK: - Shell quoting

/// Quotes words for a POSIX shell (the terminal runs the command line the app builds).
public enum ShellQuote {
    private static let safe = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")

    public static func quote(_ word: String) -> String {
        if word.isEmpty { return "''" }
        if word.allSatisfy({ safe.contains($0) }) { return word }
        return "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func commandLine(_ words: [String]) -> String {
        words.map { quote($0) }.joined(separator: " ")
    }
}

// MARK: - Docker CLI

/// Argument lists and parsers for the `docker` command line. Pure: nothing here starts a process.
public enum DockerCLI {
    public static let installHint =
        "Install Docker Desktop (docker.com/products/docker-desktop), OrbStack or Colima (brew install colima docker)."

    /// Folders where Docker front ends put the `docker` binary, searched after PATH.
    public static var extraDirectories: [String] {
        let home = NSHomeDirectory()
        return [
            "/usr/local/bin", "/opt/homebrew/bin", home + "/.docker/bin", home + "/.orbstack/bin",
            "/Applications/Docker.app/Contents/Resources/bin", "/Applications/OrbStack.app/Contents/MacOS/xbin",
            home + "/.rd/bin",
        ]
    }

    /// PATH for `docker` calls: the login shell's PATH (when known), then the usual folders. Credential helpers such
    /// as `docker-credential-desktop` must be found too.
    public static func searchPath(shellPath: String?) -> String {
        var folders: [String] = []
        for folder in (shellPath ?? ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let text = String(folder)
            if !folders.contains(text) { folders.append(text) }
        }
        for folder in extraDirectories + ToolProbe.defaultExtraDirectories where !folders.contains(folder) {
            folders.append(folder)
        }
        return folders.joined(separator: ":")
    }

    // MARK: Lists

    public static let containersArguments = ["ps", "-a", "--format", "{{json .}}"]
    public static let imagesArguments = ["images", "--format", "{{json .}}"]
    public static let volumesArguments = ["volume", "ls", "--format", "{{json .}}"]
    public static let networksArguments = ["network", "ls", "--format", "{{json .}}"]
    public static let composeProjectsArguments = ["compose", "ls", "-a", "--format", "json"]

    public static func composeServicesArguments(files: [String], projectName: String? = nil) -> [String] {
        composePrefix(files: files, projectName: projectName) + ["ps", "-a", "--format", "json"]
    }

    /// `docker compose config --services`: the service names a compose file defines, one per line.
    public static func composeConfigServicesArguments(files: [String]) -> [String] {
        composePrefix(files: files, projectName: nil) + ["config", "--services"]
    }

    // MARK: Actions

    public static func arguments(for action: DockerContainerAction, container: String) -> [String] {
        switch action {
        case .start: return ["start", container]
        case .stop: return ["stop", container]
        case .restart: return ["restart", container]
        case .pause: return ["pause", container]
        case .unpause: return ["unpause", container]
        case .remove: return ["rm", "-f", container]
        }
    }

    public static func removeImageArguments(_ reference: String) -> [String] { ["rmi", reference] }
    public static func removeVolumeArguments(_ name: String) -> [String] { ["volume", "rm", name] }
    public static func removeNetworkArguments(_ name: String) -> [String] { ["network", "rm", name] }

    // MARK: Terminal commands (interactive; run in a terminal tab)

    public static func logsArguments(container: String, tail: Int = 200) -> [String] {
        ["logs", "-f", "--tail", String(max(0, tail)), container]
    }

    /// An interactive shell in a running container: bash when the image has it, else sh.
    public static func shellArguments(container: String, user: String? = nil) -> [String] {
        var arguments = ["exec", "-it"]
        if let user, !user.isEmpty { arguments += ["-u", user] }
        arguments += [container, "sh", "-c", "command -v bash >/dev/null 2>&1 && exec bash || exec sh"]
        return arguments
    }

    /// Starts a throw-away container of `image` in the terminal, publishing `ports` on the same host ports.
    public static func runArguments(image: String, ports: [Int] = []) -> [String] {
        var arguments = ["run", "--rm", "-it"]
        for port in ports { arguments += ["-p", "\(port):\(port)"] }
        arguments.append(image)
        return arguments
    }

    public static func buildArguments(dockerfile: String, context: String, tag: String) -> [String] {
        var arguments = ["build", "-f", dockerfile]
        if !tag.isEmpty { arguments += ["-t", tag] }
        arguments.append(context)
        return arguments
    }

    public static func composeArguments(files: [String], action: DockerComposeAction, service: String? = nil,
                                        projectName: String? = nil) -> [String] {
        var arguments = composePrefix(files: files, projectName: projectName)
        var services: [String] = []
        if let service, !service.isEmpty { services = [service] }
        switch action {
        case .up: arguments += ["up", "-d"] + services
        case .down: arguments += ["down"]
        case .start: arguments += ["start"] + services
        case .stop: arguments += ["stop"] + services
        case .restart: arguments += ["restart"] + services
        case .logs: arguments += ["logs", "-f", "--tail", "200"] + services
        case .build: arguments += ["build"] + services
        }
        return arguments
    }

    /// `docker compose -f a -f b [-p name]`, the start of every Compose call.
    public static func composePrefix(files: [String], projectName: String? = nil) -> [String] {
        var arguments = ["compose"]
        for file in files { arguments += ["-f", file] }
        if let projectName, !projectName.isEmpty { arguments += ["-p", projectName] }
        return arguments
    }

    /// The command line for a terminal: `executable` (a path) and `arguments`, quoted.
    public static func commandLine(executable: String, arguments: [String]) -> String {
        ShellQuote.commandLine([executable] + arguments)
    }

    // MARK: Errors

    /// Classifies the error text of a failed call.
    public static func classify(stderr: String) -> DockerFailure {
        let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.contains("cannot connect to the docker daemon") || lower.contains("is the docker daemon running")
            || lower.contains("error during connect") || lower.contains("docker.sock: connect: no such file")
            || lower.contains("docker.sock: no such file") {
            return .daemonNotRunning
        }
        if lower.contains("permission denied") && lower.contains("docker.sock") { return .permissionDenied }
        if lower.contains("command not found") || lower.contains("executable file not found") { return .notInstalled }
        let first = text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
        return .other(first.isEmpty ? "The docker command failed." : first)
    }

    // MARK: Parsers

    public static func parseContainers(_ text: String) -> [DockerContainer] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerContainer? in
            let id = DockerJSON.string(object, "ID")
            guard !id.isEmpty else { return nil }
            var name = DockerJSON.string(object, "Names")
            if let first = name.split(separator: ",").first { name = String(first) }
            if name.hasPrefix("/") { name.removeFirst() }
            return DockerContainer(id: id, name: name.isEmpty ? String(id.prefix(12)) : name,
                                   image: DockerJSON.string(object, "Image"),
                                   state: DockerJSON.string(object, "State").lowercased(),
                                   status: DockerJSON.string(object, "Status"),
                                   ports: DockerJSON.string(object, "Ports"),
                                   command: DockerJSON.string(object, "Command"),
                                   labels: parseLabels(DockerJSON.string(object, "Labels")))
        }
    }

    public static func parseImages(_ text: String) -> [DockerImage] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerImage? in
            let id = DockerJSON.string(object, "ID")
            guard !id.isEmpty else { return nil }
            return DockerImage(id: id, repository: DockerJSON.string(object, "Repository"),
                               tag: DockerJSON.string(object, "Tag"), size: DockerJSON.string(object, "Size"),
                               createdSince: DockerJSON.string(object, "CreatedSince"))
        }
    }

    public static func parseVolumes(_ text: String) -> [DockerVolume] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerVolume? in
            let name = DockerJSON.string(object, "Name")
            guard !name.isEmpty else { return nil }
            return DockerVolume(name: name, driver: DockerJSON.string(object, "Driver"))
        }
    }

    public static func parseNetworks(_ text: String) -> [DockerNetwork] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerNetwork? in
            let name = DockerJSON.string(object, "Name")
            guard !name.isEmpty else { return nil }
            var id = DockerJSON.string(object, "ID")
            if id.isEmpty { id = name }
            return DockerNetwork(id: id, name: name, driver: DockerJSON.string(object, "Driver"),
                                 scope: DockerJSON.string(object, "Scope"))
        }
    }

    /// `docker compose ls --format json` (a JSON array).
    public static func parseComposeProjects(_ text: String) -> [DockerComposeProject] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerComposeProject? in
            let name = DockerJSON.string(object, "Name")
            guard !name.isEmpty else { return nil }
            let files = DockerJSON.string(object, "ConfigFiles")
                .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return DockerComposeProject(name: name, status: DockerJSON.string(object, "Status"), configFiles: files)
        }
    }

    /// `docker compose ps --format json`: a JSON array (older Compose) or one object per line (newer).
    public static func parseComposeServices(_ text: String) -> [DockerComposeService] {
        DockerJSON.objects(text).compactMap { (object: [String: JSONValue]) -> DockerComposeService? in
            let id = DockerJSON.string(object, "ID")
            let name = DockerJSON.string(object, "Name")
            guard !id.isEmpty || !name.isEmpty else { return nil }
            var ports = DockerJSON.string(object, "Ports")
            if ports.isEmpty, case .array(let publishers)? = object["Publishers"] {
                ports = publishers.compactMap { publisher -> String? in
                    guard let fields = publisher.objectValue else { return nil }
                    let published = DockerJSON.string(fields, "PublishedPort")
                    guard !published.isEmpty, published != "0" else { return nil }
                    let proto = DockerJSON.string(fields, "Protocol")
                    return "\(published)->\(DockerJSON.string(fields, "TargetPort"))" + (proto.isEmpty ? "" : "/" + proto)
                }.joined(separator: ", ")
            }
            return DockerComposeService(id: id.isEmpty ? name : id, name: name,
                                        service: DockerJSON.string(object, "Service"),
                                        state: DockerJSON.string(object, "State").lowercased(),
                                        status: DockerJSON.string(object, "Status"),
                                        health: DockerJSON.string(object, "Health"),
                                        image: DockerJSON.string(object, "Image"), ports: ports)
        }
    }

    /// Lines of `docker compose config --services`.
    public static func parseServiceNames(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// `a=1,b=2` into a dictionary. A piece without `=` continues the previous value (compose stores several config
    /// files as one comma separated label).
    public static func parseLabels(_ text: String) -> [String: String] {
        var labels: [String: String] = [:]
        var lastKey: String?
        for piece in text.split(separator: ",", omittingEmptySubsequences: true) {
            if let equals = piece.firstIndex(of: "=") {
                let key = String(piece[..<equals])
                labels[key] = String(piece[piece.index(after: equals)...])
                lastKey = key
            } else if let key = lastKey {
                labels[key] = (labels[key] ?? "") + "," + String(piece)
            }
        }
        return labels
    }

    /// Host ports of a `Ports` column such as `0.0.0.0:8080->80/tcp, :::8080->80/tcp, 5432/tcp`.
    public static func hostPorts(in ports: String) -> [Int] {
        var result: [Int] = []
        for part in ports.split(separator: ",") {
            guard let arrow = part.range(of: "->") else { continue }
            let host = part[..<arrow.lowerBound]
            let number = host.split(separator: ":").last.map(String.init) ?? String(host)
            // A range such as 8000-8010 publishes several ports; the first one is enough to open.
            let first = number.split(separator: "-").first.map(String.init) ?? number
            if let port = Int(first.trimmingCharacters(in: .whitespaces)), !result.contains(port) { result.append(port) }
        }
        return result.sorted()
    }
}

// MARK: - JSON helpers

enum DockerJSON {
    /// The objects of `text`: one JSON array, or one JSON object per line. Lines that are not objects are skipped.
    static func objects(_ text: String) -> [[String: JSONValue]] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let decoder = JSONDecoder()
        if trimmed.hasPrefix("[") {
            guard let data = trimmed.data(using: .utf8),
                  let values = try? decoder.decode([JSONValue].self, from: data) else { return [] }
            return values.compactMap { $0.objectValue }
        }
        var result: [[String: JSONValue]] = []
        for line in trimmed.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let piece = line.trimmingCharacters(in: .whitespaces)
            guard piece.hasPrefix("{"), let data = piece.data(using: .utf8),
                  let value = try? decoder.decode(JSONValue.self, from: data),
                  let object = value.objectValue else { continue }
            result.append(object)
        }
        return result
    }

    /// The value of `key` as text (numbers and booleans too); empty when missing.
    static func string(_ object: [String: JSONValue], _ key: String) -> String {
        guard let value = object[key] else { return "" }
        switch value {
        case .string(let text): return text
        case .number(let number):
            if number == number.rounded(), abs(number) < 1e15 { return String(Int(number)) }
            return String(number)
        case .bool(let flag): return flag ? "true" : "false"
        case .null, .array, .object: return ""
        }
    }
}

// MARK: - Files

/// Dockerfiles and compose files: recognizing them and the commands that belong to them.
public enum DockerFiles {
    /// `Dockerfile`, `Containerfile`, `Dockerfile.dev`, `app.Dockerfile`, `app.dockerfile`.
    public static func isDockerfile(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        return name == "dockerfile" || name == "containerfile" || name.hasPrefix("dockerfile.")
            || name.hasPrefix("containerfile.") || name.hasSuffix(".dockerfile") || name.hasSuffix(".containerfile")
    }

    /// `compose.yaml`, `docker-compose.yml`, `docker-compose.override.yml`, `compose.prod.yaml`.
    public static func isComposeFile(_ fileName: String) -> Bool {
        let name = fileName.lowercased()
        guard name.hasSuffix(".yml") || name.hasSuffix(".yaml") else { return false }
        let stem = name.hasSuffix(".yaml") ? String(name.dropLast(5)) : String(name.dropLast(4))
        for base in ["docker-compose", "compose"] where stem == base || stem.hasPrefix(base + ".") { return true }
        return false
    }

    /// Dockerfiles and compose files directly in `folder`, sorted by name.
    public static func find(in folder: String) -> (dockerfiles: [String], composeFiles: [String]) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return ([], []) }
        var dockerfiles: [String] = []
        var composeFiles: [String] = []
        for name in names.sorted() {
            var isDirectory: ObjCBool = false
            let path = DockerPathText.appending(folder, name)
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { continue }
            if isDockerfile(name) { dockerfiles.append(path) } else if isComposeFile(name) { composeFiles.append(path) }
        }
        return (dockerfiles, composeFiles)
    }

    /// Ports named by `EXPOSE` lines (`EXPOSE 8080 9000/tcp 53/udp`), in order, without duplicates.
    public static func exposedPorts(inDockerfile text: String) -> [Int] {
        var ports: [Int] = []
        for rawLine in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.count > 6, line.prefix(6).uppercased() == "EXPOSE" else { continue }
            let rest = line.dropFirst(6)
            guard let first = rest.first, first == " " || first == "\t" else { continue }
            for word in rest.split(whereSeparator: { $0 == " " || $0 == "\t" }) {
                if word.hasPrefix("#") { break }
                let number = word.split(separator: "/").first.map(String.init) ?? String(word)
                if let port = Int(number), port > 0, port < 65536, !ports.contains(port) { ports.append(port) }
            }
        }
        return ports
    }

    /// A valid image name for the folder of a Dockerfile: lowercase letters, digits, `_`, `.` and `-`.
    public static func imageName(forFolder folder: String) -> String {
        slug(DockerPathText.lastComponent(folder), fallback: "image", limit: 40)
    }

    /// `name:latest` for the Dockerfile at `path`.
    public static func suggestedTag(forDockerfile path: String) -> String {
        imageName(forFolder: DockerPathText.parent(path)) + ":latest"
    }

    /// True for a name Docker accepts as an image reference: `name`, `name:tag`, `registry/name:tag`. No spaces, no
    /// uppercase letters in the repository part, no empty parts.
    public static func isValidImageReference(_ text: String) -> Bool {
        guard !text.isEmpty, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return false }
        if text.hasPrefix("/") || text.hasSuffix("/") || text.hasPrefix(":") || text.hasSuffix(":") { return false }
        if text.contains("//") { return false }
        var repository = text
        // A colon in the last path component starts the tag (a colon earlier is a registry port).
        let lastComponent = text.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? text
        if let colon = lastComponent.lastIndex(of: ":") {
            let tag = lastComponent[lastComponent.index(after: colon)...]
            let tagCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-")
            guard !tag.isEmpty, tag.count <= 128, tag.unicodeScalars.allSatisfy({ tagCharacters.contains($0) }) else { return false }
            repository = String(text.dropLast(tag.count + 1))
        }
        return repository == repository.lowercased() && !repository.isEmpty
    }

    /// `path` as an absolute path: relative paths start at `folder`, and `.` and `..` are resolved.
    public static func resolve(_ path: String, relativeTo folder: String) -> String {
        let full = path.hasPrefix("/") ? path : folder + "/" + path
        var parts: [Substring] = []
        for part in full.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." {
                if !parts.isEmpty { parts.removeLast() }
                continue
            }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Lowercase, only `[a-z0-9_.-]`, no separators at the ends.
    public static func slug(_ text: String, fallback: String, limit: Int) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            let isLetter = scalar.value >= 97 && scalar.value <= 122
            let isDigit = scalar.value >= 48 && scalar.value <= 57
            if isLetter || isDigit || scalar == "_" || scalar == "." || scalar == "-" {
                result.unicodeScalars.append(scalar)
            } else if !result.hasSuffix("-") {
                result.append("-")
            }
        }
        let separators = CharacterSet(charactersIn: "-._")
        result = result.trimmingCharacters(in: separators)
        if result.count > limit { result = String(result.prefix(limit)).trimmingCharacters(in: separators) }
        return result.isEmpty ? fallback : result
    }
}

/// Path text helpers on plain strings (no `NSString` bridging, so the file also builds on Linux).
enum DockerPathText {
    /// The last component: `/w/app` gives `app`.
    static func lastComponent(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init) ?? ""
    }

    /// Everything before the last component: `/w/app` gives `/w`, `/w` gives `/`, `app` gives an empty string.
    static func parent(_ path: String) -> String {
        var text = path
        while text.count > 1 && text.hasSuffix("/") { text.removeLast() }
        guard let slash = text.lastIndex(of: "/") else { return "" }
        if slash == text.startIndex { return "/" }
        return String(text[..<slash])
    }

    static func appending(_ folder: String, _ name: String) -> String {
        if folder.isEmpty { return name }
        return folder.hasSuffix("/") ? folder + name : folder + "/" + name
    }
}
