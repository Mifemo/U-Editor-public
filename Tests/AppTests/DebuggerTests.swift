import XCTest
import LanguageKit
@testable import UEditorKit

final class DebuggerRegistryTests: XCTestCase {
    private func names(_ language: String) async -> [String] {
        await DebuggerRegistry().candidates(for: language).map { $0.name }
    }

    func testPackEntryIsFirstAndRegisteredDuplicatesAreDropped() async {
        let python = await names("python")
        XCTAssertEqual(python, ["debugpy"])
        let swift = await names("swift")
        XCTAssertEqual(swift, ["lldb-dap"])
    }

    func testCFamilyFallsBackToCodeLLDBAndGDB() async {
        let c = await names("c")
        XCTAssertEqual(c, ["lldb-dap", "codelldb", "gdb"])
        let cpp = await names("cpp")
        XCTAssertEqual(cpp, ["lldb-dap", "codelldb", "gdb"])
        let rust = await names("rust")
        XCTAssertEqual(rust, ["lldb-dap", "codelldb"])
    }

    func testGDBBacksUpFortranPascalAndCobol() async {
        for language in ["fortran", "pascal", "cobol"] {
            let found = await names(language)
            XCTAssertEqual(found, ["lldb-dap", "gdb"], language)
        }
    }

    func testAdaptersFromPacks() async {
        let expected: [String: [String]] = [
            "javascript": ["pwa-node"], "typescript": ["pwa-node"], "csharp": ["coreclr"], "ruby": ["rdbg"],
            "php": ["php"], "shell": ["bashdb"], "r": ["R-Debugger"], "dart": ["dart"], "go": ["go"],
        ]
        for (language, adapters) in expected {
            let found = await names(language)
            XCTAssertEqual(found, adapters, language)
        }
    }

    func testTCPAdaptersAreRecognizedByThePortPlaceholder() async {
        let registry = DebuggerRegistry()
        let go = await registry.debuggerFor(language: "go")
        XCTAssertEqual(go?.usesTCP, true)
        let node = await registry.debuggerFor(language: "javascript")
        XCTAssertEqual(node?.usesTCP, true)
        let ruby = await registry.debuggerFor(language: "ruby")
        XCTAssertEqual(ruby?.usesTCP, true)
        let python = await registry.debuggerFor(language: "python")
        XCTAssertEqual(python?.usesTCP, false)
        let dotnet = await registry.debuggerFor(language: "csharp")
        XCTAssertEqual(dotnet?.usesTCP, false)
        let codelldb = await registry.candidates(for: "rust").last
        XCTAssertEqual(codelldb?.usesTCP, true)
    }

    func testUnknownLanguageHasNoAdapter() async {
        let registry = DebuggerRegistry()
        let candidates = await registry.candidates(for: "no-such-language")
        XCTAssertEqual(candidates, [])
        let adapter = await registry.debuggerFor(language: "no-such-language")
        XCTAssertNil(adapter)
    }

    func testRegisteredAdapterJoinsTheCandidates() async {
        let registry = DebuggerRegistry()
        await registry.registerDebugger(
            DebuggerInfo(name: "extra", executable: "extra-dap", languages: [], args: [], env: nil,
                         adapterType: "extra", priority: 1),
            for: ["python"])
        let found = await registry.candidates(for: "python").map { $0.name }
        XCTAssertEqual(found, ["debugpy", "extra"])
    }

    func testInstallHintsComeAlong() async {
        let registry = DebuggerRegistry()
        let go = await registry.debuggerFor(language: "go")
        XCTAssertNotNil(go?.install)
        let gdb = await registry.candidates(for: "fortran").last
        XCTAssertEqual(gdb?.name, "gdb")
        XCTAssertNotNil(gdb?.install)
    }

    func testFreePortIsUsable() {
        let port = DAPClient.freePort()
        XCTAssertNotNil(port)
        XCTAssertTrue((1024...65535).contains(port ?? 0))
    }
}

final class DebugLaunchPlannerTests: XCTestCase {
    private func candidates(_ language: String) async -> [DebuggerInfo] {
        await DebuggerRegistry().candidates(for: language)
    }

    func testLaunchJsonTypeChoosesTheAdapter() async {
        let cpp = await candidates("cpp")
        let order = { (type: String) -> [String] in
            DebugLaunchPlanner.ordered(cpp, configurations: [LaunchConfiguration(name: "x", type: type)]).map { $0.name }
        }
        XCTAssertEqual(order("codelldb"), ["codelldb", "lldb-dap", "gdb"])
        XCTAssertEqual(order("cppdbg"), ["gdb", "lldb-dap", "codelldb"])
        XCTAssertEqual(order("gdb"), ["gdb", "lldb-dap", "codelldb"])
        // A related type changes nothing: the order of the language pack stays.
        XCTAssertEqual(order("lldb"), ["lldb-dap", "codelldb", "gdb"])
        XCTAssertEqual(order("python"), ["lldb-dap", "codelldb", "gdb"])
    }

