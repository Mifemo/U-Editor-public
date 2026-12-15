import Foundation
#if os(macOS)
import Darwin

/// A live PTY-backed shell session. Spawns a real interactive shell
/// (default `$SHELL` or `/bin/zsh`) attached to a pseudo-terminal,
/// streams its output, and forwards input bytes written by the UI.
///
/// The session is observable from SwiftUI via the published `output`
/// (raw bytes accumulated so far) and `isRunning` flag.
@MainActor
public final class PTYSession: ObservableObject {
    @Published public private(set) var output: String = ""
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var lastExitCode: Int32? = nil

    private var masterFD: Int32 = -1
    private var process: Process?
    private var readSource: DispatchSourceRead?
    private let readQueue = DispatchQueue(label: "com.ueditor.pty.read", qos: .userInitiated)
    private var workingDirectory: String?

    public init(workingDirectory: String? = nil) {
        self.workingDirectory = workingDirectory
    }

    deinit {
        // Force-close FDs synchronously; cannot use MainActor here.
        if masterFD >= 0 { close(masterFD) }
    }

    /// Start the shell. Safe to call once per session.
    public func start(shellPath: String? = nil, rows: UInt16 = 30, columns: UInt16 = 100) throws {
        guard !isRunning else { return }

        var master: Int32 = -1
        var slave: Int32 = -1
        var size = winsize(ws_row: rows, ws_col: columns, ws_xpixel: 0, ws_ypixel: 0)

        guard openpty(&master, &slave, nil, nil, &size) == 0 else {
            throw PTYSessionError.failedToOpenPTY(errno: errno)
        }

        // Non-blocking reads on the master side.
        let flags = fcntl(master, F_GETFL, 0)
        if flags == -1 || fcntl(master, F_SETFL, flags | O_NONBLOCK) == -1 {
            close(master); close(slave)
            throw PTYSessionError.failedToConfigurePTY(errno: errno)
        }

        let shell = shellPath
            ?? ProcessInfo.processInfo.environment["SHELL"]
            ?? "/bin/zsh"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // -i: interactive; -l: login (loads profile). Keep both so the
        // user sees their normal prompt and PATH.
        process.arguments = ["-i", "-l"]

        if let wd = workingDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: wd)
        }

        // Environment: ensure TERM is set so ncurses-style tools work,
        // but bias toward a simple terminal since we don't implement
        // a full VT100 (no cursor positioning, no screen buffer).
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = env["TERM"] ?? "xterm-256color"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        process.environment = env

        // Slave FD becomes the child's stdio. `closeOnDealloc: true`
        // lets the FileHandle own the fd lifecycle in the parent.
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle

        let onExit: @Sendable (Process) -> Void = { [weak self] proc in
            Task { @MainActor [weak self] in
                self?.handleProcessExit(code: proc.terminationStatus)
            }
        }
        process.terminationHandler = onExit

        do {
            try process.run()
        } catch {
            close(master)
            throw PTYSessionError.launchFailed(error)
        }

        self.masterFD = master
        self.process = process
        self.isRunning = true

        startReadLoop(masterFD: master)
    }

    /// Send bytes to the shell (typically a command followed by "\n",
    /// or a single keystroke).
    public func write(_ text: String) {
        guard isRunning, masterFD >= 0 else { return }
        guard let data = text.data(using: .utf8) else { return }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var remaining = raw.count
            var cursor = base
            var retries = 0
            while remaining > 0 {
                let written = Darwin.write(masterFD, cursor, remaining)
                if written <= 0 {
                    // EAGAIN means the kernel buffer is full (e.g. a large paste). Retry briefly with
                    // short sleeps instead of silently dropping the rest; give up after ~2 s.
                    if (errno == EAGAIN || errno == EINTR) && retries < 2000 {
                        retries += 1
                        usleep(1000)
                        continue
                    }
                    return
                }
                remaining -= written
                cursor = cursor.advanced(by: written)
            }
        }
    }

    /// Send SIGINT to the shell's foreground process group.
    public func interrupt() {
        guard let process = process else { return }
        process.interrupt()
    }

    /// Stop the shell.
    public func terminate() {
        process?.terminate()
        cleanup()
    }

    /// Clear the displayed output buffer (does not affect the shell).
    public func clear() {
        output = ""
    }

    // MARK: - Private

    private func startReadLoop(masterFD: Int32) {
        let source = DispatchSource.makeReadSource(fileDescriptor: masterFD, queue: readQueue)
        let bufferSize = 4096
        // Only touched from `readQueue` (serial), so the non-Sendable decoder is safe here.
        let decoder = UTF8StreamDecoder()

        source.setEventHandler { [weak self, weak source] in
            guard let self = self else { return }
            var buffer = [UInt8](repeating: 0, count: bufferSize)
            let n = buffer.withUnsafeMutableBufferPointer { bp -> Int in
                guard let base = bp.baseAddress else { return -1 }
                return Darwin.read(masterFD, base, bufferSize)
            }
            if n > 0 {
                let chunk = decoder.decode(Array(buffer[0..<n]))
                if !chunk.isEmpty {
                    Task { @MainActor in
                        self.appendOutput(chunk)
                    }
                }
            } else if n == 0 {
                source?.cancel()
            } else if errno != EAGAIN, errno != EINTR {
                source?.cancel()
            }
        }

        source.setCancelHandler { [weak self] in
            Task { @MainActor in
                self?.cleanup()
            }
        }

        source.resume()
        self.readSource = source
    }

    private func appendOutput(_ text: String) {
        // Cap the in-memory buffer so a chatty process doesn't blow up
        // SwiftUI render times. 256K is enough for normal sessions.
        let limit = 256_000
        if output.count + text.count > limit {
            let overflow = output.count + text.count - limit
            output.removeFirst(min(overflow, output.count))
        }
        output.append(text)
    }

    private func handleProcessExit(code: Int32) {
        lastExitCode = code
        isRunning = false
        // Do not cancel the read source here: output written just before exit may still be queued in the PTY.
        // The source cancels itself when the master side reports EOF/EIO after the slave closes.
    }

    private func cleanup() {
        if let source = readSource {
            if !source.isCancelled { source.cancel() }
            readSource = nil
        }
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }
        isRunning = false
    }
}

/// Errors of a PTY shell session.
public enum PTYSessionError: LocalizedError, Sendable {
    case failedToOpenPTY(errno: Int32)
    case failedToConfigurePTY(errno: Int32)
    case launchFailed(Error)

    public var errorDescription: String? {
        switch self {
        case .failedToOpenPTY(let e):
            return "openpty failed (errno \(e))"
        case .failedToConfigurePTY(let e):
            return "Failed to configure PTY (errno \(e))"
        case .launchFailed(let err):
            return "Failed to launch shell: \(err.localizedDescription)"
        }
    }
}

#else

/// No-op stub on platforms without PTY support (iPadOS).
@MainActor
public final class PTYSession: ObservableObject {
    @Published public private(set) var output: String = ""
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var lastExitCode: Int32? = nil

    public init(workingDirectory: String? = nil) {}
    public func start(shellPath: String? = nil, rows: UInt16 = 30, columns: UInt16 = 100) throws {}
    public func write(_ text: String) {}
    public func interrupt() {}
    public func terminate() {}
    public func clear() { output = "" }
}

/// Stub error type for non-macOS builds.
public enum PTYSessionError: LocalizedError, Sendable {
    case unsupportedPlatform
    public var errorDescription: String? { "PTY not supported on this platform" }
}

#endif
