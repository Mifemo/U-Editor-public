import Foundation

/// Severity of a log line, lowest first.
public enum LogLevel: Int, Comparable, CaseIterable, Sendable {
    case trace, debug, info, notice, warning, error, critical

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Title Case name for menus.
    public var title: String {
        switch self {
        case .trace: return "Trace"
        case .debug: return "Debug"
        case .info: return "Info"
        case .notice: return "Notice"
        case .warning: return "Warning"
        case .error: return "Error"
        case .critical: return "Critical"
        }
    }

    /// Maps a log keyword (case-insensitive) such as "WARN", "err" or "FATAL".
    public static func from(keyword: String) -> LogLevel? {
        switch keyword.lowercased() {
        case "trace", "verbose", "vrb", "t": return .trace
        case "debug", "dbg", "d": return .debug
        case "info", "information", "inf", "i": return .info
        case "notice", "n": return .notice
        case "warn", "warning", "wrn", "w": return .warning
        case "error", "err", "e", "severe", "fail", "failed": return .error
        case "critical", "crit", "fatal", "alert", "emerg", "emergency", "panic", "f": return .critical
        default: return nil
        }
    }
}

/// One log line (continuation lines such as stack frames share the previous line's level).
public struct LogEntry: Sendable, Equatable {
    public var lineNumber: Int
    public var level: LogLevel?
    /// Leading timestamp text as written, when found.
    public var timestamp: String?
    public var text: String
    /// True for an indented or unlabelled line that continues the previous entry.
    public var isContinuation: Bool

    public init(lineNumber: Int, level: LogLevel?, timestamp: String? = nil, text: String, isContinuation: Bool = false) {
        self.lineNumber = lineNumber
        self.level = level
        self.timestamp = timestamp
        self.text = text
        self.isContinuation = isContinuation
    }
}

/// Parses `.log` text: level detection ("[ERROR]", "ERROR:", "level=warn", "<Warning>", "W/Tag"), timestamps.
public enum LogParser {
    public static func parse(_ text: String, firstLine: Int = 1) -> [LogEntry] {
        var entries: [LogEntry] = []
        var number = firstLine
        for line in text.components(separatedBy: "\n") {
            defer { number += 1 }
            if line.isEmpty {
                // Blank lines stay in the stream and attach to the previous entry.
                entries.append(LogEntry(lineNumber: number, level: entries.last?.level, text: "", isContinuation: true))
                continue
            }
            let timestamp = leadingTimestamp(line)
            if let level = detectLevel(line) {
                entries.append(LogEntry(lineNumber: number, level: level, timestamp: timestamp, text: line))
            } else if timestamp == nil, let previous = entries.last, line.hasPrefix(" ") || line.hasPrefix("\t") || line.hasPrefix("at ") {
                entries.append(LogEntry(lineNumber: number, level: previous.level, text: line, isContinuation: true))
            } else {
                entries.append(LogEntry(lineNumber: number, level: nil, timestamp: timestamp, text: line))
            }
        }
        // A trailing newline produces one empty last line: drop it.
        if let last = entries.last, last.text.isEmpty, last.isContinuation { entries.removeLast() }
        return entries
    }

    /// The level named in the first ~60 characters of the line after an optional timestamp.
    public static func detectLevel(_ line: String) -> LogLevel? {
        let head = String(line.prefix(80))
        // "level=warn" / "severity: error"
        for key in ["level=", "severity=", "level:", "lvl="] {
            if let range = head.range(of: key, options: .caseInsensitive) {
                let word = head[range.upperBound...].drop { $0 == " " || $0 == "\"" }.prefix { $0.isLetter }
                if let level = LogLevel.from(keyword: String(word)), word.count > 1 { return level }
            }
        }
        // Android logcat: "E/Tag", "W/Tag" after the timestamp/pid columns.
        let tokens = head.split(whereSeparator: { " \t[]<>():|,".contains($0) }).prefix(8)
        for token in tokens {
            let word = String(token)
            if word.count == 1 { continue }
            // Only upper-case or capitalised words count, so prose like "an error occurred" does not match.
            if word == word.uppercased() || (word.first?.isUppercase == true && word.dropFirst() == word.dropFirst().lowercased()) {
                if let level = LogLevel.from(keyword: word) { return level }
            }
            if word.count > 2, word.dropFirst().first == "/", let first = word.first, first.isUppercase,
               let level = LogLevel.from(keyword: String(first)) {
                return level
            }
        }
        return nil
    }

