import Foundation

// Notebooks (P9): cells of `# %%` scripts and R Markdown / Quarto documents, running cells through a one-shot
// interpreter run, the Knit/Render commands and the `.ipynb` (nbformat 4) reader and writer. Foundation only.

/// What a cell holds.
public enum NotebookCellKind: String, Sendable, Equatable {
    case code, markdown, raw
}

/// The notebook-like formats the editor knows.
public enum NotebookFormat: String, Sendable, Equatable {
    /// `# %%` cells in a script (Python, R, Julia, MATLAB/Octave).
    case percent
    /// R Markdown (`.Rmd`) with fenced chunks.
    case rmarkdown
    /// Quarto (`.qmd`) with fenced chunks.
    case quarto
    /// Jupyter (`.ipynb`).
    case ipynb

    /// The format of the file at `path` with `text`, or nil when it is no notebook. Scripts count when they contain
    /// at least one `# %%` marker.
    public static func detect(path: String, text: String) -> NotebookFormat? {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "ipynb": return .ipynb
        case "rmd": return .rmarkdown
        case "qmd": return .quarto
        case "py", "jl", "r", "m":
            return text.components(separatedBy: "\n").contains(where: { ReplChunker.isCellMarker($0) }) ? .percent : nil
        default: return nil
        }
    }
}

/// One cell of a text notebook. Line numbers are 0-based and refer to the document text.
public struct NotebookCell: Sendable, Equatable, Identifiable {
    public var index: Int
    public var kind: NotebookCellKind
    /// Pack id of the cell's code (`python`, `r`, `julia`), nil when unknown or for prose.
    public var languageId: String?
    /// The cell's code or prose. Markdown cells of `# %%` scripts have their comment prefix removed.
    public var source: String
    /// First line of the cell including its marker or fence.
    public var startLine: Int
    /// Last line of the cell including a closing fence.
    public var endLine: Int
    /// Chunk label or marker title, e.g. `setup`.
    public var title: String

    public var id: Int { index }

    public init(index: Int, kind: NotebookCellKind, languageId: String?, source: String, startLine: Int,
                endLine: Int, title: String = "") {
        self.index = index
        self.kind = kind
        self.languageId = languageId
        self.source = source
        self.startLine = startLine
        self.endLine = endLine
        self.title = title
    }
}

