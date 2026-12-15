import Foundation

/// A place in the PDF found by `synctex view` (forward search). Coordinates are in PDF points from the page's top left.
public struct SyncTeXPosition: Sendable, Equatable {
    public var page: Int
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(page: Int, x: Double, y: Double, width: Double, height: Double) {
        self.page = page
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// A place in a source file found by `synctex edit` (inverse search).
public struct SyncTeXSource: Sendable, Equatable {
    public var file: String
    /// 1-based.
    public var line: Int
    /// 0-based, nil when SyncTeX gave none (-1).
    public var column: Int?

    public init(file: String, line: Int, column: Int?) {
        self.file = file
        self.line = line
        self.column = column
    }
}

/// Argument lists for the `synctex` command line tool, and parsers for what it prints.
public enum SyncTeX {
    /// `synctex view -i line:column:file -o pdf`
    public static func forwardArguments(line: Int, column: Int, file: String, pdf: String) -> [String] {
        ["view", "-i", "\(max(line, 1)):\(max(column, 0)):\(file)", "-o", pdf]
    }

    /// `synctex edit -o page:x:y:pdf`
    public static func inverseArguments(page: Int, x: Double, y: Double, pdf: String) -> [String] {
        ["edit", "-o", "\(max(page, 1)):\(x):\(y):\(pdf)"]
    }

    /// The first record of `synctex view` output, or nil when it found nothing.
    public static func parseForward(_ output: String) -> SyncTeXPosition? {
        let fields = records(output).first
        guard let fields, let page = fields["Page"].flatMap({ Int($0) }),
              let x = fields["x"].flatMap({ Double($0) }), let y = fields["y"].flatMap({ Double($0) }) else { return nil }
        let w = fields["W"].flatMap { Double($0) } ?? 0
        let h = fields["H"].flatMap { Double($0) } ?? 0
        return SyncTeXPosition(page: page, x: x, y: y, width: w, height: h)
    }

    /// The first record of `synctex edit` output, or nil when it found nothing.
    public static func parseInverse(_ output: String) -> SyncTeXSource? {
        guard let fields = records(output).first, let file = fields["Input"], !file.isEmpty,
              let line = fields["Line"].flatMap({ Int($0) }) else { return nil }
        let column = fields["Column"].flatMap { Int($0) }.flatMap { $0 >= 0 ? $0 : nil }
        return SyncTeXSource(file: file, line: max(line, 1), column: column)
    }

    /// Key/value lines between `SyncTeX result begin` and `SyncTeX result end`; a new `Output:`/`Input:` starts a record.
    static func records(_ output: String) -> [[String: String]] {
        var result: [[String: String]] = []
        var current: [String: String] = [:]
        var inside = false
        for raw in output.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "SyncTeX result begin" { inside = true; continue }
            if line == "SyncTeX result end" {
                if !current.isEmpty { result.append(current) }
                current = [:]
                inside = false
                continue
            }
            guard inside, let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon])
            let value = String(line[line.index(after: colon)...])
            if (key == "Output" || key == "Input"), !current.isEmpty {
                result.append(current)
                current = [:]
            }
            if current[key] == nil { current[key] = value }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
