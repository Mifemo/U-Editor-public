import Foundation

/// A parsed MIME entity (message or part). Text-based: bodies keep their transfer encoding until decoded.
public struct MIMEEntity: Sendable {
    public var headers: [(name: String, value: String)]
    public var body: String

    public init(headers: [(name: String, value: String)], body: String) {
        self.headers = headers
        self.body = body
    }

    /// First header with this (case-insensitive) name, with RFC 2047 words decoded.
    public func header(_ name: String) -> String? {
        headers.first { $0.name.lowercased() == name.lowercased() }.map { MIME.decodeWords($0.value) }
    }

    var contentType: String { (header("content-type") ?? "text/plain").lowercased() }
    var mediaType: String { contentType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "text/plain" }

    /// Child parts of a multipart entity.
    public var parts: [MIMEEntity] {
        guard mediaType.hasPrefix("multipart/"), let boundary = MIME.parameter("boundary", in: header("content-type") ?? "") else { return [] }
        var result: [MIMEEntity] = []
        var current: [String]?
        for line in body.components(separatedBy: "\n") {
            if line == "--" + boundary || line == "--" + boundary + "--" {
                if let c = current { result.append(MIME.parse(c.joined(separator: "\n"))) }
                if line.hasSuffix("--") && line.count > boundary.count + 2 { current = nil } else { current = [] }
            } else {
                current?.append(line)
            }
        }
        return result
    }

    /// The decoded text of the first part of `type` (depth first), or of this entity.
    public func text(ofType type: String) -> String? {
        if mediaType == type { return decodedText() }
        for part in parts {
            if let found = part.text(ofType: type) { return found }
        }
        return nil
    }