public enum NotebookParser {
    /// The cells of `text` in `format`. `defaultLanguageId` is the language of `# %%` scripts. `.ipynb` is not text
    /// based here (use `IpynbDocument`); it returns no cells.
    public static func parse(_ text: String, format: NotebookFormat, defaultLanguageId: String?) -> [NotebookCell] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        switch format {
        case .percent: return parsePercent(lines, languageId: defaultLanguageId)
        case .rmarkdown, .quarto: return parseFenced(lines)
        case .ipynb: return []
        }
    }

    private static func isBlank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    private static func parsePercent(_ lines: [String], languageId: String?) -> [NotebookCell] {
        var markers: [Int] = []
        for (i, l) in lines.enumerated() where ReplChunker.isCellMarker(l) { markers.append(i) }
        var cells: [NotebookCell] = []
        func add(kind: NotebookCellKind, from first: Int, to last: Int, start: Int, title: String) {
            var body = first <= last ? Array(lines[first...last]) : []
            while let l = body.last, isBlank(l) { body.removeLast() }
            while let f = body.first, isBlank(f) { body.removeFirst() }
            if kind == .markdown {
                body = body.map { line in
                    if line.hasPrefix("# ") { return String(line.dropFirst(2)) }
                    if line.hasPrefix("#") { return String(line.dropFirst(1)) }
                    return line
                }
            }
            cells.append(NotebookCell(index: cells.count, kind: kind, languageId: kind == .code ? languageId : nil,
                                      source: body.joined(separator: "\n"), startLine: start, endLine: last,
                                      title: title))
        }
        if let firstMarker = markers.first {
            if firstMarker > 0, lines[0..<firstMarker].contains(where: { !isBlank($0) }) {
                add(kind: .code, from: 0, to: firstMarker - 1, start: 0, title: "")
            }
        } else if lines.contains(where: { !isBlank($0) }) {
            add(kind: .code, from: 0, to: lines.count - 1, start: 0, title: "")
        }
        for (n, m) in markers.enumerated() {
            let end = (n + 1 < markers.count ? markers[n + 1] : lines.count) - 1
            let header = lines[m].trimmingCharacters(in: .whitespaces)
            let lower = header.lowercased()
            let kind: NotebookCellKind = lower.contains("[markdown]") || lower.contains("[md]") ? .markdown
                : (lower.contains("[raw]") ? .raw : .code)
            var title = header
            for prefix in ["# %%", "#%%", "%%"] where title.hasPrefix(prefix) { title = String(title.dropFirst(prefix.count)); break }
            if let open = title.firstIndex(of: "["), let close = title.firstIndex(of: "]"), open < close {
                title.removeSubrange(open...close)
            }
            title = title.trimmingCharacters(in: .whitespaces)
            add(kind: kind, from: m + 1, to: end, start: m, title: title)
        }
        return cells
    }

    /// The pack id of a chunk header such as `{r setup, echo=FALSE}`, `{python}` or `r` (info string).
    static func chunkLanguage(info: String) -> (languageId: String?, label: String)? {
        var s = info.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("{") { s.removeFirst(); if s.hasSuffix("}") { s.removeLast() } }
        let head = s.split(whereSeparator: { $0 == " " || $0 == "," }).first.map(String.init) ?? ""
        let rest = s.dropFirst(head.count).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        var label = ""
        if let first = rest.split(separator: ",").first {
            let item = first.trimmingCharacters(in: .whitespaces)
            if !item.contains("="), !item.isEmpty { label = item }
        }
        if head.hasPrefix("=") { return nil }
        switch head.lowercased() {
        case "r": return ("r", label)
        case "python", "py": return ("python", label)
        case "julia": return ("julia", label)
        case "bash", "sh", "shell": return ("shell", label)
        case "": return nil
        default: return (nil, label)
        }
    }

    private static func parseFenced(_ lines: [String]) -> [NotebookCell] {
        var cells: [NotebookCell] = []
        var prose: [String] = []
        var proseStart = 0
        func flushProse(upTo end: Int) {
            var body = prose
            while let l = body.last, isBlank(l) { body.removeLast() }
            while let f = body.first, isBlank(f) { body.removeFirst() }
            if !body.isEmpty {
                cells.append(NotebookCell(index: cells.count, kind: .markdown, languageId: nil,
                                          source: body.joined(separator: "\n"), startLine: proseStart, endLine: end))
            }
            prose = []
        }
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```"), let info = chunkInfo(trimmed), info.isExecutable {
                flushProse(upTo: i - 1)
                var j = i + 1
                while j < lines.count, !lines[j].trimmingCharacters(in: .whitespaces).hasPrefix("```") { j += 1 }
                let body = j > i + 1 ? Array(lines[(i + 1)..<min(j, lines.count)]) : []
                cells.append(NotebookCell(index: cells.count, kind: .code, languageId: info.languageId,
                                          source: body.joined(separator: "\n"), startLine: i,
                                          endLine: min(j, lines.count - 1), title: info.label))
                i = j + 1
                proseStart = i
                continue
            }
            if trimmed.hasPrefix("```") {
                // A plain fenced block (no `{lang}`) is prose: copy it up to its closing fence.
                if prose.isEmpty { proseStart = i }
                prose.append(lines[i])
                var j = i + 1
                while j < lines.count {
                    prose.append(lines[j])
                    if lines[j].trimmingCharacters(in: .whitespaces).hasPrefix("```") { break }
                    j += 1
                }
                i = j + 1
                continue
            }
            if prose.isEmpty { proseStart = i }
            prose.append(lines[i])
            i += 1
        }
        flushProse(upTo: lines.count - 1)
        return cells
    }

    /// Executable chunks are written ```` ```{r} ````; a plain ```` ```r ```` block is only displayed.
    private static func chunkInfo(_ fenceLine: String) -> (languageId: String?, label: String, isExecutable: Bool)? {
        let info = String(fenceLine.drop(while: { $0 == "`" }))
        guard info.trimmingCharacters(in: .whitespaces).hasPrefix("{") else { return nil }
        guard let parsed = chunkLanguage(info: info) else { return nil }
        return (parsed.languageId, parsed.label, true)
    }

    /// The cell that contains 0-based `line`, if any.
    public static func cell(at line: Int, in cells: [NotebookCell]) -> NotebookCell? {
        cells.first { line >= $0.startLine && line <= $0.endLine }
    }
}

