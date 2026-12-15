import XCTest
import LanguageKit

final class DockerCLIParserTests: XCTestCase {
    func testParsesContainersFromJSONLines() {
        let text = #"""
        {"ID":"abc123def4567890","Names":"shop-db-1","Image":"postgres:16","State":"running","Status":"Up 2 hours","Ports":"0.0.0.0:5432->5432/tcp, :::5432->5432/tcp","Command":"postgres","Labels":"com.docker.compose.project=shop,com.docker.compose.service=db,com.docker.compose.project.config_files=/w/shop/compose.yaml,/w/shop/override.yaml"}
        {"ID":"fff000111222","Names":"/web","Image":"nginx","State":"exited","Status":"Exited (0) 3 days ago","Ports":"","Labels":""}
        """#
        let containers = DockerCLI.parseContainers(text)
        XCTAssertEqual(containers.count, 2)
        guard containers.count == 2 else { return }
        let db = containers[0]
        XCTAssertEqual(db.name, "shop-db-1")
        XCTAssertEqual(db.shortID, "abc123def456")
        XCTAssertEqual(db.image, "postgres:16")
        XCTAssertTrue(db.isRunning)
        XCTAssertEqual(db.composeProject, "shop")
        XCTAssertEqual(db.composeService, "db")
        XCTAssertEqual(db.composeConfigFiles, ["/w/shop/compose.yaml", "/w/shop/override.yaml"])
        XCTAssertEqual(db.publishedPorts, [5432])
        let web = containers[1]
        XCTAssertEqual(web.name, "web")
        XCTAssertFalse(web.isRunning)
        XCTAssertEqual(web.state, "exited")
        XCTAssertNil(web.composeProject)
        XCTAssertEqual(web.publishedPorts, [])
    }

    func testIgnoresOutputThatIsNotJSON() {
        XCTAssertEqual(DockerCLI.parseContainers(""), [])
        XCTAssertEqual(DockerCLI.parseContainers("Cannot connect to the Docker daemon"), [])
        let mixed = "warning: something\n{\"ID\":\"a1\",\"Names\":\"x\"}\n[not json\n"
        XCTAssertEqual(DockerCLI.parseContainers(mixed).map(\.name), ["x"])
        // An object without an ID is not a container.
        XCTAssertEqual(DockerCLI.parseContainers("{\"Names\":\"x\"}"), [])
    }

    func testParsesImages() {
        let text = #"""
        {"ID":"sha256:aaaa1111","Repository":"nginx","Tag":"latest","Size":"188MB","CreatedSince":"2 weeks ago"}
        {"ID":"sha256:bbbbbbbbbbbbbbbbbbbb","Repository":"<none>","Tag":"<none>","Size":"1MB","CreatedSince":"1 day ago"}
        """#
        let images = DockerCLI.parseImages(text)
        XCTAssertEqual(images.count, 2)
        guard images.count == 2 else { return }
        XCTAssertEqual(images[0].reference, "nginx:latest")
        XCTAssertEqual(images[0].size, "188MB")
        XCTAssertFalse(images[0].isDangling)
        XCTAssertTrue(images[1].isDangling)
        XCTAssertEqual(images[1].reference, "sha256:bbbbbbbbbbbbbbbbbbbb")
        XCTAssertEqual(images[1].displayName, "<untagged> bbbbbbbbbbbb")
    }

    func testParsesVolumesAndNetworks() {
        let volumes = DockerCLI.parseVolumes(#"{"Name":"shop_data","Driver":"local"}"#)
        XCTAssertEqual(volumes, [DockerVolume(name: "shop_data", driver: "local")])

        let networks = DockerCLI.parseNetworks("""
        {"ID":"1a2b3c","Name":"bridge","Driver":"bridge","Scope":"local"}
        {"ID":"4d5e6f","Name":"shop_default","Driver":"bridge","Scope":"local"}
        """)
        XCTAssertEqual(networks.map(\.name), ["bridge", "shop_default"])
        XCTAssertTrue(networks[0].isBuiltIn)
        XCTAssertFalse(networks[1].isBuiltIn)
    }

    func testParsesComposeProjectsFromAnArray() {
        let text = #"[{"Name":"shop","Status":"running(2)","ConfigFiles":"/w/shop/compose.yaml,/w/shop/override.yaml"},{"Name":"old","Status":"exited(1)","ConfigFiles":"/w/old/docker-compose.yml"}]"#
        let projects = DockerCLI.parseComposeProjects(text)
        XCTAssertEqual(projects.count, 2)
        guard projects.count == 2 else { return }
        XCTAssertEqual(projects[0].name, "shop")
        XCTAssertTrue(projects[0].isRunning)
        XCTAssertEqual(projects[0].configFiles, ["/w/shop/compose.yaml", "/w/shop/override.yaml"])
        XCTAssertEqual(projects[0].directory, "/w/shop")
        XCTAssertFalse(projects[1].isRunning)
    }

    func testParsesComposeServicesInBothFormats() {
        let line = #"{"ID":"c1","Name":"shop-web-1","Service":"web","State":"running","Health":"healthy","Status":"Up 1 minute","Image":"shop-web","Ports":"","Publishers":[{"URL":"0.0.0.0","TargetPort":80,"PublishedPort":8080,"Protocol":"tcp"},{"URL":"","TargetPort":9000,"PublishedPort":0,"Protocol":"tcp"}]}"#
        let fromLines = DockerCLI.parseComposeServices(line + "\n" + line.replacingOccurrences(of: "c1", with: "c2"))
        XCTAssertEqual(fromLines.map(\.id), ["c1", "c2"])
        XCTAssertEqual(fromLines.first?.service, "web")
        XCTAssertEqual(fromLines.first?.health, "healthy")
        XCTAssertEqual(fromLines.first?.ports, "8080->80/tcp")
        XCTAssertEqual(fromLines.first?.isRunning, true)

        let fromArray = DockerCLI.parseComposeServices("[" + line + "]")
        XCTAssertEqual(fromArray.map(\.name), ["shop-web-1"])
    }

    func testParsesServiceNames() {
        XCTAssertEqual(DockerCLI.parseServiceNames("web\r\ndb\n\n  cache \n"), ["web", "db", "cache"])
    }

    func testLabelsKeepCommasOfValues() {
        let labels = DockerCLI.parseLabels("a=1,b=x=y,files=/a.yml,/b.yml")
        XCTAssertEqual(labels["a"], "1")
        XCTAssertEqual(labels["b"], "x=y")
        XCTAssertEqual(labels["files"], "/a.yml,/b.yml")
        XCTAssertEqual(DockerCLI.parseLabels(""), [:])
    }

    func testHostPorts() {
        let text = "0.0.0.0:8080->80/tcp, :::8080->80/tcp, 5432/tcp, 0.0.0.0:9000-9002->9000-9002/tcp, [::]:3000->3000/tcp"
        XCTAssertEqual(DockerCLI.hostPorts(in: text), [3000, 8080, 9000])
        XCTAssertEqual(DockerCLI.hostPorts(in: ""), [])
    }
}

final class DockerCLICommandTests: XCTestCase {
    func testComposeArguments() {
        let files = ["/a/compose.yaml", "/a/o.yaml"]
        XCTAssertEqual(DockerCLI.composeArguments(files: files, action: .up, service: "web"),
                       ["compose", "-f", "/a/compose.yaml", "-f", "/a/o.yaml", "up", "-d", "web"])
        XCTAssertEqual(DockerCLI.composeArguments(files: ["/a/compose.yaml"], action: .down),
                       ["compose", "-f", "/a/compose.yaml", "down"])
        XCTAssertEqual(DockerCLI.composeArguments(files: ["/a/compose.yaml"], action: .restart, service: "db"),
                       ["compose", "-f", "/a/compose.yaml", "restart", "db"])
        XCTAssertEqual(DockerCLI.composeArguments(files: ["/a/compose.yaml"], action: .logs, projectName: "p"),
                       ["compose", "-f", "/a/compose.yaml", "-p", "p", "logs", "-f", "--tail", "200"])
        XCTAssertEqual(DockerCLI.composeServicesArguments(files: ["/a/compose.yaml"]),
                       ["compose", "-f", "/a/compose.yaml", "ps", "-a", "--format", "json"])
    }

    func testContainerAndImageArguments() {
        XCTAssertEqual(DockerCLI.arguments(for: .start, container: "c1"), ["start", "c1"])
        XCTAssertEqual(DockerCLI.arguments(for: .remove, container: "c1"), ["rm", "-f", "c1"])
        XCTAssertEqual(DockerCLI.logsArguments(container: "c1", tail: 50), ["logs", "-f", "--tail", "50", "c1"])
        XCTAssertEqual(DockerCLI.runArguments(image: "app:1", ports: [8080, 9000]),
                       ["run", "--rm", "-it", "-p", "8080:8080", "-p", "9000:9000", "app:1"])
        XCTAssertEqual(DockerCLI.buildArguments(dockerfile: "/p/Dockerfile", context: "/p", tag: "p:latest"),
                       ["build", "-f", "/p/Dockerfile", "-t", "p:latest", "/p"])
        XCTAssertEqual(DockerCLI.buildArguments(dockerfile: "/p/Dockerfile", context: "/p", tag: ""),
                       ["build", "-f", "/p/Dockerfile", "/p"])
    }

    func testShellCommandLine() {
        let arguments = DockerCLI.shellArguments(container: "web")
        XCTAssertEqual(arguments.prefix(4), ["exec", "-it", "web", "sh"])
        XCTAssertEqual(DockerCLI.commandLine(executable: "/usr/local/bin/docker", arguments: arguments),
                       "/usr/local/bin/docker exec -it web sh -c 'command -v bash >/dev/null 2>&1 && exec bash || exec sh'")
        XCTAssertEqual(DockerCLI.shellArguments(container: "web", user: "node").prefix(4), ["exec", "-it", "-u", "node"])
    }

    func testShellQuote() {
        XCTAssertEqual(ShellQuote.quote(""), "''")
        XCTAssertEqual(ShellQuote.quote("--flag=1"), "--flag=1")
        XCTAssertEqual(ShellQuote.quote("a b"), "'a b'")
        XCTAssertEqual(ShellQuote.quote("it's"), "'it'\\''s'")
        XCTAssertEqual(ShellQuote.quote("$HOME"), "'$HOME'")
        XCTAssertEqual(ShellQuote.commandLine(["echo", "a b"]), "echo 'a b'")
    }

    func testClassifiesFailures() {
        XCTAssertEqual(DockerCLI.classify(stderr: "Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?"),
                       .daemonNotRunning)
        XCTAssertEqual(DockerCLI.classify(stderr: "permission denied while trying to connect to the Docker daemon socket at unix:///var/run/docker.sock"),
                       .permissionDenied)
        XCTAssertEqual(DockerCLI.classify(stderr: "zsh: command not found: docker"), .notInstalled)
        XCTAssertEqual(DockerCLI.classify(stderr: "Error response from daemon: No such container: x\nsecond line"),
                       .other("Error response from daemon: No such container: x"))
        XCTAssertEqual(DockerCLI.classify(stderr: ""), .other("The docker command failed."))
        XCTAssertFalse(DockerFailure.notInstalled.hint.isEmpty)
    }

    func testSearchPathKeepsTheShellPathFirstWithoutDuplicates() {
        let path = DockerCLI.searchPath(shellPath: "/a:/b:/a")
        let parts = path.split(separator: ":").map(String.init)
        XCTAssertEqual(Array(parts.prefix(2)), ["/a", "/b"])
        XCTAssertEqual(parts.count, Set(parts).count)
        XCTAssertTrue(parts.contains("/usr/local/bin"))
    }
}

final class DockerFilesTests: XCTestCase {
    func testRecognizesDockerfiles() {
        for name in ["Dockerfile", "dockerfile", "Dockerfile.dev", "Containerfile", "app.Dockerfile", "web.dockerfile"] {
            XCTAssertTrue(DockerFiles.isDockerfile(name), name)
        }
        for name in ["Dockerfiles", "dockerfile-notes.md", "docker-compose.yml", "README.md"] {
            XCTAssertFalse(DockerFiles.isDockerfile(name), name)
        }
    }

    func testRecognizesComposeFiles() {
        for name in ["compose.yaml", "compose.yml", "docker-compose.yml", "docker-compose.override.yml", "compose.prod.yaml"] {
            XCTAssertTrue(DockerFiles.isComposeFile(name), name)
        }
        for name in ["composer.json", "docker-compose.json", "composefile.yml", "package.yml", "compose.yaml.bak"] {
            XCTAssertFalse(DockerFiles.isComposeFile(name), name)
        }
    }

    func testFindsFilesInAFolder() throws {
        let folder = NSTemporaryDirectory() + "docker-files-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: folder + "/Dockerfile.d", withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        for name in ["Dockerfile", "Dockerfile.dev", "compose.yaml", "notes.txt"] {
            try "x".write(toFile: folder + "/" + name, atomically: true, encoding: .utf8)
        }
        let found = DockerFiles.find(in: folder)
        XCTAssertEqual(found.dockerfiles.map { URL(fileURLWithPath: $0).lastPathComponent }, ["Dockerfile", "Dockerfile.dev"])
        XCTAssertEqual(found.composeFiles.map { URL(fileURLWithPath: $0).lastPathComponent }, ["compose.yaml"])
        XCTAssertEqual(DockerFiles.find(in: folder + "/missing").dockerfiles, [])
    }

    func testExposedPorts() {
        let text = "FROM x\nEXPOSE 8080 9000/tcp\nexpose 53/udp # dns\nEXPOSE 8080\nEXPOSED 1\n# EXPOSE 5\n"
        XCTAssertEqual(DockerFiles.exposedPorts(inDockerfile: text), [8080, 9000, 53])
        XCTAssertEqual(DockerFiles.exposedPorts(inDockerfile: "FROM x"), [])
    }

    func testImageNames() {
        XCTAssertEqual(DockerFiles.slug("My App_1!", fallback: "image", limit: 40), "my-app_1")
        XCTAssertEqual(DockerFiles.slug("***", fallback: "image", limit: 40), "image")
        XCTAssertEqual(DockerFiles.slug("abcdef", fallback: "x", limit: 3), "abc")
        XCTAssertEqual(DockerFiles.suggestedTag(forDockerfile: "/Users/me/My Project/Dockerfile"), "my-project:latest")
    }

    func testImageReferenceValidation() {
        for good in ["app", "app:1", "my-app:latest", "registry.local:5000/team/app", "registry.local:5000/team/app:v1.2", "a/b_c.d"] {
            XCTAssertTrue(DockerFiles.isValidImageReference(good), good)
        }
        for bad in ["", "My App", "App:latest", "app:", ":tag", "/app", "app/", "a//b", "app:bad tag", "app:ta@g"] {
            XCTAssertFalse(DockerFiles.isValidImageReference(bad), bad)
        }
    }

    func testResolvesPaths() {
        XCTAssertEqual(DockerFiles.resolve("..", relativeTo: "/w/app/.devcontainer"), "/w/app")
        XCTAssertEqual(DockerFiles.resolve("./a/../b", relativeTo: "/w"), "/w/b")
        XCTAssertEqual(DockerFiles.resolve("/abs/x", relativeTo: "/w"), "/abs/x")
        XCTAssertEqual(DockerFiles.resolve("../../..", relativeTo: "/w"), "/")
    }
}

final class DevContainerTests: XCTestCase {
    private let path = "/w/app/.devcontainer/devcontainer.json"

    private let dockerfileText = """
    {
      // Node development container
      "name": "Node App",
      "build": { "dockerfile": "Dockerfile", "context": "..", "args": { "VARIANT": "20" } },
      "forwardPorts": [3000, "db:5432"],
      "postCreateCommand": "npm install",
      "remoteUser": "node",
      "containerEnv": { "A": "1" },
      "runArgs": ["--cap-add=SYS_PTRACE"],
    }
    """

    func testParsesADockerfileConfiguration() throws {
        let config = try XCTUnwrap(DevContainerFile.parse(dockerfileText, path: path))
        XCTAssertEqual(config.name, "Node App")
        XCTAssertEqual(config.source, .dockerfile(dockerfile: "/w/app/.devcontainer/Dockerfile", context: "/w/app",
                                                  args: ["VARIANT": "20"]))
        XCTAssertEqual(config.forwardPorts, [3000, 5432])
        XCTAssertEqual(config.postCreateCommand, "npm install")
        XCTAssertEqual(config.remoteUser, "node")
        XCTAssertEqual(config.containerEnv, ["A": "1"])
        XCTAssertEqual(config.runArgs, ["--cap-add=SYS_PTRACE"])
        XCTAssertEqual(config.folder, "/w/app/.devcontainer")
    }

    func testParsesImageAndComposeConfigurations() throws {
        let image = try XCTUnwrap(DevContainerFile.parse(#"{"image":"mcr.microsoft.com/devcontainers/base:ubuntu"}"#, path: path))
        XCTAssertEqual(image.source, .image("mcr.microsoft.com/devcontainers/base:ubuntu"))
        XCTAssertEqual(image.name, "app")

        let compose = try XCTUnwrap(DevContainerFile.parse("""
        {"name":"Stack","dockerComposeFile":["../compose.yaml","compose.dev.yaml"],"service":"app","workspaceFolder":"/workspace","postCreateCommand":["npm","run","setup"]}
        """, path: path))
        XCTAssertEqual(compose.source, .compose(files: ["/w/app/compose.yaml", "/w/app/.devcontainer/compose.dev.yaml"],
                                                service: "app"))
        XCTAssertEqual(compose.workspaceFolder, "/workspace")
        XCTAssertEqual(compose.postCreateCommand, "npm run setup")

        let single = try XCTUnwrap(DevContainerFile.parse(#"{"dockerComposeFile":"compose.yaml","service":"s"}"#, path: path))
        XCTAssertEqual(single.source, .compose(files: ["/w/app/.devcontainer/compose.yaml"], service: "s"))
    }

    func testRejectsTextThatIsNotAnObject() {
        XCTAssertNil(DevContainerFile.parse("not json", path: path))
        XCTAssertNil(DevContainerFile.parse("[1]", path: path))
        XCTAssertEqual(DevContainerFile.parse("{}", path: path)?.source, DevContainerConfig.Source.none)
    }

    func testLifecycleCommandForms() {
        let object = JSONValue.object(["b": .string("echo b"), "a": .array([.string("echo"), .string("a a")])])
        XCTAssertEqual(DevContainerFile.commandLine(from: object), "echo 'a a' && echo b")
        XCTAssertNil(DevContainerFile.commandLine(from: .string("  ")))
        XCTAssertNil(DevContainerFile.commandLine(from: .bool(true)))
        XCTAssertNil(DevContainerFile.commandLine(from: nil))
    }

    func testFindsConfigurationFiles() throws {
        let root = NSTemporaryDirectory() + "devcontainer-" + UUID().uuidString
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root + "/.devcontainer/python", withIntermediateDirectories: true)
        for relative in [".devcontainer/devcontainer.json", ".devcontainer.json", ".devcontainer/python/devcontainer.json"] {
            try "{}".write(toFile: root + "/" + relative, atomically: true, encoding: .utf8)
        }
        XCTAssertEqual(DevContainerFile.find(workspace: root),
                       [root + "/.devcontainer/devcontainer.json", root + "/.devcontainer.json",
                        root + "/.devcontainer/python/devcontainer.json"])
        XCTAssertEqual(DevContainerFile.find(workspace: root + "/nothing"), [])
    }

    func testNamesAreStable() {
        XCTAssertEqual(DevContainerRuntime.pathHash(""), "811c9dc5")
        XCTAssertEqual(DevContainerRuntime.pathHash("a"), "e40c292c")
        let name = DevContainerRuntime.containerName(workspace: "/w/My App")
        XCTAssertEqual(name, DevContainerRuntime.containerName(workspace: "/w/My App"))
        XCTAssertTrue(name.hasPrefix("ueditor-my-app-"))
        XCTAssertNotEqual(name, DevContainerRuntime.containerName(workspace: "/x/My App"))
    }

    func testExpandsPlaceholders() {
        XCTAssertEqual(DevContainerRuntime.expand("${localWorkspaceFolderBasename}:${containerWorkspaceFolder}/${localEnv:X}",
                                                  workspace: "/w/app", workspaceFolder: "/workspaces/app"),
                       "app:/workspaces/app/${localEnv:X}")
        XCTAssertEqual(DevContainerRuntime.expand("plain", workspace: "/w", workspaceFolder: "/x"), "plain")
    }

    func testImagePlan() throws {
        let config = DevContainerConfig(path: path, name: "App", source: .image("img"), remoteUser: "node",
                                        containerEnv: ["A": "${containerWorkspaceFolder}/x"], forwardPorts: [3000])
        let plan = try XCTUnwrap(DevContainerRuntime.plan(for: config, workspace: "/w/app"))
        let name = DevContainerRuntime.containerName(workspace: "/w/app")
        XCTAssertEqual(plan.workspaceFolder, "/workspaces/app")
        XCTAssertEqual(plan.target, .container(name))
        var run: [String] = ["run", "-d", "--name", name, "-v", "/w/app:/workspaces/app", "-w", "/workspaces/app"]
        run += ["-e", "A=/workspaces/app/x", "-p", "3000:3000", "img"]
        run += DevContainerRuntime.keepAliveCommand
        XCTAssertEqual(plan.createSteps, [run])
        XCTAssertEqual(plan.startArguments, ["start", name])
        XCTAssertEqual(plan.stopArguments, ["stop", name])
        XCTAssertEqual(plan.user, "node")

        XCTAssertEqual(DevContainerRuntime.execArguments(plan: plan, command: ["ls"]),
                       ["exec", "-w", "/workspaces/app", "-u", "node", name, "ls"])
        XCTAssertEqual(DevContainerRuntime.execArguments(plan: plan, command: ["sh"], interactive: true),
                       ["exec", "-it", "-w", "/workspaces/app", "-u", "node", name, "sh"])
        XCTAssertEqual(DevContainerRuntime.commandArguments(plan: plan, commandLine: "npm test", localDirectory: "/w/app/web"),
                       ["exec", "-w", "/workspaces/app/web", "-u", "node", name, "sh", "-lc", "npm test"])
        XCTAssertEqual(DevContainerRuntime.shellArguments(plan: plan).prefix(3), ["exec", "-it", "-w"])
    }

    func testDockerfilePlanBuildsThenRuns() throws {
        let config = try XCTUnwrap(DevContainerFile.parse(dockerfileText, path: path))
        let plan = try XCTUnwrap(DevContainerRuntime.plan(for: config, workspace: "/w/app"))
        let tag = "ueditor-dev-app:" + DevContainerRuntime.pathHash("/w/app")
        XCTAssertEqual(plan.createSteps.count, 2)
        XCTAssertEqual(plan.createSteps[0], ["build", "-f", "/w/app/.devcontainer/Dockerfile", "-t", tag,
                                             "--build-arg", "VARIANT=20", "/w/app"])
        XCTAssertTrue(plan.createSteps[1].contains(tag))
        XCTAssertTrue(plan.createSteps[1].contains("--cap-add=SYS_PTRACE"))
        XCTAssertEqual(plan.createSteps[1].firstIndex(of: tag), (plan.createSteps[1].firstIndex(of: "--cap-add=SYS_PTRACE") ?? 0) + 1)
    }

    func testComposePlanUsesComposeExec() throws {
        let files = ["/w/app/compose.yaml", "/w/app/.devcontainer/compose.dev.yaml"]
        let config = DevContainerConfig(path: path, name: "Stack", source: .compose(files: files, service: "app"),
                                        workspaceFolder: "/workspace")
        let plan = try XCTUnwrap(DevContainerRuntime.plan(for: config, workspace: "/w/app"))
        let prefix = ["compose", "-f", files[0], "-f", files[1]]
        XCTAssertEqual(plan.createSteps, [prefix + ["up", "-d", "app"]])
        XCTAssertEqual(plan.target, .composeService(files: files, service: "app"))
        XCTAssertNil(plan.startArguments)
        XCTAssertEqual(plan.stopArguments, prefix + ["stop"])
        XCTAssertEqual(DevContainerRuntime.execArguments(plan: plan, command: ["ls"]),
                       prefix + ["exec", "-T", "-w", "/workspace", "app", "ls"])
        XCTAssertEqual(DevContainerRuntime.execArguments(plan: plan, command: ["sh"], interactive: true),
                       prefix + ["exec", "-w", "/workspace", "app", "sh"])
    }

    func testNoPlanWithoutASource() {
        let config = DevContainerConfig(path: path, name: "Empty", source: .none)
        XCTAssertNil(DevContainerRuntime.plan(for: config, workspace: "/w/app"))
    }

    func testMapsProjectPathsIntoTheContainer() {
        XCTAssertEqual(DevContainerRuntime.containerPath(forLocal: "/w/app", workspace: "/w/app", workspaceFolder: "/workspaces/app"),
                       "/workspaces/app")
        XCTAssertEqual(DevContainerRuntime.containerPath(forLocal: "/w/app/src/x", workspace: "/w/app/", workspaceFolder: "/workspaces/app"),
                       "/workspaces/app/src/x")
        XCTAssertEqual(DevContainerRuntime.containerPath(forLocal: "/w/application/src", workspace: "/w/app", workspaceFolder: "/workspaces/app"),
                       "/workspaces/app")
        XCTAssertEqual(DevContainerRuntime.containerPath(forLocal: "/etc", workspace: "/w/app", workspaceFolder: "/workspaces/app"),
                       "/workspaces/app")
    }
}
