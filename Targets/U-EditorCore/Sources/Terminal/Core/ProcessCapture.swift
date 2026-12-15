import Foundation

/// Thread-safe holder used to hand `Data` from a reader thread back to the caller.
private final class DataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ newValue: Data) {
        lock.lock(); data = newValue; lock.unlock()
    }

    func get() -> Data {
        lock.lock(); defer { lock.unlock() }
        return data
    }
}

/// Runs a configured `Process` to completion and captures stdout and stderr without deadlocking.
///
/// Reading one pipe to EOF while the child fills the other (or calling `waitUntilExit()` before draining)
/// blocks the child once a pipe buffer (~64 KiB) is full. This helper drains both pipes concurrently on
/// background threads and only then waits for the exit status. It also keeps the blocking work off the
/// Swift concurrency cooperative pool.
enum ProcessCapture {
    /// Captured stdout, stderr and exit status.
    struct Result: Sendable {
        let stdout: Data
        let stderr: Data
        let status: Int32
    }

    /// Launches `process` (its `standardOutput`/`standardError` are replaced) and suspends until it exits.
    /// - Throws: whatever `Process.run()` throws if the executable cannot be launched.
    static func run(_ process: Process) async throws -> Result {
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let outBox = DataBox()
                let errBox = DataBox()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outBox.set(outPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errBox.set(errPipe.fileHandleForReading.readDataToEndOfFile())
                    group.leave()
                }

                group.wait()
                process.waitUntilExit()
                continuation.resume(returning: Result(
                    stdout: outBox.get(),
                    stderr: errBox.get(),
                    status: process.terminationStatus
                ))
            }
        }
    }
}