// MARK: - Running cells

/// How cells are executed: one interpreter run of a script that prints a marker line before each cell, so the
/// output can be split per cell and the cells share variables. State does not survive between runs.
public enum NotebookRunner {
    /// Languages cells can run in.
    public static let supportedLanguageIds: [String] = ["python", "r", "julia"]

    public static func isSupported(languageId: String?) -> Bool {
        guard let languageId else { return false }
        return supportedLanguageIds.contains(languageId)
    }

    /// The marker line printed before cell `index`.
    public static func marker(token: String, index: Int) -> String { "<<<\(token):\(index)>>>" }

    /// The script to run: for every `(index, code)` a marker line, then the code. Python drops IPython magics
    /// (`%…`, `!…`) as comments.
    public static func script(languageId: String, cells: [(index: Int, code: String)], token: String) -> String {
        var out: [String] = []
        for cell in cells {
            let mark = marker(token: token, index: cell.index)
            switch languageId {
            case "r": out.append("cat(\"\(mark)\\n\")")
            case "julia": out.append("println(\"\(mark)\")")
            default: out.append("print(\"\(mark)\", flush=True)")
            }
            var code = cell.code
            if languageId == "python" {
                code = code.components(separatedBy: "\n").map { line in
                    let t = line.trimmingCharacters(in: .whitespaces)
                    return t.hasPrefix("%") || t.hasPrefix("!") ? "# " + line : line
                }.joined(separator: "\n")
            }
            out.append(code)
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// The script file extension for `languageId`.
    public static func scriptExtension(languageId: String) -> String {
        switch languageId {
        case "r": return "R"
        case "julia": return "jl"
        default: return "py"
        }
    }

    /// Program and arguments that run the script at `scriptPath`. Python uses `pythonExecutable` (an interpreter
    /// chosen in the Environment pane) or `python3`.
    public static func command(languageId: String, scriptPath: String, pythonExecutable: String? = nil)
        -> (executable: String, arguments: [String])? {
        switch languageId {
        case "python": return (pythonExecutable ?? "python3", ["-u", scriptPath])
        case "r": return ("Rscript", ["--vanilla", scriptPath])
        case "julia": return ("julia", [scriptPath])
        default: return nil
        }
    }

    /// Splits `stdout` at the marker lines. The result maps a cell index to its output text. `stderr` is added to
    /// the last cell whose marker appeared (the cell that was running when the script stopped or wrote errors).
    public static func splitOutput(stdout: String, stderr: String, token: String, indices: [Int]) -> [Int: String] {
        var result: [Int: String] = [:]
        var current: Int?
        var buffer: [String] = []
        func flush() {
            if let current { result[current] = buffer.joined(separator: "\n") }
            buffer = []
        }
        let wanted = Set(indices)
        for line in stdout.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.hasPrefix("<<<\(token):"), line.hasSuffix(">>>") {
                let number = line.dropFirst("<<<\(token):".count).dropLast(3)
                if let n = Int(number), wanted.contains(n) {
                    flush()
                    current = n
                    continue
                }
            }
            buffer.append(line)
        }
        flush()
        for (k, v) in result {
            var trimmed = v
            while trimmed.hasSuffix("\n") { trimmed.removeLast() }
            result[k] = trimmed
        }
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !err.isEmpty, let last = current ?? indices.first {
            let existing = result[last] ?? ""
            result[last] = existing.isEmpty ? err : existing + "\n" + err
        }
        return result
    }
}

// MARK: - Knit / Render

/// Knit (R Markdown) and Render (Quarto).
public enum NotebookRender {
    /// Program and arguments that render the document at `path`, or nil for formats without a renderer.
    public static func command(format: NotebookFormat, path: String) -> (executable: String, arguments: [String])? {
        switch format {
        case .rmarkdown:
            let escaped = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return ("Rscript", ["-e", "rmarkdown::render(\"\(escaped)\")"])
        case .quarto:
            return ("quarto", ["render", path])
        case .percent, .ipynb:
            return nil
        }
    }

