import Foundation
import Darwin

#if os(macOS)
import os

/// Represents a single line of terminal output with parsed ANSI attributes
struct TerminalLine: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let attributes: [ANSIAttribute]
    let timestamp: Date
    var isError: Bool = false
    var sourceLocation: SourceLocation? = nil

    init(text: String, attributes: [ANSIAttribute] = [], timestamp: Date = Date()) {
        self.id = UUID()
        self.text = text
        self.attributes = attributes
        self.timestamp = timestamp
    }
}

/// Source location for error linking (file, line, column)
struct SourceLocation: Equatable, Sendable {
    let fileURL: URL
    let lineNumber: Int
    let columnNumber: Int?
}

/// Status of a running process
enum ProcessStatus: Equatable, Sendable {
    case idle
    case running
    case stopped
    case exited(Int32)  // exit code
    case failed(Error)

    static func == (lhs: ProcessStatus, rhs: ProcessStatus) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.running, .running), (.stopped, .stopped):
            return true
        case (.exited(let lhsCode), .exited(let rhsCode)):
            return lhsCode == rhsCode
        case (.failed(let lhsError), .failed(let rhsError)):
            return lhsError.localizedDescription == rhsError.localizedDescription
        default:
            return false
        }
    }
}

/// The launched process id, readable without awaiting the actor (to stop the program while the app quits).
final class ProcessIDBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int32 = 0
    var pid: Int32 {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); value = newValue; lock.unlock() }
    }
}

