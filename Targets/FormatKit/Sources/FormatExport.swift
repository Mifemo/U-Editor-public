import Foundation

/// Routes "export this text as .ext" through the FormatKit writers. Callers keep their old exporter as the
/// fallback when this throws `FormatError.unsupported`.
public enum FormatExport {
    /// Extensions that `write` can produce from Markdown text (no registry lookup of the source needed).
    public static let markdownTargets: Set<String> = ["docx", "odt", "epub", "xlsx", "ods", "csv", "tsv"]

    /// True when `write` may handle `targetExtension` for a source with `sourceExtension`.
    public static func canWrite(targetExtension: String, sourceExtension: String = "md",
                                registry: FormatRegistry = .standard) -> Bool {
        let target = targetExtension.lowercased()
        if sourceIsMarkdown(sourceExtension), markdownTargets.contains(target) { return true }
        return sameFormatWriter(target: target, source: sourceExtension, registry: registry) != nil
    }

    /// Writes `text` to `url` in the format of `url`'s extension.
    /// - Markdown sources: docx, odt, epub, and xlsx, ods, csv, tsv (from the first pipe table).
    /// - Other sources: the registry writer when source and target are the same format (e.g. json to json).
    /// - Throws: `FormatError.unsupported` when no writer applies, `toolMissing` when `zip` is absent.
    public static func write(text: String, sourceExtension: String = "md", title: String? = nil, to url: URL,
                             registry: FormatRegistry = .standard) throws {
        let target = url.pathExtension.lowercased()
        if sourceIsMarkdown(sourceExtension) {
            if let package = MarkdownExportFormat(rawValue: target) {
                try package.write(markdown: text, title: title, to: url)
                return
            }
            if ["xlsx", "ods", "csv", "tsv"].contains(target) {
                guard let table = firstTable(in: text) else {
                    throw FormatError.unsupported("exporting to .\(target) needs a Markdown table in the document")
                }
                switch target {
                case "xlsx": try XLSXWriter.write(table, to: url)
                case "ods": try ODSWriter.write(table, to: url)
                default:
                    let data = try FormatConverter.render(.table(table), toExtension: target, registry: registry)
                    try data.write(to: url, options: .atomic)
                }
                return
            }
        }
        guard let format = sameFormatWriter(target: target, source: sourceExtension, registry: registry) else {
            throw FormatError.unsupported("writing .\(target) files from .\(sourceExtension.lowercased())")
        }
        try format.write(.text(text)).write(to: url, options: .atomic)
    }

    /// The first pipe table of `markdown`, or nil.
    public static func firstTable(in markdown: String) -> TableModel? {
        let lines = markdown.components(separatedBy: .newlines)
        var index = 0
        while index + 1 < lines.count {
            if isRow(lines[index]), isSeparator(lines[index + 1]) {
                var rows: [[String]] = []
                var next = index + 2
                while next < lines.count, isRow(lines[next]) {
                    rows.append(cells(lines[next]))
                    next += 1
                }
                return TableModel(header: cells(lines[index]), rows: rows)
            }
            index += 1
        }
        return nil
    }

    private static func sourceIsMarkdown(_ ext: String) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(ext.lowercased())
    }

    private static func sameFormatWriter(target: String, source: String, registry: FormatRegistry) -> (any DocumentFormat)? {
        guard let format = registry.format(forExtension: target), format.capabilities.contains(.export),
              format.capabilities.contains(.editText), format.extensions.contains(source.lowercased()) else { return nil }
        return format
    }

    private static func isRow(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("|")
    }

    private static func isSeparator(_ line: String) -> Bool {
        guard isRow(line) else { return false }
        let allowed = Set("|-: \t")
        return line.contains("-") && line.allSatisfy { allowed.contains($0) }
    }

    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
