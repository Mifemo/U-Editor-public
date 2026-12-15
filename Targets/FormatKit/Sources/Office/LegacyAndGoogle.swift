import Foundation

/// Legacy binary Office files (doc, xls, ppt) through `textutil` (macOS, doc only) or `soffice --headless`.
public enum LegacyConverter {
    /// Locations of LibreOffice besides PATH.
    static let sofficeCandidates = [
        "/Applications/LibreOffice.app/Contents/MacOS/soffice", "/opt/homebrew/bin/soffice", "/usr/local/bin/soffice",
    ]

    public static func findSoffice() -> String? {
        for name in ["soffice", "libreoffice"] {
            if let path = ExternalTool.find(name) { return path }
        }
        return sofficeCandidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Converts `data` (a file with extension `sourceExtension`) to `targetExtension` and returns the result.
    public static func convert(_ data: Data, from sourceExtension: String, to targetExtension: String) throws -> Data {
        guard let soffice = findSoffice() else {
            throw FormatError.toolMissing(
                tool: "soffice", hint: "Install LibreOffice to open legacy Office files: brew install --cask libreoffice")
        }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("formatkit-legacy-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let input = work.appendingPathComponent("input." + sourceExtension)
        try data.write(to: input)
        let profile = work.appendingPathComponent("profile")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: soffice)
        process.arguments = [
            "-env:UserInstallation=" + profile.absoluteString, "--headless", "--convert-to", targetExtension,
            "--outdir", work.path, input.path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw FormatError.toolFailed(tool: "soffice", status: -1) }
        process.waitUntilExit()
        let output = work.appendingPathComponent("input." + targetExtension)
        guard process.terminationStatus == 0, let result = try? Data(contentsOf: output) else {
            throw FormatError.toolFailed(tool: "soffice", status: process.terminationStatus)
        }
        return result
    }

    /// Word 97-2003 as HTML through macOS `textutil`; nil elsewhere or on failure.
    static func textutilHTML(_ data: Data) -> String? {
        #if os(macOS)
        guard let tool = ExternalTool.find("textutil") else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("formatkit-\(UUID().uuidString).doc")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-convert", "html", "-stdout", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(data: output, encoding: .utf8) : nil
        #else
        return nil
        #endif
    }
}

/// Google Drive pointer files (.gdoc, .gsheet, .gslides): JSON with the document URL.
public struct GoogleLink: Sendable, Equatable {
    public enum Kind: String, Sendable { case document, spreadsheet, presentation }

    public var kind: Kind
    public var documentID: String?
    public var url: URL

    public init(kind: Kind, documentID: String?, url: URL) {
        self.kind = kind
        self.documentID = documentID
        self.url = url
    }

    public static func kind(forExtension ext: String) -> Kind? {
        switch ext.lowercased() {
        case "gdoc": return .document
        case "gsheet": return .spreadsheet
        case "gslides": return .presentation
        default: return nil
        }
    }

    /// Parses the pointer JSON (`url`, `doc_id` or `resource_id`).
    public static func parse(_ data: Data, kind: Kind) throws -> GoogleLink {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw FormatError.parse("Not a Google Drive pointer file.")
        }
        var id = object["doc_id"] as? String
        if id == nil, let resource = object["resource_id"] as? String {
            id = resource.split(separator: ":").last.map(String.init)
        }
        if let text = object["url"] as? String, let url = URL(string: text) {
            return GoogleLink(kind: kind, documentID: id, url: url)
        }
        guard let id, let url = URL(string: "https://docs.google.com/\(pathComponent(kind))/d/\(id)/edit") else {
            throw FormatError.parse("The pointer file has no URL.")
        }
        return GoogleLink(kind: kind, documentID: id, url: url)
    }

    private static func pathComponent(_ kind: Kind) -> String {
        switch kind {
        case .document: return "document"
        case .spreadsheet: return "spreadsheets"
        case .presentation: return "presentation"
        }
    }

    /// Direct export link in the Office format (needs a signed-in browser).
    public var exportURL: URL? {
        guard let documentID else { return nil }
        let base = "https://docs.google.com/\(GoogleLink.pathComponent(kind))/d/\(documentID)"
        switch kind {
        case .document: return URL(string: base + "/export?format=docx")
        case .spreadsheet: return URL(string: base + "/export?format=xlsx")
        case .presentation: return URL(string: base + "/export/pptx")
        }
    }

    /// Markdown page with the link and the export hint.
    public var markdown: String {
        let title: String
        switch kind {
        case .document: title = "Google Docs document"
        case .spreadsheet: title = "Google Sheets spreadsheet"
        case .presentation: title = "Google Slides presentation"
        }
        var text = "# \(title)\n\nThis file only points to an online document.\n\n[Open in browser](\(url.absoluteString))\n"
        if let export = exportURL {
            text += "\nTo edit it here, download a copy: [Export as Office file](\(export.absoluteString)), or use Google Takeout (plain docx/xlsx/pptx files).\n"
        }
        return text
    }
}