    /// Body decoded from its transfer encoding and charset.
    public func decodedText() -> String {
        let data = MIME.decodeTransfer(body, encoding: (header("content-transfer-encoding") ?? "").lowercased())
        let charset = (MIME.parameter("charset", in: header("content-type") ?? "") ?? "utf-8").lowercased()
        if charset.contains("8859-1") || charset == "latin1" || charset.contains("1252") {
            return String(data: data, encoding: .isoLatin1) ?? ""
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }
}

/// MIME helpers.
public enum MIME {
    /// Parses one message: unfolded headers, blank line, body.
    public static func parse(_ raw: String) -> MIMEEntity {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        var headers: [(name: String, value: String)] = []
        var body = ""
        let lines = text.components(separatedBy: "\n")
        var idx = 0
        while idx < lines.count {
            let line = lines[idx]
            idx += 1
            if line.isEmpty { break }
            if let f = line.first, f == " " || f == "\t", !headers.isEmpty {
                headers[headers.count - 1].value += " " + line.trimmingCharacters(in: .whitespaces)
            } else if let colon = line.firstIndex(of: ":") {
                headers.append((String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
            }
        }
        body = lines[min(idx, lines.count)...].joined(separator: "\n")
        return MIMEEntity(headers: headers, body: body)
    }

    /// Value of a `;name=value` parameter.
    public static func parameter(_ name: String, in header: String) -> String? {
        for piece in header.split(separator: ";").dropFirst() {
            let kv = piece.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0].lowercased() == name { return kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return nil
    }

    public static func decodeTransfer(_ body: String, encoding: String) -> Data {
        switch encoding {
        case "base64":
            let clean = body.filter { !$0.isWhitespace }
            return Data(base64Encoded: clean, options: .ignoreUnknownCharacters) ?? Data(body.utf8)
        case "quoted-printable":
            return decodeQuotedPrintable(body)
        default:
            return Data(body.utf8)
        }
    }

    public static func decodeQuotedPrintable(_ text: String, underscoreIsSpace: Bool = false) -> Data {
        var out = Data()
        let bytes = Array(text.utf8)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "="), i + 1 < bytes.count, bytes[i + 1] == 10 {
                i += 2
            } else if b == UInt8(ascii: "="), i + 2 < bytes.count,
                      let hi = Character(UnicodeScalar(bytes[i + 1])).hexDigitValue,
                      let lo = Character(UnicodeScalar(bytes[i + 2])).hexDigitValue {
                out.append(UInt8(hi * 16 + lo))
                i += 3
            } else if b == UInt8(ascii: "_"), underscoreIsSpace {
                out.append(32)
                i += 1
            } else {
                out.append(b)
                i += 1
            }
        }
        return out
    }

    /// Decodes `=?charset?B|Q?text?=` words in a header value.
    public static func decodeWords(_ value: String) -> String {
        guard value.contains("=?") else { return value }
        var out = ""
        var rest = Substring(value)
        var lastWasWord = false
        while let start = rest.range(of: "=?") {
            let before = rest[..<start.lowerBound]
            let after = rest[start.upperBound...]
            let pieces = after.split(separator: "?", maxSplits: 3, omittingEmptySubsequences: false)
            guard pieces.count == 4, pieces[3].hasPrefix("=") else {
                out += String(before) + "=?"
                rest = after
                lastWasWord = false
                continue
            }
            let charset = pieces[0].lowercased(), enc = pieces[1].lowercased()
            let payload = String(pieces[2])
            let data = enc == "b" ? (Data(base64Encoded: payload) ?? Data()) : decodeQuotedPrintable(payload, underscoreIsSpace: true)
            let string = charset.contains("8859-1") || charset == "latin1"
                ? (String(data: data, encoding: .isoLatin1) ?? "") : (String(data: data, encoding: .utf8) ?? "")
            if !(lastWasWord && before.allSatisfy { $0.isWhitespace }) { out += before }
            out += string
            lastWasWord = true
            rest = pieces[3].dropFirst()
        }
        return out + rest
    }
}

private func renderMail(_ entity: MIMEEntity) -> String {
    let subject = entity.header("subject") ?? "(No Subject)"
    var lines = ["# " + subject, ""]
    for name in ["From", "To", "Cc", "Date"] {
        if let value = entity.header(name) { lines.append("**\(name):** \(value)  ") }
    }
    lines.append("")
    if let plain = entity.text(ofType: "text/plain") {
        lines.append(plain.trimmingCharacters(in: .whitespacesAndNewlines))
    } else if let html = entity.text(ofType: "text/html") {
        lines.append(HTMLText.convert(html, markdown: true))
    }
    return lines.joined(separator: "\n") + "\n"
}

/// A single e-mail message (.eml).
public struct EMLFormat: DocumentFormat {
    public init() {}
    public var id: String { "eml" }
    public var name: String { "E-Mail Message" }
    public var extensions: [String] { ["eml", "emlx"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        let entity = MIME.parse(decodeText(data))
        guard entity.header("from") != nil || entity.header("subject") != nil else { throw FormatError.parse("No mail headers found") }
        return .markdown(renderMail(entity))
    }
}

/// A mailbox file with many messages (.mbox).
public struct MBOXFormat: DocumentFormat {
    public init() {}
    public var id: String { "mbox" }
    public var name: String { "Mailbox" }
    public var extensions: [String] { ["mbox", "mbx"] }
    public var capabilities: FormatCapabilities { [.view, .editText, .toMarkdown] }

    /// Only a "From " line with an address (mbox separator), so plain text starting with "From " is left alone.
    public func sniff(_ data: Data) -> Bool {
        let firstLine = decodeText(data.prefix(300)).components(separatedBy: "\n").first ?? ""
        return firstLine.hasPrefix("From ") && firstLine.contains("@")
    }

    /// Splits at "From " separator lines and removes the ">From " quoting.
    public static func split(_ text: String) -> [String] {
        var messages: [[String]] = []
        for line in splitLines(text) {
            if line.hasPrefix("From ") { messages.append([]) }
            else if !messages.isEmpty { messages[messages.count - 1].append(line.hasPrefix(">From ") ? String(line.dropFirst()) : line) }
        }
        return messages.map { $0.joined(separator: "\n") }
    }

    public func read(_ data: Data) throws -> FormatDocument {
        let mails = MBOXFormat.split(decodeText(data))
        guard !mails.isEmpty else { throw FormatError.parse("No messages found") }
        return .markdown(mails.map { renderMail(MIME.parse($0)) }.joined(separator: "\n---\n\n"))
    }
}
