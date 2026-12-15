import Foundation
import LanguageKit

// MARK: - DAP Protocol Models

/// DAP envelope (`seq`, `type` = request/response/event, command/event name, body).
struct DAPProtocolMessage: Codable {
    let seq: Int?
    let type: String
    let event: String?
    let command: String?
    let arguments: AnyCodable?
    let body: AnyCodable?
    let success: Bool?
    let message: String?
    let request_seq: Int?
}

/// Features the debug adapter reports after `initialize`.
struct DAPCapabilities: Codable, Sendable {
    let supportsConfigurationDoneRequest: Bool?
    let supportsFunctionBreakpoints: Bool?
    let supportsConditionalBreakpoints: Bool?
    let supportsHitConditionalBreakpoints: Bool?
    let supportsEvaluateForHovers: Bool?
    let exceptionBreakpointFilters: [DAPExceptionBreakpointFilter]?
    let supportsStepBack: Bool?
    let supportsSetVariable: Bool?
    let supportsRestartFrame: Bool?
    let supportsGotoTargetsRequest: Bool?
    let supportsStepInTargetsRequest: Bool?
    let supportsCompletionsRequest: Bool?
    let completionTriggerCharacters: [String]?
    let supportsModulesRequest: Bool?
    let supportedChecksumAlgorithms: [String]?
    let supportsRestartRequest: Bool?
    let supportsExceptionOptions: Bool?
    let supportsValueFormattingOptions: Bool?
    let supportsExceptionInfoRequest: Bool?
    let supportTerminateDebuggee: Bool?
    let supportSuspendDebuggee: Bool?
    let supportsDelayedStackTraceLoading: Bool?
    let supportsLoadedSourcesRequest: Bool?
    let supportsLogPoints: Bool?
    let supportsTerminateThreadsRequest: Bool?
    let supportsSetExpression: Bool?
    let supportsTerminate: Bool?
    let supportsDataBreakpoints: Bool?
    let supportsReadMemoryRequest: Bool?
    let supportsWriteMemoryRequest: Bool?
    let supportsDisassembleRequest: Bool?
    let supportsCancelRequest: Bool?
    let supportsBreakpointLocationsRequest: Bool?
}

/// An exception filter the adapter offers (e.g. "all exceptions").
struct DAPExceptionBreakpointFilter: Codable, Sendable {
    let filter: String
    let label: String
    let description: String?
    let `default`: Bool?
    let supportsCondition: Bool?
    let conditionDescription: String?
}

extension DAPExceptionBreakpointFilter: Identifiable {
    var id: String { filter }
}

// MARK: - Breakpoints

/// A breakpoint and whether the adapter verified it.
struct Breakpoint: Codable, Sendable, Identifiable {
    let id: UUID = UUID()
    let verified: Bool
    let line: Int?
    let column: Int?
    let endLine: Int?
    let endColumn: Int?
    let source: DAPSource?
    let reason: String?
    let message: String?
    let instructionReference: String?

    /// Maps Swift property names to their serialized (JSON) keys.
    enum CodingKeys: String, CodingKey {
        case verified, line, column, endLine, endColumn, source, reason, message, instructionReference
    }
}

/// A source file reference (name, path, source reference).
struct DAPSource: Codable, Sendable {
    let name: String?
    let path: String?
    let sourceReference: Int?
    let presentationHint: String?
    let origin: String?
    let sources: [DAPSource]?
    let adapterData: AnyCodable?
    let checksums: [DAPChecksum]?
}

/// File checksum used by adapters to detect stale sources.
struct DAPChecksum: Codable, Sendable {
    let algorithm: String
    let checksum: String
}

/// A line breakpoint request (line, optional condition and hit condition).
struct SourceBreakpoint: Codable, Sendable {
    let line: Int
    let column: Int?
    let condition: String?
    let hitCondition: String?
    let logMessage: String?
}

/// A breakpoint on a function name.
struct FunctionBreakpoint: Codable, Sendable {
    let name: String
    let condition: String?
    let hitCondition: String?
}

// MARK: - Stack Trace

/// Result of `stackTrace`: frames plus the total frame count.
struct StackTrace: Codable, Sendable {
    let stackFrames: [StackFrame]
    let totalFrames: Int?
}

/// One call stack frame (name, source, line, column).
struct StackFrame: Codable, Sendable, Identifiable {
    let id: Int
    let name: String
    let source: DAPSource?
    let line: Int
    let column: Int?
    let endLine: Int?
    let endColumn: Int?
    let instructionPointerReference: String?
    let moduleId: AnyCodable?
    let presentationHint: String?
    let locals: [Variable]?
    let args: [Variable]?
}

/// A variable name/value/type with an optional child reference.
struct Variable: Codable, Sendable, Identifiable {
    /// Not part of the protocol (names are unique within one scope or parent variable).
    var id: String { evaluateName ?? name }
    let name: String
    let value: String
    let type: String?
    let presentationHint: PresentationHint?
    let evaluateName: String?
    let variablesReference: Int?
    let namedVariables: Int?
    let indexedVariables: Int?
    let memoryReference: String?
}

/// Hints on how to render a variable (kind, visibility).
struct PresentationHint: Codable, Sendable {
    let kind: String?
    let attributes: [String]?
    let visibility: String?
}

// MARK: - Threads

