import Foundation
import Darwin

#if os(macOS)

/// Manages PTY (pseudo-terminal) allocation and configuration
struct PTYManager: Sendable {
    private(set) var masterFD: Int32 = -1
    private(set) var slaveFD: Int32 = -1

    /// Opens a PTY and returns the master file descriptor
    mutating func openPTY() throws -> Int32 {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var name = [CChar](repeating: 0, count: Int(PATH_MAX))

        // Configure terminal size
        var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)

        // Open PTY
        guard openpty(&masterFD, &slaveFD, &name, nil, &size) == 0 else {
            throw PTYError.failedToOpenPTY("openpty failed with errno: \(errno)")
        }

        // Configure master side (non-blocking)
        let flags = fcntl(masterFD, F_GETFL, 0)
        guard fcntl(masterFD, F_SETFL, flags | O_NONBLOCK) != -1 else {
            close(masterFD)
            close(slaveFD)
            throw PTYError.failedToConfigurePTY("Failed to set non-blocking mode")
        }

        self.masterFD = masterFD
        self.slaveFD = slaveFD

        return masterFD
    }

    /// Writes data to the PTY master file descriptor
    func write(_ data: Data, toFD fd: Int32) async throws {
        let buffer = [UInt8](data)
        var written: Int = 0

        while written < buffer.count {
            let result = buffer.withUnsafeBytes { rawBufferPointer in
                guard let baseAddress = rawBufferPointer.baseAddress else { return -1 }
                return Darwin.write(fd, baseAddress.advanced(by: written), buffer.count - written)
            }

            if result < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    // Buffer full, wait a bit and retry
                    try await Task.sleep(nanoseconds: 10_000_000)  // 10ms
                    continue
                } else if errno == EPIPE {
                    throw PTYError.brokenPipe
                } else {
                    throw PTYError.writeFailed("Write failed with errno: \(errno)")
                }
            } else if result == 0 {
                throw PTYError.writeFailed("Write returned 0 bytes")
            }

            written += result
        }
    }

    /// Resizes the PTY to the given dimensions
    func resize(rows: UInt16, columns: UInt16, fd: Int32) throws {
        var size = winsize(ws_row: rows, ws_col: columns, ws_xpixel: 0, ws_ypixel: 0)
        guard ioctl(fd, TIOCSWINSZ, &size) == 0 else {
            throw PTYError.resizeFailed("Failed to resize PTY")
        }
    }

    /// Closes the PTY
    mutating func closePTY() {
        if masterFD >= 0 {
            close(masterFD)
            masterFD = -1
        }
        if slaveFD >= 0 {
            close(slaveFD)
            slaveFD = -1
        }
    }
}

/// Errors of PTY handling.
enum PTYError: LocalizedError, Sendable {
    case failedToOpenPTY(String)
    case failedToConfigurePTY(String)
    case writeFailed(String)
    case resizeFailed(String)
    case brokenPipe

    var errorDescription: String? {
        switch self {
        case .failedToOpenPTY(let msg):
            return "Failed to open PTY: \(msg)"
        case .failedToConfigurePTY(let msg):
            return "Failed to configure PTY: \(msg)"
        case .writeFailed(let msg):
            return "Failed to write to PTY: \(msg)"
        case .resizeFailed(let msg):
            return "Failed to resize PTY: \(msg)"
        case .brokenPipe:
            return "Broken pipe"
        }
    }
}

#else

/// Opens a pseudo-terminal pair (non-blocking master), writes to it and resizes it. macOS only; a no-op stub elsewhere.
struct PTYManager: Sendable {
    private(set) var masterFD: Int32 = -1
    private(set) var slaveFD: Int32 = -1

    mutating func openPTY() throws -> Int32 { -1 }
    func write(_ data: Data, toFD fd: Int32) async throws {}
    func resize(rows: UInt16, columns: UInt16, fd: Int32) throws {}
    mutating func closePTY() {}
}

/// Stub error type for non-macOS builds.
enum PTYError: LocalizedError, Sendable {
    case failedToOpenPTY(String)
    case failedToConfigurePTY(String)
    case writeFailed(String)
    case resizeFailed(String)
    case brokenPipe

    var errorDescription: String? { nil }
}

#endif
