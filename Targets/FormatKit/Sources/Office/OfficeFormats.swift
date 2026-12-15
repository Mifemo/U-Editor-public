import Foundation

/// Office-style containers read to Markdown (documents, outlines, iWork text) or tables (spreadsheets).
public struct OfficeFormat: DocumentFormat {
    public enum Kind: String, Sendable, CaseIterable {
        case docx, odt, fodt, xlsx, ods, pptx, odp, epub, iwork
    }

    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public var id: String { kind.rawValue }

    public var name: String {
        switch kind {
        case .docx: return "Word Document"
        case .odt: return "OpenDocument Text"
        case .fodt: return "Flat OpenDocument Text"
        case .xlsx: return "Excel Workbook"
        case .ods: return "OpenDocument Spreadsheet"
        case .pptx: return "PowerPoint Presentation"
        case .odp: return "OpenDocument Presentation"
        case .epub: return "EPUB"
        case .iwork: return "iWork Document"
        }
    }

    public var extensions: [String] {
        switch kind {
        case .docx: return ["docx", "docm", "dotx"]
        case .odt: return ["odt", "ott"]
        case .fodt: return ["fodt"]
        case .xlsx: return ["xlsx", "xlsm"]
        case .ods: return ["ods"]
        case .pptx: return ["pptx", "pptm"]
        case .odp: return ["odp"]
        case .epub: return ["epub"]
        case .iwork: return ["pages", "numbers", "key"]
        }
    }

    public var capabilities: FormatCapabilities { [.view, .toMarkdown] }

    /// Documents give `.markdown`; a spreadsheet with one sheet gives `.table`, with several sheets `.markdown`
    /// (one section per sheet; use `SpreadsheetReader` for the tables); iWork without readable text gives the preview as `.binary` (PDF).
    public func read(_ data: Data) throws -> FormatDocument {
        let kind = self.kind
        if kind == .fodt { return .markdown(try OpenDocumentReader.markdown(fromFODT: data)) }
        return try OfficeArchive.withData(data) { (archive: any ZipArchive) throws -> FormatDocument in
            switch kind {
            case .docx: return .markdown(try DocxReader.markdown(from: archive))
            case .odt: return .markdown(try OpenDocumentReader.markdown(fromODT: archive))
            case .xlsx: return SheetDocument.make(try SpreadsheetReader.sheets(fromXLSX: archive))
            case .ods: return SheetDocument.make(try OpenDocumentReader.sheets(fromODS: archive))
            case .pptx: return .markdown(try PresentationReader.markdown(fromPPTX: archive))
            case .odp: return .markdown(try PresentationReader.markdown(fromODP: archive))
            case .epub: return .markdown(try EpubReader.markdown(from: archive))
            case .iwork:
                let text = IWorkReader.markdown(from: archive)
                if !text.isEmpty { return .markdown(text) }
                if let pdf = IWorkReader.previewPDF(from: archive) { return .binary(pdf) }
                throw FormatError.unsupported("iWork file without text or preview")
            case .fodt: throw FormatError.unsupported("flat OpenDocument in a zip")
            }
        }
    }
}

/// doc / xls / ppt (binary Office 97-2003) through textutil or LibreOffice.
public struct LegacyOfficeFormat: DocumentFormat {
    public enum Kind: String, Sendable, CaseIterable { case doc, xls, ppt }

    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public var id: String { "legacy-" + kind.rawValue }
    public var name: String {
        switch kind {
        case .doc: return "Word 97-2003 Document"
        case .xls: return "Excel 97-2003 Workbook"
        case .ppt: return "PowerPoint 97-2003 Presentation"
        }
    }
    public var extensions: [String] { [kind.rawValue] }
    public var capabilities: FormatCapabilities { [.view, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        if kind == .doc, let html = LegacyConverter.textutilHTML(data) {
            return .markdown(HTMLText.convert(html, markdown: true))
        }
        let target: OfficeFormat.Kind
        let targetExtension: String
        switch kind {
        case .doc: target = .docx; targetExtension = "docx"
        case .xls: target = .xlsx; targetExtension = "xlsx"
        case .ppt: target = .pptx; targetExtension = "pptx"
        }
        let converted = try LegacyConverter.convert(data, from: kind.rawValue, to: targetExtension)
        return try OfficeFormat(kind: target).read(converted)
    }
}

/// Google Drive pointer files: a page with the link to open in the browser.
public struct GoogleLinkFormat: DocumentFormat {
    public let kind: GoogleLink.Kind