/// A debuggee thread (id and name).
struct Thread: Codable, Sendable, Identifiable {
    let id: Int
    let name: String
}

// MARK: - Execution State

/// Execution state of the debuggee (running, stopped, ...).
enum ExecutionState: Sendable {
    case stopped(reason: String, threadId: Int, text: String?)
    case running
    case terminated(exitCode: Int?)
    case disconnected
}

// MARK: - Debugger Registry

/// Describes a debug adapter: name, executable and arguments.
struct DebuggerInfo: Sendable, Equatable {
    let name: String
    let executable: String
    let languages: [String]
    /// May contain task variables (`${file}`, `${workspace}`, ...) and `${port}`.
    let args: [String]
    let env: [String: String]?
    /// The adapter's type as launch.json names it (`debugpy`, `lldb-dap`, `gdb`, `pwa-node`).
    var adapterType: String? = nil
    /// What to install when the executable is missing.
    var install: String? = nil
    /// Registered adapters of one language are tried in ascending priority, then by name.
    var priority = 0

    /// True for adapters that are a TCP server (`${port}` in the arguments) instead of speaking over stdin/stdout.
    var usesTCP: Bool { args.contains { $0.contains("${port}") } }
}

/// Registry mapping language ids to the debug adapters that serve them.
actor DebuggerRegistry {
    /// Shared instance, so `registerDebugger` takes effect for sessions.
    static let shared = DebuggerRegistry()

    /// Registered adapters, keyed by adapter name. Only real Debug Adapter Protocol servers are listed.
    private var debuggers: [String: DebuggerInfo] = [
        // LLDB's DAP server ships with recent Xcode and LLVM toolchains (found through `xcrun -f lldb-dap`).
        "lldb-dap": DebuggerInfo(
            name: "lldb-dap",
            executable: "lldb-dap",
            languages: ["c", "cpp", "objc", "swift", "rust"],
            args: [],
            env: nil,
            adapterType: "lldb-dap",
            install: "xcode-select --install  (Xcode 16+ ships lldb-dap) or brew install llvm"
        ),
        "debugpy": DebuggerInfo(
            name: "debugpy",
            executable: "python3",
            languages: ["python"],
            args: ["-m", "debugpy.adapter"],
            env: nil,
            adapterType: "debugpy",
            install: "python3 -m pip install debugpy"
        ),
        // Delve only serves DAP over TCP.
        "delve": DebuggerInfo(
            name: "delve",
            executable: "dlv",
            languages: ["go"],
            args: ["dap", "--listen=127.0.0.1:${port}"],
            env: nil,
            adapterType: "go",
            install: "brew install delve"
        ),
        // CodeLLDB: LLDB with Rust and C++ pretty printers; a launch.json configuration of type `codelldb` picks it.
        "codelldb": DebuggerInfo(
            name: "codelldb",
            executable: "codelldb",
            languages: ["rust", "c", "cpp"],
            args: ["--port", "${port}"],
            env: nil,
            adapterType: "codelldb",
            install: "get the CodeLLDB adapter (github.com/vadimcn/codelldb/releases) and put codelldb on PATH",
            priority: 5
        ),
        // GDB 14+ speaks DAP on stdin/stdout. Fallback when lldb-dap is not installed.
        "gdb": DebuggerInfo(
            name: "gdb",
            executable: "gdb",
            languages: ["c", "cpp", "fortran", "pascal", "cobol"],
            args: ["-i", "dap"],
            env: nil,
            adapterType: "gdb",
            install: "GDB 14 or newer: brew install gdb (not for Apple Silicon) or sudo apt install gdb",
            priority: 9
        ),
    ]

    /// The adapter to try first for `language`, if any.
    func debuggerFor(language: String) -> DebuggerInfo? {
        candidates(for: language).first
    }

    /// Every adapter that serves `language`, best first: the language pack's `dap` section (the data driven
    /// choice), then the registered adapters by priority. An adapter with the same executable and arguments as an
    /// earlier one is left out. Whether an executable is installed is checked when the session starts.
    func candidates(for language: String) -> [DebuggerInfo] {
        var result: [DebuggerInfo] = []
        func add(_ info: DebuggerInfo) {
            if result.contains(where: { $0.executable == info.executable && $0.args == info.args }) { return }
            result.append(info)
        }
        if let dap = LanguagePackStore.shared.pack(forLanguageId: language)?.dap {
            add(DebuggerInfo(name: dap.type ?? dap.cmd, executable: dap.cmd, languages: [language], args: dap.args,
                             env: nil, adapterType: dap.type, install: dap.install?.current))
        }
        let registered = debuggers.values.filter { $0.languages.contains(language) }
        for info in registered.sorted(by: { $0.priority != $1.priority ? $0.priority < $1.priority : $0.name < $1.name }) {
            add(info)
        }
        return result
    }

    /// All registered adapters keyed by language.
    func allDebuggers() -> [String: DebuggerInfo] {
        debuggers
    }

    /// Registers `info` as the adapter for each language in `languages`.
    func registerDebugger(_ info: DebuggerInfo, for languages: [String]) {
        let registered = DebuggerInfo(
            name: info.name,
            executable: info.executable,
            languages: languages,
            args: info.args,
            env: info.env,
            adapterType: info.adapterType,
            install: info.install,
            priority: info.priority
        )
        debuggers[registered.name] = registered
    }
}
