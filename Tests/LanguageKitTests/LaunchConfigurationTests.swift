import XCTest
import LanguageKit

final class LaunchConfigurationFileTests: XCTestCase {
    func testParsesCommentsAndTrailingCommas() {
        let text = """
        {
          // VS Code style
          "version": "0.2.0",
          "configurations": [
            /* block comment */
            {
              "name": "Run app",
              "type": "node",
              "request": "launch",
              "program": "${workspaceFolder}/app.js", // trailing comment
              "args": ["--flag", "a,b",],
              "url": "http://localhost:3000/*not a comment*/",
            },
          ],
        }
        """
        let configurations = LaunchConfigurationFile.parse(text)
        XCTAssertEqual(configurations.count, 1)
        guard let configuration = configurations.first else { return }
        XCTAssertEqual(configuration.name, "Run app")
        XCTAssertEqual(configuration.type, "node")
        XCTAssertEqual(configuration.request, "launch")
        XCTAssertEqual(configuration.properties["program"], .string("${workspaceFolder}/app.js"))
        XCTAssertEqual(configuration.properties["args"], .array([.string("--flag"), .string("a,b")]))
        XCTAssertEqual(configuration.properties["url"], .string("http://localhost:3000/*not a comment*/"))
        XCTAssertNil(configuration.properties["name"])
        XCTAssertNil(configuration.properties["type"])
    }

    func testLineEndingsAndByteOrderMark() {
        let text = "\u{FEFF}{\r\n// comment\r\n\"configurations\": [{\"name\": \"a\", \"type\": \"python\"}]\r\n}\r\n"
        let configurations = LaunchConfigurationFile.parse(text)
        XCTAssertEqual(configurations.map(\.name), ["a"])
        XCTAssertEqual(configurations.first?.type, "python")
    }