    public init(kind: GoogleLink.Kind) {
        self.kind = kind
    }

    public var id: String { "google-" + kind.rawValue }
    public var name: String {
        switch kind {
        case .document: return "Google Docs Link"
        case .spreadsheet: return "Google Sheets Link"
        case .presentation: return "Google Slides Link"
        }
    }
    public var extensions: [String] {
        switch kind {
        case .document: return ["gdoc"]
        case .spreadsheet: return ["gsheet"]
        case .presentation: return ["gslides"]
        }
    }
    public var capabilities: FormatCapabilities { [.view, .toMarkdown] }

    public func read(_ data: Data) throws -> FormatDocument {
        .markdown(try GoogleLink.parse(data, kind: kind).markdown)
    }
}

public enum OfficeFormats {
    public static let all: [any DocumentFormat] = {
        var formats: [any DocumentFormat] = []
        for kind in OfficeFormat.Kind.allCases { formats.append(OfficeFormat(kind: kind)) }
        for kind in LegacyOfficeFormat.Kind.allCases { formats.append(LegacyOfficeFormat(kind: kind)) }
        formats.append(GoogleLinkFormat(kind: .document))
        formats.append(GoogleLinkFormat(kind: .spreadsheet))
        formats.append(GoogleLinkFormat(kind: .presentation))
        return formats
    }()
}

/// Converts a file to another format chosen by the file extensions (used by `u-editor convert`).
public enum FormatConverter {
    public static func convert(input: URL, output: URL, registry: FormatRegistry = .standard) throws {
        let data = try Data(contentsOf: input)
        guard let document = try registry.read(fileName: input.lastPathComponent, data: data) else {
            throw FormatError.unsupported("reading .\(input.pathExtension.lowercased()) files")
        }
        let result = try render(document, toExtension: output.pathExtension, registry: registry)
        try result.write(to: output, options: .atomic)
    }

    public static func render(_ document: FormatDocument, toExtension ext: String, registry: FormatRegistry = .standard) throws -> Data {
        let key = ext.lowercased()
        switch key {
        case "md", "markdown", "txt":
            if case .binary = document { throw FormatError.unsupported("converting this file to text (it has no text, only a preview)") }
            return Data(FormatMarkdown.render(document).utf8)
        case "csv", "tsv", "psv":
            guard case .table(let table) = document else {
                throw FormatError.unsupported("converting to .\(key) needs a spreadsheet or table as input")
            }
            let delimiter: Character = key == "csv" ? "," : (key == "tsv" ? "\t" : "|")
            return Data(delimited(table, delimiter: delimiter).utf8)
        case "pdf":
            if case .binary(let pdf) = document { return pdf }
        default:
            break
        }
        if let format = registry.format(forExtension: key), format.capabilities.contains(.export) {
            return try format.write(document)
        }
        throw FormatError.unsupported("writing .\(key) files")
    }

    /// RFC 4180 quoting.
    public static func delimited(_ table: TableModel, delimiter: Character) -> String {
        func field(_ value: String) -> String {
            guard value.contains(delimiter) || value.contains("\"") || value.contains("\n") || value.contains("\r") else { return value }
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        var lines: [String] = []
        if !table.header.isEmpty { lines.append(table.header.map(field).joined(separator: String(delimiter))) }
        for row in table.rows { lines.append(row.map(field).joined(separator: String(delimiter))) }
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