    /// ISO-8601 style or "Mon DD HH:MM:SS" timestamp at the start of the line, as written.
    public static func leadingTimestamp(_ line: String) -> String? {
        var text = Substring(line)
        if text.hasPrefix("[") { text = text.dropFirst() }
        let chars = Array(text.prefix(32))
        guard chars.count >= 8 else { return nil }
        // YYYY-MM-DD[T ]HH:MM:SS[.fff][Z]
        if chars.count >= 19, chars[4] == "-", chars[7] == "-", chars[10] == "T" || chars[10] == " ", chars[13] == ":" {
            var end = 19
            while end < chars.count, chars[end].isNumber || chars[end] == "." || chars[end] == "," { end += 1 }
            if end < chars.count, chars[end] == "Z" { end += 1 }
            return String(chars[0..<end])
        }
        // HH:MM:SS[.fff]
        if chars[2] == ":", chars[5] == ":", chars[0].isNumber, chars[1].isNumber {
            var end = 8
            while end < chars.count, chars[end].isNumber || chars[end] == "." { end += 1 }
            return String(chars[0..<end])
        }
        return nil
    }
}

/// Level and text filter for the log viewer.
public struct LogFilter: Sendable, Equatable {
    /// Hide entries below this level (entries without a level always pass).
    public var minimumLevel: LogLevel?
    /// Case-insensitive substring; empty matches everything.
    public var query: String

    public init(minimumLevel: LogLevel? = nil, query: String = "") {
        self.minimumLevel = minimumLevel
        self.query = query
    }

    public var isActive: Bool { minimumLevel != nil || !query.isEmpty }

    public func matches(_ entry: LogEntry) -> Bool {
        if let minimumLevel, let level = entry.level, level < minimumLevel { return false }
        if !query.isEmpty, entry.text.range(of: query, options: .caseInsensitive) == nil { return false }
        return true
    }

    public func apply(_ entries: [LogEntry]) -> [LogEntry] {
        isActive ? entries.filter(matches) : entries
    }
}

/// Counts per level (for the viewer's summary).
public func logLevelCounts(_ entries: [LogEntry]) -> [LogLevel: Int] {
    var counts: [LogLevel: Int] = [:]
    for entry in entries where !entry.isContinuation {
        if let level = entry.level { counts[level, default: 0] += 1 }
    }
    return counts
}

/// Reads the bytes appended to a file since the last call (tail -f). Detects truncation and rotation.
public struct LogTailState: Sendable, Equatable {
    public private(set) var offset: UInt64

    public init(offset: UInt64 = 0) { self.offset = offset }

    /// New text since the last call; resets to the start when the file shrank. Nil when nothing was added.
    public mutating func readNew(from url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset { offset = 0 }
        guard size > offset else { return nil }
        do { try handle.seek(toOffset: offset) } catch { return nil }
        guard let data = try? handle.readToEnd(), !data.isEmpty else { return nil }
        offset += UInt64(data.count)
        return decodeText(data)
    }
}

/// Polls a file with a dispatch timer and reports appended text on `queue`. Call `stop()` when done.
public final class LogTailer: @unchecked Sendable {
    private let url: URL
    private let queue: DispatchQueue
    private var state: LogTailState
    private var timer: DispatchSourceTimer?
    private let handler: @Sendable (String) -> Void

    /// `fromEnd`: skip existing content and only report new lines.
    public init(url: URL, fromEnd: Bool = true, interval: TimeInterval = 0.5,
                queue: DispatchQueue = DispatchQueue(label: "formatkit.logtail"),
                handler: @escaping @Sendable (String) -> Void) {
        self.url = url
        self.queue = queue
        self.handler = handler
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.uint64Value ?? 0
        self.state = LogTailState(offset: fromEnd ? size : 0)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if let text = self.state.readNew(from: self.url) { self.handler(text) }
        }
        self.timer = timer
        timer.resume()
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    deinit { timer?.cancel() }
}
