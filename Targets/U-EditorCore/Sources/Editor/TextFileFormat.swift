import Foundation

/// How a text file is stored on disk: character encoding, byte order mark and line endings. The editor always works
/// with "\n"; the file is read and written in its own format (status bar ▸ Encoding / Line Endings).
struct TextFileFormat: Equatable, Sendable {
    enum LineEnding: String, CaseIterable, Sendable {
        case lf, crlf, cr

        var title: String {
            switch self {
            case .lf: return "LF"
            case .crlf: return "CRLF"
            case .cr: return "CR"
            }
        }

        var menuTitle: String {
            switch self {
            case .lf: return "LF (macOS, Linux)"
            case .crlf: return "CRLF (Windows)"
            case .cr: return "CR (Classic Mac OS)"
            }
        }

        var characters: String {
            switch self {
            case .lf: return "\n"
            case .crlf: return "\r\n"
            case .cr: return "\r"
            }
        }
    }

    var encoding: String.Encoding = .utf8
    var hasBOM = false
    var lineEnding: LineEnding = .lf

    static let `default` = TextFileFormat()

    /// The encodings offered in the status bar menus.
    static let menuEncodings: [String.Encoding] = [
        .utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, .isoLatin1, .windowsCP1252, .macOSRoman, .ascii,
        .shiftJIS, .japaneseEUC, .isoLatin2, .windowsCP1251,
    ]

    static func name(of encoding: String.Encoding) -> String {
        switch encoding {
        case .utf8: return "UTF-8"
        case .utf16: return "UTF-16"
        case .utf16LittleEndian: return "UTF-16 LE"
        case .utf16BigEndian: return "UTF-16 BE"
        case .isoLatin1: return "ISO Latin 1"
        case .windowsCP1252: return "Windows Latin 1"
        case .macOSRoman: return "Mac OS Roman"
        case .ascii: return "ASCII"
        default: return String.localizedName(of: encoding)
        }
    }

    /// "UTF-8", "UTF-8 with BOM", "Windows Latin 1"…
    var encodingName: String { Self.name(of: encoding) + (hasBOM ? " with BOM" : "") }

    // MARK: Reading

    /// Decodes file data: a byte order mark wins, then UTF-8, then Windows Latin 1, then ISO Latin 1 (which accepts
    /// any bytes). Returns the text with "\n" line endings and the format to write it back in.
    static func decode(_ data: Data) -> (text: String, format: TextFileFormat) {
        var format = TextFileFormat()
        var text: String?
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            format.encoding = .utf8
            format.hasBOM = true
            text = String(data: data.dropFirst(3), encoding: .utf8)
        } else if bytes.starts(with: [0xFF, 0xFE]) {
            format.encoding = .utf16LittleEndian
            format.hasBOM = true
            text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else if bytes.starts(with: [0xFE, 0xFF]) {
            format.encoding = .utf16BigEndian
            format.hasBOM = true
            text = String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        if text == nil, let utf8 = String(data: data, encoding: .utf8) {
            format = TextFileFormat(encoding: .utf8)
            text = utf8
        }
        // Not UTF-8: most such files are Windows Latin 1; ISO Latin 1 accepts every byte.
        if text == nil, let latin = String(data: data, encoding: .windowsCP1252) {
            format = TextFileFormat(encoding: .windowsCP1252)
            text = latin
        }
        if text == nil {
            format = TextFileFormat(encoding: .isoLatin1)
            text = String(data: data, encoding: .isoLatin1)
        }
        let raw = text ?? ""
        format.lineEnding = detectLineEnding(raw)
        return (normalizedLineEndings(raw), format)
    }

    /// Decodes with a chosen encoding (Reopen with Encoding); nil if the data isn't valid in it.
    static func decode(_ data: Data, as encoding: String.Encoding) -> (text: String, format: TextFileFormat)? {
        guard let raw = String(data: data, encoding: encoding) else { return nil }
        let format = TextFileFormat(encoding: encoding, hasBOM: false, lineEnding: detectLineEnding(raw))
        return (normalizedLineEndings(raw), format)
    }

    /// The most common line ending (LF when there are none).
    static func detectLineEnding(_ text: String) -> LineEnding {
        var lf = 0, crlf = 0, cr = 0
        var previousWasCR = false
        for unit in text.utf16 {
            if unit == 13 {
                if previousWasCR { cr += 1 }
                previousWasCR = true
            } else {
                if unit == 10 { if previousWasCR { crlf += 1 } else { lf += 1 } }
                else if previousWasCR { cr += 1 }
                previousWasCR = false
            }
        }
        if previousWasCR { cr += 1 }
        if crlf > lf && crlf >= cr { return .crlf }
        if cr > lf && cr > crlf { return .cr }
        return .lf
    }

    static func normalizedLineEndings(_ text: String) -> String {
        // UTF-16 check: for Swift strings "\r\n" is one Character, so `contains("\r")` would miss it.
        guard text.utf16.contains(13) else { return text }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    // MARK: Writing

    /// The bytes of `text` (with "\n" line endings) in this format; nil if a character can't be represented in the
    /// encoding.
    func encode(_ text: String) -> Data? {
        let converted = lineEnding == .lf ? text : text.replacingOccurrences(of: "\n", with: lineEnding.characters)
        guard var data = converted.data(using: encoding, allowLossyConversion: false) else { return nil }
        if hasBOM {
            switch encoding {
            case .utf8: data.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0)
            case .utf16LittleEndian: data.insert(contentsOf: [0xFF, 0xFE], at: 0)
            case .utf16BigEndian: data.insert(contentsOf: [0xFE, 0xFF], at: 0)
            default: break
            }
        }
        return data
    }
}

/// The format of every open file, by path (set when it is read, used when it is written).
final class TextFileFormats: @unchecked Sendable {
    static let shared = TextFileFormats()
    private var formats: [String: TextFileFormat] = [:]
    private let lock = NSLock()

    func format(for path: String) -> TextFileFormat {
        lock.withLock { formats[path] ?? .default }
    }

    func set(_ format: TextFileFormat, for path: String) {
        lock.withLock { formats[path] = format }
    }
}
