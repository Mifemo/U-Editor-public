import Foundation

/// The outcome of one external tool run.
public struct ToolResult: Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool
    /// Set when the process could not be started (the executable vanished, no permission…).
    public var launchError: String?

    public init(exitCode: Int32, stdout: String = "", stderr: String = "", timedOut: Bool = false,
                launchError: String? = nil) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
        self.launchError = launchError
    }

    /// Standard output followed by standard error, one line each, for parsing with a `ProblemMatcher`.
    public var combinedOutput: String {
        if stdout.isEmpty { return stderr }
        if stderr.isEmpty { return stdout }
        return stdout.hasSuffix("\n") ? stdout + stderr : stdout + "\n" + stderr
    }
}

/// Runs an external tool to completion and collects its output (lint, doctor and CLI runs). Foundation only. The
/// call blocks, so run it off the main thread.
public enum ToolRunner {
    /// Collects the two output streams from background threads.
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var out = Data()
        private var err = Data()

        func setOut(_ data: Data) { lock.lock(); out = data; lock.unlock() }
        func setErr(_ data: Data) { lock.lock(); err = data; lock.unlock() }
        func snapshot() -> (out: Data, err: Data) {
            lock.lock()
            defer { lock.unlock() }
            return (out, err)
        }
    }

    /// The environment of this process with the folders where package managers install tools added to PATH, so a
    /// tool that starts other tools (`npx` → `node`) finds them even when the app was started from the Finder.
    public static func environment(adding extra: [String: String] = [:]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let current = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var folders = current
        for folder in ToolProbe.defaultExtraDirectories where !folders.contains(folder) { folders.append(folder) }
        environment["PATH"] = folders.joined(separator: ":")
        for (key, value) in extra { environment[key] = value }
        return environment
    }

    /// Writing to a tool that exits without reading its input must fail with an error instead of killing us.
    private static let ignoreBrokenPipes: Void = {
        _ = signal(SIGPIPE, SIG_IGN)
    }()

    /// Runs `executable` with `arguments` (no shell involved) and waits at most `timeout` seconds; a process that is
    /// still running then is terminated and the result says `timedOut`. Standard input is `input` (empty when nil).
    public static func run(executable: String, arguments: [String], workingDirectory: String? = nil,
                           input: String? = nil, environment extra: [String: String] = [:],
                           timeout: TimeInterval = 30) -> ToolResult {
        _ = ignoreBrokenPipes
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory, !workingDirectory.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }
        process.environment = environment(adding: extra)
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        let inPipe = Pipe()
        if input == nil {
            process.standardInput = FileHandle.nullDevice
        } else {
            process.standardInput = inPipe
        }

        do {
            try process.run()
        } catch {
            return ToolResult(exitCode: -1, launchError: error.localizedDescription)
        }

        if let input {
            // On its own thread: a tool may fill its output pipe before it has read all of its input.
            let inHandle = inPipe.fileHandleForWriting
            let data = Data(input.utf8)
            DispatchQueue.global(qos: .userInitiated).async {
                try? inHandle.write(contentsOf: data)
                try? inHandle.close()
            }
        }
        let collector = Collector()
        let group = DispatchGroup()
        let outHandle = outPipe.fileHandleForReading
        let errHandle = errPipe.fileHandleForReading
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            collector.setOut(outHandle.readDataToEndOfFile())
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            collector.setErr(errHandle.readDataToEndOfFile())
            group.leave()
        }

        var timedOut = false
        if group.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            // The pipes close with the process; a grandchild that keeps them open must not hang the caller.
            _ = group.wait(timeout: .now() + 2)
            // A tool that ignores SIGTERM must not hold the caller either.
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        process.waitUntilExit()
        let data = collector.snapshot()
        return ToolResult(exitCode: process.terminationStatus,
                          stdout: String(decoding: data.out, as: UTF8.self),
                          stderr: String(decoding: data.err, as: UTF8.self),
                          timedOut: timedOut)
    }
}