/// Main process runner with PTY support
actor ProcessRunner {
    private let logger = OSLog(subsystem: "com.u-editor.terminal", category: "ProcessRunner")
    nonisolated let processID = ProcessIDBox()
    private var ptyManager: PTYManager
    private var process: Process?
    private var masterFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    /// Keeps multi-byte characters that are split across two PTY reads intact.
    private let decoder = UTF8StreamDecoder()
    /// Set once the exit callbacks fired, so a manual `terminate()` still reports exactly one exit.
    private var exitReported = false
    private let workingDirectory: URL
    private var outputLines: [TerminalLine] = []
    private var isRunning = false

    private var lineCallbacks: [@Sendable (TerminalLine) -> Void] = []
    private var exitCallbacks: [@Sendable (Int32) -> Void] = []
    private var errorCallbacks: [@Sendable (Error) -> Void] = []

    init(workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) {
        self.ptyManager = PTYManager()
        self.workingDirectory = workingDirectory
    }

    func launch(
        command: String,
        arguments: [String] = [],
        environment: [String: String]? = nil
    ) async throws {
        guard !isRunning else {
            throw ProcessRunnerError.alreadyRunning
        }

        do {
            exitReported = false
            masterFD = try ptyManager.openPTY()

            let process = Process()
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = arguments
            process.currentDirectoryURL = workingDirectory

            if let env = environment {
                var fullEnv = ProcessInfo.processInfo.environment
                fullEnv.merge(env) { _, new in new }
                process.environment = fullEnv
            }

            let slaveFileHandle = FileHandle(fileDescriptor: ptyManager.slaveFD, closeOnDealloc: true)
            process.standardInput = slaveFileHandle
            process.standardOutput = slaveFileHandle
            process.standardError = slaveFileHandle

            // Exit is observed through this child's own termination handler. (The previous SIGCHLD +
            // `waitpid(-1)` approach reaped *any* child process of the app, stealing exit statuses from git,
            // LSP servers and other `Process` instances.)
            process.terminationHandler = { [weak self] finished in
                let code = finished.terminationStatus
                Task { await self?.handleChildExit(code: code) }
            }

            try process.run()
            self.process = process
            self.isRunning = true
            processID.pid = process.processIdentifier

            os_log("Process launched: %{public}@", log: logger, type: .info, command)

            signal(SIGPIPE, SIG_IGN)  // a closed PTY must not kill the app
            setupReadSource()
        } catch {
            masterFD = -1
            isRunning = false
            os_log("Failed to launch process: %{public}@", log: logger, type: .error, error.localizedDescription)
            throw error
        }
    }

    func sendInput(_ text: String) async throws {
        guard isRunning else {
            throw ProcessRunnerError.notRunning
        }

        guard let data = text.data(using: .utf8) else {
            throw ProcessRunnerError.encodingError
        }

        try await ptyManager.write(data, toFD: masterFD)
    }

    /// Sends SIGTERM right away, without waiting for the actor (the app is quitting or the window closing).
    nonisolated func terminateImmediately() {
        let pid = processID.pid
        if pid > 0 { Darwin.kill(pid, SIGTERM) }
    }

    func terminate() async {
        if isRunning, let process = process {
            process.terminate()
            isRunning = false
        }
        await cleanup()
    }

    func kill() async {
        if isRunning, let process = process {
            Darwin.kill(process.processIdentifier, SIGKILL)
            isRunning = false
        }
        await cleanup()
    }

    func onLine(_ callback: @escaping @Sendable (TerminalLine) -> Void) {
        lineCallbacks.append(callback)
    }

    func onExit(_ callback: @escaping @Sendable (Int32) -> Void) {
        exitCallbacks.append(callback)
    }

    func onError(_ callback: @escaping @Sendable (Error) -> Void) {
        errorCallbacks.append(callback)
    }

    func getLines() -> [TerminalLine] {
        Array(outputLines)
    }

    func clearLines() {
        outputLines.removeAll()
    }

    // MARK: - Private

    private func setupReadSource() {
        let readSource = DispatchSource.makeReadSource(fileDescriptor: masterFD, queue: .global(qos: .userInitiated))
        readSource.setEventHandler { [weak self] in
            Task {
                await self?.readAvailableData()
            }
        }
        readSource.setCancelHandler { [weak self] in
            Task {
                await self?.cleanup()
            }
        }
        readSource.resume()
        self.readSource = readSource
    }

    private func readAvailableData() async {
        var buffer = [UInt8](repeating: 0, count: 4096)

        while masterFD >= 0 {
            let bytesRead = Darwin.read(masterFD, &buffer, buffer.count)

            if bytesRead < 0 {
                if errno != EAGAIN {
                    os_log("Read error: %{public}@", log: logger, type: .error, "\(errno)")
                }
                break
            }

            if bytesRead == 0 {
                break  // EOF
            }

            publish(decoder.decode(Array(buffer[0..<bytesRead])))
        }
    }

    /// Appends decoded PTY output to the history and notifies the line callbacks.
    private func publish(_ output: String) {
        guard !output.isEmpty else { return }
        let line = TerminalLine(text: output, attributes: [])
        outputLines.append(line)
        for callback in lineCallbacks {
            callback(line)
        }
    }

    private func handleChildExit(code: Int32) async {
        guard !exitReported else { return }
        exitReported = true

        // Collect output that is still buffered in the PTY before tearing it down.
        await readAvailableData()
        publish(decoder.flush())

        isRunning = false
        // The id may be reused by another process from now on.
        processID.pid = 0
        os_log("Process exited with code: %d", log: logger, type: .info, code)

        for callback in exitCallbacks {
            callback(code)
        }

        await cleanup()
    }

    private func cleanup() async {
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }

        readSource?.cancel()
        readSource = nil

        isRunning = false
    }

    deinit {
        if masterFD >= 0 {
            close(masterFD)
        }
    }
}

/// Errors of `ProcessRunner`.
enum ProcessRunnerError: LocalizedError, Sendable {
    case alreadyRunning
    case notRunning
    case encodingError
    case ptyError(String)
    case readError(Int32)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "Process is already running"
        case .notRunning:
            return "Process is not running"
        case .encodingError:
            return "Failed to encode input"
        case .ptyError(let message):
            return "PTY error: \(message)"
        case .readError(let errno):
            return "Read error: \(errno)"
        }
    }
}
#else
/// Stub for non-macOS builds.
actor ProcessRunner {
    init(workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)) {}
    func launch(command: String, arguments: [String] = [], environment: [String: String]? = nil) async throws {}
    func sendInput(_ text: String) async throws {}
    func terminate() async {}
    nonisolated func terminateImmediately() {}
    func kill() async {}
    func onLine(_ callback: @escaping @Sendable (TerminalLine) -> Void) {}
    func onExit(_ callback: @escaping @Sendable (Int32) -> Void) {}
    func onError(_ callback: @escaping @Sendable (Error) -> Void) {}
    func getLines() -> [TerminalLine] { [] }
    func clearLines() {}
}
#endif
