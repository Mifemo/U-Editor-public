#if canImport(AppKit)
import AppKit

/// Exports Markdown content to RTF.
public final class RTFExporter {
    private let renderer: HTMLRenderer

    public init(theme: HTMLRenderer.Theme = .light) {
        self.renderer = HTMLRenderer(theme: theme)
    }

    public func exportToData(markdown: String) throws -> Data {
        let html = renderer.render(markdown: markdown)
        return try exportHTMLToData(html)
    }

    public func exportToData(latex: String) throws -> Data {
        let html = renderer.render(latex: latex)
        return try exportHTMLToData(html)
    }

    public func exportHTMLToData(_ html: String) throws -> Data {
        guard let htmlData = html.data(using: .utf8) else {
            throw RTFExportError.encodingFailed
        }

        let attributed = try NSAttributedString(
            data: htmlData,
            options: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue
            ],
            documentAttributes: nil
        )

        return try attributed.data(
            from: NSRange(location: 0, length: attributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
    }
}

public enum RTFExportError: Error, LocalizedError {
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Failed to encode HTML content as UTF-8 during RTF export."
        }
    }
}

/// Exports Markdown/LaTeX content to Apple Pages (`.pages`) documents.
public final class PagesExporter {
    private let rtfExporter: RTFExporter

    public init(theme: HTMLRenderer.Theme = .light) {
        self.rtfExporter = RTFExporter(theme: theme)
    }

    public func export(markdown: String, to outputURL: URL) throws {
        let data = try rtfExporter.exportToData(markdown: markdown)
        try exportRTFDataToPages(data, outputURL: outputURL)
    }

    public func export(latex: String, to outputURL: URL) throws {
        let data = try rtfExporter.exportToData(latex: latex)
        try exportRTFDataToPages(data, outputURL: outputURL)
    }

    private func exportRTFDataToPages(_ data: Data, outputURL: URL) throws {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDirectory) }

        let tempRTFURL = tempDirectory.appendingPathComponent("export.rtf")
        try data.write(to: tempRTFURL)

        if fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }

        let script = """
        on run argv
            set inputPath to POSIX file (item 1 of argv)
            set outputPath to POSIX file (item 2 of argv)
            tell application "Pages"
                set docRef to open inputPath
                save docRef in outputPath
                close docRef saving no
            end tell
        end run
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, "--", tempRTFURL.path, outputURL.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw PagesExportError.automationUnavailable
        }

        if process.terminationStatus != 0 {
            let fallback = "AppleScript failed with exit code \(process.terminationStatus)."
            let message = readErrorOutput(from: errorPipe) ?? fallback
            throw PagesExportError.exportFailed(message)
        }
    }

    private func readErrorOutput(from pipe: Pipe) -> String? {
        let errorMessage = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (errorMessage?.isEmpty == false) ? errorMessage : nil
    }
}

public enum PagesExportError: Error, LocalizedError {
    case automationUnavailable
    case encodingFailed
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .automationUnavailable:
            return "Pages export automation is unavailable (ensure Apple Pages is installed and script automation is allowed)."
        case .encodingFailed:
            return "Failed to encode HTML content as UTF-8 during Pages export."
        case .exportFailed(let message):
            return "Pages export failed: \(message)"
        }
    }
}

/// Exports Markdown/LaTeX content to Microsoft Word (`.docx`) documents.
public final class WordExporter {
    private let rtfExporter: RTFExporter

    public init(theme: HTMLRenderer.Theme = .light) {
        self.rtfExporter = RTFExporter(theme: theme)
    }

    public func export(markdown: String, to outputURL: URL) throws {
        let data = try rtfExporter.exportToData(markdown: markdown)
        try exportRTFDataToWord(data, outputURL: outputURL)
    }

    public func export(latex: String, to outputURL: URL) throws {
        let data = try rtfExporter.exportToData(latex: latex)
        try exportRTFDataToWord(data, outputURL: outputURL)
    }

    private func exportRTFDataToWord(_ data: Data, outputURL: URL) throws {
        let fileManager = FileManager.default
        let tempDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: tempDirectory) }

        let tempRTFURL = tempDirectory.appendingPathComponent("export.rtf")
        try data.write(to: tempRTFURL)

        if fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        process.arguments = ["-convert", "docx", "-output", outputURL.path, tempRTFURL.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw WordExportError.automationUnavailable
        }

        if process.terminationStatus != 0 {
            let fallback = "textutil failed with exit code \(process.terminationStatus)."
            let message = readErrorOutput(from: errorPipe) ?? fallback
            throw WordExportError.exportFailed(message)
        }
    }

    private func readErrorOutput(from pipe: Pipe) -> String? {
        let errorMessage = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (errorMessage?.isEmpty == false) ? errorMessage : nil
    }
}

public enum WordExportError: Error, LocalizedError {
    case automationUnavailable
    case encodingFailed
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .automationUnavailable:
            return "Word export is unavailable (textutil could not be launched)."
        case .encodingFailed:
            return "Failed to encode HTML content as UTF-8 during Word export."
        case .exportFailed(let message):
            return "Word export failed: \(message)"
        }
    }
}
#endif