    func testOrderIsKeptWithoutConfigurations() async {
        let cpp = await candidates("cpp")
        XCTAssertEqual(DebugLaunchPlanner.ordered(cpp, configurations: []), cpp)
        let one = await candidates("python")
        XCTAssertEqual(DebugLaunchPlanner.ordered(one, configurations: [LaunchConfiguration(name: "x", type: "go")]), one)
    }

    func testConfigurationNamedByTheUserDecidesTheAdapter() async {
        let cpp = await candidates("cpp")
        let configurations = [LaunchConfiguration(name: "lldb", type: "lldb"), LaunchConfiguration(name: "gdb", type: "cppdbg")]
        let byName = DebugLaunchPlanner.ordered(cpp, configurations: configurations, configurationName: "gdb")
        XCTAssertEqual(byName.first?.name, "gdb")
    }

    func testAdapterArgumentsExpandVariablesAndPort() {
        let info = DebuggerInfo(name: "x", executable: "x", languages: [], args: ["--port", "${port}", "${file}", "--dir=${fileDir}"],
                                env: nil)
        let variables = TaskVariables(file: "/p/a.rb", workspace: "/p")
        XCTAssertTrue(info.usesTCP)
        XCTAssertEqual(DebugLaunchPlanner.adapterArguments(info, variables: variables, port: 4711),
                       ["--port", "4711", "/p/a.rb", "--dir=/p"])
        XCTAssertEqual(DebugLaunchPlanner.adapterArguments(info, variables: variables, port: nil),
                       ["--port", "${port}", "/p/a.rb", "--dir=/p"])
    }

    func testLaunchUsesPackTemplateAndLaunchJson() async throws {
        let python = try XCTUnwrap(LanguagePackStore.shared.pack(forLanguageId: "python"))
        let found = await DebuggerRegistry().debuggerFor(language: "python")
        let adapter = try XCTUnwrap(found)
        let context = LaunchContext(variables: TaskVariables(file: "/p/main.py", workspace: "/p"), environment: [:])

        let plain = DebugLaunchPlanner.resolveLaunch(adapter: adapter, pack: python, configurations: [], context: context)
        XCTAssertEqual(plain.request, "launch")
        XCTAssertEqual(plain.type, "debugpy")
        XCTAssertEqual(plain.arguments["program"], .string("/p/main.py"))
        XCTAssertEqual(plain.arguments["cwd"], .string("/p"))

        let configuration = LaunchConfiguration(name: "Module", type: "python", properties: [
            "program": .string("${workspaceFolder}/pkg/main.py"),
            "args": .array([.string("--verbose")]),
        ])
        let custom = DebugLaunchPlanner.resolveLaunch(adapter: adapter, pack: python, configurations: [configuration], context: context)
        XCTAssertEqual(custom.name, "Module")
        XCTAssertEqual(custom.configurationName, "Module")
        XCTAssertEqual(custom.arguments["program"], .string("/p/pkg/main.py"))
        XCTAssertEqual(custom.arguments["args"], .array([.string("--verbose")]))
        XCTAssertEqual(custom.arguments["cwd"], .string("/p"))
    }

    func testLaunchWithoutPackRunsTheFile() async throws {
        let found = await DebuggerRegistry().debuggerFor(language: "python")
        let adapter = try XCTUnwrap(found)
        let context = LaunchContext(variables: TaskVariables(file: "/p/main.py", workspace: "/p"), environment: [:])
        let launch = DebugLaunchPlanner.resolveLaunch(adapter: adapter, pack: nil, configurations: [], context: context)
        XCTAssertEqual(launch.request, "launch")
        XCTAssertEqual(launch.arguments["program"], .string("/p/main.py"))
        XCTAssertEqual(launch.arguments["cwd"], .string("/p"))
        XCTAssertEqual(launch.arguments["stopOnEntry"], .bool(false))
    }

    func testAttachConfigurationBecomesAnAttachRequest() async throws {
        let ruby = try XCTUnwrap(LanguagePackStore.shared.pack(forLanguageId: "ruby"))
        let found = await DebuggerRegistry().debuggerFor(language: "ruby")
        let adapter = try XCTUnwrap(found)
        let context = LaunchContext(variables: TaskVariables(file: "/p/a.rb", workspace: "/p"), environment: [:])
        let launch = DebugLaunchPlanner.resolveLaunch(adapter: adapter, pack: ruby, configurations: [], context: context)
        XCTAssertEqual(launch.request, "attach")
        XCTAssertEqual(launch.type, "rdbg")
        XCTAssertEqual(launch.arguments["localfs"], .bool(true))
    }

    func testStartFailureCarriesTheInstallHint() throws {
        let info = DebuggerInfo(name: "gdb", executable: "gdb", languages: [], args: [], env: nil, install: "install GDB 14")
        for error in [DAPError.debuggerCrashed, DAPError.timeout] {
            let failure = try XCTUnwrap(DebugLaunchPlanner.startFailure(error, adapter: info) as? DAPError)
            guard case .adapterUnavailable(let name, let hint) = failure else { return XCTFail("\(failure)") }
            XCTAssertEqual(name, "gdb")
            XCTAssertEqual(hint, "install GDB 14")
            XCTAssertTrue(failure.localizedDescription.contains("install GDB 14"))
        }
        let other = DebugLaunchPlanner.startFailure(DAPError.requestFailed("nope"), adapter: info)
        XCTAssertEqual(other.localizedDescription, "Debugger request failed: nope")
    }
}