    /// Button title: "Knit" for R Markdown, "Render" for Quarto.
    public static func title(format: NotebookFormat) -> String {
        format == .rmarkdown ? "Knit" : "Render"
    }

    /// The file the renderer reports (`Output created: report.html`), resolved against the document's folder; else
    /// the `.html` next to the source. Nil when nothing exists to open (`exists` says whether a path is a file).
    public static func outputPath(source: String, toolOutput: String, exists: (String) -> Bool) -> String? {
        let folder = (source as NSString).deletingLastPathComponent
        func resolve(_ name: String) -> String {
            name.hasPrefix("/") ? name : (folder as NSString).appendingPathComponent(name)
        }
        for line in toolOutput.components(separatedBy: "\n").reversed() {
            guard let range = line.range(of: "Output created:") else { continue }
            let name = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, exists(resolve(name)) { return resolve(name) }
        }
        let fallback = ((source as NSString).deletingPathExtension as NSString).appendingPathExtension("html") ?? ""
        return exists(fallback) ? fallback : nil
    }
}

// MARK: - .ipynb

/// An output of a code cell. `rawJSON` is the nbformat output object exactly as read or built, so saving keeps
/// everything this app does not show.
public struct NotebookOutput: Sendable, Equatable {
    public enum Kind: String, Sendable { case stream, displayData = "display_data", executeResult = "execute_result", error }

    public var kind: Kind
    /// Text to show: stream text, `text/plain`, or `ename: evalue` plus the traceback without color codes.
    public var text: String
    /// Base64 PNG data of an `image/png` result, if any.
    public var pngBase64: String?
    public var rawJSON: String

    public init(kind: Kind, text: String, pngBase64: String? = nil, rawJSON: String) {
        self.kind = kind
        self.text = text
        self.pngBase64 = pngBase64
        self.rawJSON = rawJSON
    }

    /// A `stream` output (`name` is `stdout` or `stderr`).
    public static func stream(name: String, text: String) -> NotebookOutput {
        let object: [String: Any] = ["output_type": "stream", "name": name, "text": IpynbDocument.splitLines(text)]
        return NotebookOutput(kind: .stream, text: text, rawJSON: IpynbDocument.json(object))
    }

    /// An `error` output.
    public static func error(name: String, value: String, traceback: [String] = []) -> NotebookOutput {
        let object: [String: Any] = ["output_type": "error", "ename": name, "evalue": value, "traceback": traceback]
        let shown = ([name + (value.isEmpty ? "" : ": " + value)] + traceback).joined(separator: "\n")
        return NotebookOutput(kind: .error, text: IpynbDocument.stripANSI(shown), rawJSON: IpynbDocument.json(object))
    }