    func testStringsKeepCommentMarkersEscapesAndCommas() {
        let stripped = LaunchConfigurationFile.strippingComments(#"{"a": "x // y /* z */ \" , ]", "b": [1, 2, ]}"#)
        XCTAssertEqual(stripped, #"{"a": "x // y /* z */ \" , ]", "b": [1, 2 ]}"#)
    }

    func testDefaultsAndSkippedEntries() {
        let text = #"{"configurations": [{"program": "a.out"}, 5, "x", {"name": "b", "request": "attach", "type": "go"}]}"#
        let configurations = LaunchConfigurationFile.parse(text)
        XCTAssertEqual(configurations.map(\.name), ["Unnamed", "b"])
        XCTAssertEqual(configurations[0].request, "launch")
        XCTAssertNil(configurations[0].type)
        XCTAssertEqual(configurations[1].request, "attach")
    }

    func testBrokenInputGivesNoConfigurations() {
        XCTAssertEqual(LaunchConfigurationFile.parse(""), [])
        XCTAssertEqual(LaunchConfigurationFile.parse("not json"), [])
        XCTAssertEqual(LaunchConfigurationFile.parse(#"{"version": "0.2.0"}"#), [])
        XCTAssertEqual(LaunchConfigurationFile.parse(#"{"configurations": {"a": 1}}"#), [])
        XCTAssertEqual(LaunchConfigurationFile.parse(#"[1, 2]"#), [])
    }

    func testPlatformBlocksAreMergedForThisPlatform() {
        let text = #"""
        {"configurations": [{"name": "p", "type": "lldb", "program": "base",
          "osx": {"program": "mac"}, "linux": {"program": "lin"}, "windows": {"program": "win", "extra": true}}]}
        """#
        guard let configuration = LaunchConfigurationFile.parse(text).first else { return XCTFail("no configuration") }
        #if os(macOS)
        XCTAssertEqual(configuration.properties["program"], .string("mac"))
        #else
        XCTAssertEqual(configuration.properties["program"], .string("lin"))
        #endif
        XCTAssertNil(configuration.properties["osx"])
        XCTAssertNil(configuration.properties["linux"])
        XCTAssertNil(configuration.properties["windows"])
        XCTAssertNil(configuration.properties["extra"])
    }

    func testLoadReadsBothFilesAndUEditorWins() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("launch-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: root.appendingPathComponent(".vscode"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: root.appendingPathComponent(".u-editor"), withIntermediateDirectories: true)
        try #"{"configurations": [{"name": "same", "type": "python", "program": "vscode.py"}, {"name": "only vscode", "type": "go"}]}"#
            .write(to: root.appendingPathComponent(".vscode/launch.json"), atomically: true, encoding: .utf8)
        try #"{"configurations": [{"name": "same", "type": "python", "program": "ueditor.py"}], }"#
            .write(to: root.appendingPathComponent(".u-editor/launch.json"), atomically: true, encoding: .utf8)

        let configurations = LaunchConfigurationFile.load(workspace: root.path)
        XCTAssertEqual(configurations.map(\.name), ["same", "only vscode"])
        XCTAssertEqual(configurations[0].properties["program"], .string("ueditor.py"))
        XCTAssertEqual(LaunchConfigurationFile.load(workspace: root.appendingPathComponent("missing").path), [])
    }
}

final class LaunchContextTests: XCTestCase {
    private let context = LaunchContext(
        variables: TaskVariables(file: "/p/src/main.py", workspace: "/p", word: "wd", selection: "sel"),
        environment: ["HOME": "/Users/me", "TOKEN": "t"],
        lineNumber: 7)

    func testVSCodeVariables() {
        XCTAssertEqual(context.expand("${workspaceFolder}/${relativeFile}"), "/p/src/main.py")
        XCTAssertEqual(context.expand("${file}"), "/p/src/main.py")
        XCTAssertEqual(context.expand("${fileDirname}"), "/p/src")
        XCTAssertEqual(context.expand("${fileBasename}"), "main.py")
        XCTAssertEqual(context.expand("${fileBasenameNoExtension}"), "main")
        XCTAssertEqual(context.expand("${fileExtname}"), ".py")
        XCTAssertEqual(context.expand("${relativeFileDirname}"), "src")
        XCTAssertEqual(context.expand("${workspaceFolderBasename}"), "p")
        XCTAssertEqual(context.expand("${cwd}"), "/p")
        XCTAssertEqual(context.expand("${lineNumber}"), "7")
        XCTAssertEqual(context.expand("${selectedText}"), "sel")
        XCTAssertEqual(context.expand("${userHome}"), "/Users/me")
        XCTAssertEqual(context.expand("${pathSeparator}${/}"), "//")
    }

    func testTaskVariablesStillWork() {
        XCTAssertEqual(context.expand("${workspace}|${fileDir}|${fileBase}|${workspaceBase}|${word}"),
                       "/p|/p/src|main.py|p|wd")
    }

    func testEnvironmentVariables() {
        XCTAssertEqual(context.expand("${env:TOKEN}"), "t")
        XCTAssertEqual(context.expand("[${env:MISSING}]"), "[]")
    }

    func testUnknownAndUnterminatedPlaceholdersStay() {
        XCTAssertEqual(context.expand("${input:port} ${command:x} ${file"), "${input:port} ${command:x} ${file")
        XCTAssertEqual(context.expand("no placeholders"), "no placeholders")
    }

    func testValuesAreNotExpandedTwice() {
        let tricky = LaunchContext(variables: TaskVariables(file: "/a.txt", selection: "${file}"), environment: [:])
        XCTAssertEqual(tricky.expand("${selectedText}"), "${file}")
    }

    func testMissingValuesExpandToNothing() {
        let empty = LaunchContext(environment: [:])
        XCTAssertEqual(empty.expand("[${file}][${workspaceFolder}][${lineNumber}][${relativeFile}]"), "[][][][]")
    }

    func testFileOutsideTheWorkspaceStaysAbsolute() {
        let outside = LaunchContext(variables: TaskVariables(file: "/other/a.py", workspace: "/p"), environment: [:])
        XCTAssertEqual(outside.expand("${relativeFile}"), "/other/a.py")
    }

    func testExpandsEveryStringOfAJSONValueButNoKeys() {
        let value = JSONValue.object([
            "${file}": .string("${fileBase}"),
            "args": .array([.string("--in=${file}"), .number(3), .bool(true), .null]),
            "env": .object(["HOME": .string("${userHome}")]),
        ])
        let expanded = context.expand(value)
        XCTAssertEqual(expanded, .object([
            "${file}": .string("main.py"),
            "args": .array([.string("--in=/p/src/main.py"), .number(3), .bool(true), .null]),
            "env": .object(["HOME": .string("/Users/me")]),
        ]))
    }
}

final class LaunchResolverTests: XCTestCase {
    private let context = LaunchContext(
        variables: TaskVariables(file: "/p/src/main.py", workspace: "/p"), environment: ["HOME": "/h"])

    private func pack(type: String? = "debugpy", launch: JSONValue? = nil) -> LanguagePack {
        var pack = LanguagePack(id: "python", name: "Python", extensions: ["py"])
        var dap = LanguagePack.DAP(cmd: "python3", args: ["-m", "debugpy.adapter"])
        dap.type = type
        dap.launch = launch
        pack.dap = dap
        return pack
    }

    private let template = JSONValue.object([
        "request": .string("launch"),
        "program": .string("${file}"),
        "cwd": .string("${workspace}"),
        "justMyCode": .bool(true),
    ])

    func testTypeScores() {
        XCTAssertEqual(LaunchResolver.typeScore("python", "python"), 2)
        XCTAssertEqual(LaunchResolver.typeScore("PWA-Node", "pwa-node"), 2)
        XCTAssertEqual(LaunchResolver.typeScore("python", "debugpy"), 1)
        XCTAssertEqual(LaunchResolver.typeScore("node", "pwa-node"), 1)
        XCTAssertEqual(LaunchResolver.typeScore("lldb", "lldb-dap"), 1)
        XCTAssertEqual(LaunchResolver.typeScore("cppdbg", "gdb"), 1)
        XCTAssertEqual(LaunchResolver.typeScore("coreclr", "netcoredbg"), 1)
        XCTAssertEqual(LaunchResolver.typeScore("codelldb", "codelldb"), 2)
        XCTAssertEqual(LaunchResolver.typeScore("python", "go"), 0)
        XCTAssertEqual(LaunchResolver.typeScore(nil, "go"), 0)
        XCTAssertEqual(LaunchResolver.typeScore("go", nil), 0)
        XCTAssertEqual(LaunchResolver.typeScore("", ""), 0)
    }

    func testSelectPrefersExactTypeThenFileOrder() {
        let related = LaunchConfiguration(name: "related", type: "python")
        let exact = LaunchConfiguration(name: "exact", type: "debugpy")
        let other = LaunchConfiguration(name: "other", type: "go")
        let untyped = LaunchConfiguration(name: "untyped")
        XCTAssertEqual(LaunchResolver.select([other, related, exact], adapterTypes: ["debugpy"])?.name, "exact")
        XCTAssertEqual(LaunchResolver.select([related, exact], adapterTypes: ["python"])?.name, "related")
        XCTAssertEqual(LaunchResolver.select([exact, LaunchConfiguration(name: "second", type: "debugpy")],
                                             adapterTypes: ["debugpy"])?.name, "exact")
        XCTAssertNil(LaunchResolver.select([other, untyped], adapterTypes: ["debugpy"]))
        XCTAssertNil(LaunchResolver.select([], adapterTypes: ["debugpy"]))
    }

    func testSelectByNameWins() {
        let configurations = [LaunchConfiguration(name: "a", type: "debugpy"), LaunchConfiguration(name: "b", type: "go")]
        XCTAssertEqual(LaunchResolver.select(configurations, adapterTypes: ["debugpy"], name: "b")?.name, "b")
        XCTAssertEqual(LaunchResolver.select(configurations, adapterTypes: ["debugpy"], name: "missing")?.name, "a")
    }

    func testPackTemplateAlone() throws {
        let resolved = try XCTUnwrap(LaunchResolver.resolve(
            pack: pack(launch: template), adapterTypes: ["debugpy"], configurations: [], context: context))
        XCTAssertEqual(resolved.request, "launch")
        XCTAssertEqual(resolved.type, "debugpy")
        XCTAssertNil(resolved.configurationName)
        XCTAssertEqual(resolved.arguments["program"], .string("/p/src/main.py"))
        XCTAssertEqual(resolved.arguments["cwd"], .string("/p"))
        XCTAssertEqual(resolved.arguments["justMyCode"], .bool(true))
        XCTAssertEqual(resolved.arguments["type"], .string("debugpy"))
        XCTAssertEqual(resolved.arguments["request"], .string("launch"))
    }

    func testConfigurationOverlaysTheTemplate() throws {
        let configuration = LaunchConfiguration(name: "Debug tests", type: "python", properties: [
            "program": .string("${workspaceFolder}/tests/run.py"),
            "args": .array([.string("-k"), .string("${fileBasenameNoExtension}")]),
            "env": .object(["HOME": .string("${env:HOME}")]),
            "preLaunchTask": .string("build"),
            "presentation": .object(["hidden": .bool(true)]),
        ])
        let resolved = try XCTUnwrap(LaunchResolver.resolve(
            pack: pack(launch: template), adapterTypes: ["debugpy"], configurations: [configuration], context: context))
        XCTAssertEqual(resolved.configurationName, "Debug tests")
        XCTAssertEqual(resolved.name, "Debug tests")
        XCTAssertEqual(resolved.arguments["program"], .string("/p/tests/run.py"))
        XCTAssertEqual(resolved.arguments["cwd"], .string("/p"), "template keys the configuration does not set stay")
        XCTAssertEqual(resolved.arguments["justMyCode"], .bool(true))
        XCTAssertEqual(resolved.arguments["args"], .array([.string("-k"), .string("main")]))
        XCTAssertEqual(resolved.arguments["env"], .object(["HOME": .string("/h")]))
        XCTAssertEqual(resolved.type, "debugpy", "a related type is replaced by the adapter's own")
        XCTAssertEqual(resolved.arguments["type"], .string("debugpy"))
        XCTAssertNil(resolved.arguments["preLaunchTask"])
        XCTAssertNil(resolved.arguments["presentation"])
    }

    func testAttachConfigurationDoesNotInheritALaunchTemplate() throws {
        let configuration = LaunchConfiguration(name: "Attach", type: "debugpy", request: "attach",
                                                properties: ["port": .number(5678)])
        let resolved = try XCTUnwrap(LaunchResolver.resolve(
            pack: pack(launch: template), adapterTypes: ["debugpy"], configurations: [configuration], context: context))
        XCTAssertEqual(resolved.request, "attach")
        XCTAssertEqual(resolved.arguments["port"], .number(5678))
        XCTAssertNil(resolved.arguments["program"])
        XCTAssertNil(resolved.arguments["justMyCode"])
    }

    func testConfigurationWithoutATemplate() throws {
        let configuration = LaunchConfiguration(name: "Go", type: "go", properties: ["program": .string("${file}")])
        let resolved = try XCTUnwrap(LaunchResolver.resolve(
            pack: pack(type: "go"), adapterTypes: ["go"], configurations: [configuration], context: context))
        XCTAssertEqual(resolved.arguments["program"], .string("/p/src/main.py"))
    }

    func testNothingToResolve() {
        XCTAssertNil(LaunchResolver.resolve(pack: pack(), adapterTypes: ["debugpy"], configurations: [], context: context))
        XCTAssertNil(LaunchResolver.resolve(pack: nil, adapterTypes: [], configurations: [], context: context))
        let foreign = LaunchConfiguration(name: "Go", type: "go")
        XCTAssertNil(LaunchResolver.resolve(pack: pack(), adapterTypes: ["debugpy"], configurations: [foreign], context: context))
    }

    func testEmbeddedPythonPackLaunchesTheFile() throws {
        let pack = try XCTUnwrap(LanguagePackStore.shared.pack(forLanguageId: "python"))
        let resolved = try XCTUnwrap(LaunchResolver.resolve(
            pack: pack, adapterTypes: ["debugpy"], configurations: [], context: context))
        XCTAssertEqual(resolved.arguments["program"], .string("/p/src/main.py"))
        XCTAssertEqual(resolved.arguments["cwd"], .string("/p"))
        XCTAssertEqual(resolved.request, "launch")
    }
}

final class DebugAdapterPackTests: XCTestCase {
    private func pack(_ id: String) throws -> LanguagePack {
        try XCTUnwrap(LanguagePackStore.shared.pack(id: id), "no pack \(id)")
    }

    func testEveryDapSectionIsUsable() throws {
        let packs = try EmbeddedPacks.all.map { try LanguagePack.decode(json: $0) }
        var withDap = 0
        for pack in packs {
            guard let dap = pack.dap else { continue }
            withDap += 1
            XCTAssertFalse(dap.cmd.isEmpty, pack.id)
            XCTAssertNotNil(dap.type, "\(pack.id) needs an adapter type")
            XCTAssertNotNil(dap.install?.current, "\(pack.id) needs an install hint")
            guard let launch = dap.launch else { continue }
            guard let object = launch.objectValue else {
                XCTFail("\(pack.id): dap.launch must be an object")
                continue
            }
            if case .string(let request)? = object["request"] {
                XCTAssertTrue(["launch", "attach"].contains(request), "\(pack.id): request \(request)")
            }
        }
        XCTAssertGreaterThanOrEqual(withDap, 17)
    }

    func testAdaptersOfThePlan() throws {
        XCTAssertEqual(try pack("javascript").dap?.cmd, "js-debug-adapter")
        XCTAssertEqual(try pack("javascript").dap?.args, ["${port}", "127.0.0.1"])
        XCTAssertEqual(try pack("typescript").dap?.args, ["${port}", "127.0.0.1"])
        XCTAssertEqual(try pack("csharp").dap?.cmd, "netcoredbg")
        XCTAssertEqual(try pack("csharp").dap?.args, ["--interpreter=vscode"])
        XCTAssertEqual(try pack("go").dap?.args, ["dap", "--listen=127.0.0.1:${port}"])
        XCTAssertEqual(try pack("ruby").dap?.cmd, "rdbg")
        XCTAssertEqual(try pack("ruby").dap?.launch?.objectValue?["request"], .string("attach"))
        XCTAssertEqual(try pack("php").dap?.cmd, "php-debug-adapter")
        XCTAssertEqual(try pack("shell").dap?.type, "bashdb")
        XCTAssertEqual(try pack("r").dap?.type, "R-Debugger")
        for id in ["fortran", "pascal", "cobol"] {
            XCTAssertEqual(try pack(id).dap?.cmd, "lldb-dap", id)
        }
    }

    func testRubyArgumentsRunTheFileUnderTheDebugger() throws {
        let args = try XCTUnwrap(try pack("ruby").dap?.args)
        XCTAssertTrue(args.contains("${port}"))
        XCTAssertEqual(Array(args.suffix(3)), ["--", "ruby", "${file}"])
    }
}