final class ExceptionBreakpointSettingsTests: XCTestCase {
    private func filters() throws -> [DAPExceptionBreakpointFilter] {
        let json = #"""
        [{"filter": "raised", "label": "Raised Exceptions", "default": false},
         {"filter": "uncaught", "label": "Uncaught Exceptions", "default": true},
         {"filter": "userUnhandled", "label": "User-Uncaught Exceptions"}]
        """#
        return try JSONDecoder().decode([DAPExceptionBreakpointFilter].self, from: Data(json.utf8))
    }

    func testAdapterDefaultsApplyUntilTheUserChooses() throws {
        let available = try filters()
        XCTAssertEqual(ExceptionBreakpointSettings.effective(available: available, chosen: nil), ["uncaught"])
    }

    func testChoiceIsFilteredToWhatTheAdapterOffersInItsOrder() throws {
        let available = try filters()
        XCTAssertEqual(ExceptionBreakpointSettings.effective(available: available, chosen: ["userUnhandled", "raised", "gone"]),
                       ["raised", "userUnhandled"])
        XCTAssertEqual(ExceptionBreakpointSettings.effective(available: available, chosen: []), [])
    }

    func testChoiceIsRememberedPerAdapter() throws {
        let suite = "ExceptionBreakpointSettingsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(ExceptionBreakpointSettings.chosen(adapter: "debugpy", defaults: defaults))
        ExceptionBreakpointSettings.save(["raised"], adapter: "debugpy", defaults: defaults)
        XCTAssertEqual(ExceptionBreakpointSettings.chosen(adapter: "debugpy", defaults: defaults), ["raised"])
        XCTAssertNil(ExceptionBreakpointSettings.chosen(adapter: "gdb", defaults: defaults))
        ExceptionBreakpointSettings.save([], adapter: "debugpy", defaults: defaults)
        XCTAssertEqual(ExceptionBreakpointSettings.chosen(adapter: "debugpy", defaults: defaults), [])
    }

    func testFiltersAreIdentifiableByTheirId() throws {
        XCTAssertEqual(try filters().map { $0.id }, ["raised", "uncaught", "userUnhandled"])
    }
}

final class InlineValuesTests: XCTestCase {
    private let source = [
        "func f() {",
        "    let total = count + counter",
        "    print(total, total)",
        "    let x1 = 0x1f // count",
        "",
    ]
    private let variables: [(name: String, value: String)] = [
        (name: "count", value: "3"), (name: "total", value: "7"), (name: "x1", value: "0"), (name: "f", value: "fn"),
    ]

    func testValuesAtTheEndOfLinesThatUseVariables() {
        let values = InlineValues.compute(lines: source, range: 0..<5, variables: variables)
        XCTAssertEqual(values, [
            InlineValue(line: 0, text: "f = fn"),
            InlineValue(line: 1, text: "total = 7, count = 3"),
            InlineValue(line: 2, text: "total = 7"),
            InlineValue(line: 3, text: "x1 = 0, count = 3"),
        ])
    }

    func testOnlyTheRequestedLinesAreUsed() {
        XCTAssertEqual(InlineValues.compute(lines: source, range: 1..<2, variables: variables).map { $0.line }, [1])
        XCTAssertEqual(InlineValues.compute(lines: source, range: 3..<40, variables: variables).map { $0.line }, [3])
        XCTAssertEqual(InlineValues.compute(lines: source, range: 0..<0, variables: variables), [])
    }

    func testWholeIdentifiersOnly() {
        let values = InlineValues.compute(lines: ["counter = 0x1f + 12count"], range: 0..<1,
                                          variables: [(name: "count", value: "1"), (name: "f", value: "2"), (name: "x1f", value: "3")])
        XCTAssertEqual(values, [])
    }

    func testNoVariablesNoValues() {
        XCTAssertEqual(InlineValues.compute(lines: source, range: 0..<5, variables: []), [])
    }

    func testTheFirstVariableOfANameWins() {
        let values = InlineValues.compute(lines: ["a"], range: 0..<1, variables: [(name: "a", value: "local"), (name: "a", value: "global")])
        XCTAssertEqual(values, [InlineValue(line: 0, text: "a = local")])
    }

    func testLongAndMultilineValuesAreShortened() {
        let values = InlineValues.compute(lines: ["a b"], range: 0..<1,
                                          variables: [(name: "a", value: "abcdefgh"), (name: "b", value: "x\ny")],
                                          maxValueLength: 5)
        XCTAssertEqual(values, [InlineValue(line: 0, text: "a = abcde…, b = x y")])
    }

    func testIdentifiers() {
        XCTAssertEqual(InlineValues.identifiers(in: "a_b 12 x1 0x1f é_ü (self.value)"), ["a_b", "x1", "é_ü", "self", "value"])
        XCTAssertEqual(InlineValues.identifiers(in: ""), [])
    }
}