    fileprivate init?(object: [String: Any]) {
        guard let type = object["output_type"] as? String, let kind = Kind(rawValue: type) else { return nil }
        var text = ""
        var png: String?
        switch kind {
        case .stream:
            text = IpynbDocument.joined(object["text"])
        case .error:
            let name = object["ename"] as? String ?? ""
            let value = object["evalue"] as? String ?? ""
            let trace = (object["traceback"] as? [String]) ?? []
            text = ([name + (value.isEmpty ? "" : ": " + value)] + trace).joined(separator: "\n")
        case .displayData, .executeResult:
            let data = object["data"] as? [String: Any] ?? [:]
            text = IpynbDocument.joined(data["text/plain"])
            png = IpynbDocument.joined(data["image/png"]).replacingOccurrences(of: "\n", with: "")
            if png?.isEmpty == true { png = nil }
        }
        self.init(kind: kind, text: IpynbDocument.stripANSI(text), pngBase64: png, rawJSON: IpynbDocument.json(object))
    }
}

/// A cell of a Jupyter notebook.
public struct IpynbCell: Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: NotebookCellKind
    public var source: String
    public var executionCount: Int?
    public var outputs: [NotebookOutput]
    /// The cell's `metadata` object as JSON text (kept as read).
    public var metadataJSON: String
    /// Was `id` present in the file? nbformat 4.5 requires it; older files get none written.
    public var hasStoredId: Bool

    /// A fresh 8-character cell id.
    public static func newId() -> String {
        String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(8))
    }

    public init(id: String = IpynbCell.newId(),
                kind: NotebookCellKind, source: String = "", executionCount: Int? = nil,
                outputs: [NotebookOutput] = [], metadataJSON: String = "{}", hasStoredId: Bool = true) {
        self.id = id
        self.kind = kind
        self.source = source
        self.executionCount = executionCount
        self.outputs = outputs
        self.metadataJSON = metadataJSON
        self.hasStoredId = hasStoredId
    }
}

/// A Jupyter notebook (nbformat 4): reads and writes the JSON, keeping notebook metadata, cell metadata and
/// outputs as they were.
public struct IpynbDocument: Sendable, Equatable {
    public var cells: [IpynbCell]
    /// The notebook `metadata` object as JSON text.
    public var metadataJSON: String
    public var nbformat: Int
    public var nbformatMinor: Int

    public init(cells: [IpynbCell] = [], metadataJSON: String = "{}", nbformat: Int = 4, nbformatMinor: Int = 5) {
        self.cells = cells
        self.metadataJSON = metadataJSON
        self.nbformat = nbformat
        self.nbformatMinor = nbformatMinor
    }

    /// An empty notebook for `languageId` (`python`, `r`, `julia`) with one empty code cell.
    public static func empty(languageId: String) -> IpynbDocument {
        let spec: (kernel: String, display: String, name: String)
        switch languageId {
        case "r": spec = ("ir", "R", "R")
        case "julia": spec = ("julia", "Julia", "julia")
        default: spec = ("python3", "Python 3", "python")
        }
        let metadata: [String: Any] = [
            "kernelspec": ["name": spec.kernel, "display_name": spec.display, "language": spec.name],
            "language_info": ["name": spec.name],
        ]
        return IpynbDocument(cells: [IpynbCell(kind: .code)], metadataJSON: json(metadata))
    }

    /// The pack id of the notebook's language, from `language_info` or `kernelspec`; Python when unknown.
    public var languageId: String {
        let metadata = Self.object(metadataJSON)
        let info = (metadata["language_info"] as? [String: Any])?["name"] as? String
        let spec = (metadata["kernelspec"] as? [String: Any])?["language"] as? String
        switch (info ?? spec ?? "python").lowercased() {
        case "r": return "r"
        case "julia": return "julia"
        default: return "python"
        }
    }

    /// Reads nbformat 4 JSON; nil when it is not valid JSON, not an object or has another major version.
    public static func parse(_ data: Data) -> IpynbDocument? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let major = root["nbformat"] as? Int ?? 4
        guard major == 4 else { return nil }
        var cells: [IpynbCell] = []
        for raw in (root["cells"] as? [[String: Any]]) ?? [] {
            let kind = NotebookCellKind(rawValue: raw["cell_type"] as? String ?? "code") ?? .code
            let outputs = ((raw["outputs"] as? [[String: Any]]) ?? []).compactMap { NotebookOutput(object: $0) }
            let storedId = raw["id"] as? String
            var cell = IpynbCell(kind: kind, source: joined(raw["source"]), executionCount: raw["execution_count"] as? Int,
                                 outputs: outputs, metadataJSON: json(raw["metadata"] as? [String: Any] ?? [:]),
                                 hasStoredId: storedId != nil)
            if let storedId { cell.id = storedId }
            cells.append(cell)
        }
        return IpynbDocument(cells: cells, metadataJSON: json(root["metadata"] as? [String: Any] ?? [:]),
                             nbformat: major, nbformatMinor: root["nbformat_minor"] as? Int ?? 5)
    }

    /// The notebook as JSON (two-space indent, sorted keys, trailing newline, like Jupyter).
    public func serialized() -> Data {
        var list: [[String: Any]] = []
        for cell in cells {
            var object: [String: Any] = [
                "cell_type": cell.kind.rawValue,
                "metadata": Self.object(cell.metadataJSON),
                "source": Self.splitLines(cell.source),
            ]
            if cell.hasStoredId || nbformatMinor >= 5 { object["id"] = cell.id }
            if cell.kind == .code {
                if let count = cell.executionCount { object["execution_count"] = count } else { object["execution_count"] = NSNull() }
                object["outputs"] = cell.outputs.map { Self.object($0.rawJSON) }
            }
            list.append(object)
        }
        let root: [String: Any] = [
            "cells": list,
            "metadata": Self.object(metadataJSON),
            "nbformat": nbformat,
            "nbformat_minor": nbformatMinor,
        ]
        let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = (try? JSONSerialization.data(withJSONObject: root, options: options)) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }

    /// The code of every code cell of the notebook's language as `(index, code)` for `NotebookRunner.script`.
    public func runnableCells(upTo last: Int? = nil, onlyIndex: Int? = nil) -> [(index: Int, code: String)] {
        var out: [(index: Int, code: String)] = []
        for (i, cell) in cells.enumerated() where cell.kind == .code {
            if let onlyIndex, i != onlyIndex { continue }
            if let last, i > last { continue }
            out.append((i, cell.source))
        }
        return out
    }

    // MARK: Helpers

    /// Lines of `text` as nbformat stores them: every line keeps its `\n` except the last.
    static func splitLines(_ text: String) -> [String] {
        if text.isEmpty { return [] }
        var parts = text.components(separatedBy: "\n")
        var out: [String] = []
        let last = parts.removeLast()
        for p in parts { out.append(p + "\n") }
        if !last.isEmpty { out.append(last) }
        return out
    }

    /// A string or an array of strings joined.
    static func joined(_ value: Any?) -> String {
        if let s = value as? String { return s }
        if let a = value as? [String] { return a.joined() }
        return ""
    }

    static func json(_ object: [String: Any]) -> String {
        let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: options),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    static func object(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return object
    }

    /// `text` without ANSI color sequences (`ESC [ … m`), which Jupyter puts into tracebacks.
    static func stripANSI(_ text: String) -> String {
        var out = ""
        var iterator = text.unicodeScalars.makeIterator()
        while let scalar = iterator.next() {
            if scalar == "\u{1B}" {
                guard let next = iterator.next() else { break }
                if next == "[" {
                    while let c = iterator.next() {
                        if (c.value >= 0x40 && c.value <= 0x7E) { break }
                    }
                }
                continue
            }
            out.unicodeScalars.append(scalar)
        }
        return out
    }
}
