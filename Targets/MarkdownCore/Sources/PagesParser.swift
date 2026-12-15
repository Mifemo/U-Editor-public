#if canImport(AppKit)
import AppKit
import Foundation

/// Converts Apple Pages (`.pages`) documents to Markdown text.
///
/// Uses AppleScript to instruct the Pages application to export the document
/// to a temporary RTF file, then delegates to `RTFParser` to convert that
/// RTF data to Markdown.  This means Pages must be installed on the system.
public struct PagesParser {

    public init() {}

    // MARK: - Public API

    /// Convert a Pages document at a file URL to Markdown.
    ///
    /// - Parameter url: The file URL of the `.pages` document.
    /// - Returns: A Markdown string.
    /// - Throws: `PagesParseError` if Pages is unavailable or the export fails.
    public func convertToMarkdown(contentsOf url: URL) throws -> String {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory,
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let tempRTFURL = tempDirectory.appendingPathComponent("export.rtf")
        try exportToRTF(from: url, to: tempRTFURL)

        let rtfData = try Data(contentsOf: tempRTFURL)
        return RTFParser().convertToMarkdown(rtfData: rtfData)
    }

    /// Convert Pages document data to Markdown.
    ///
    /// Writes the data to a temporary file and then calls
    /// `convertToMarkdown(contentsOf:)`.
    ///
    /// - Parameter pagesData: The raw `.pages` file data.
    /// - Returns: A Markdown string.
    /// - Throws: `PagesParseError` if Pages is unavailable or the export fails.
    public func convertToMarkdown(pagesData: Data) throws -> String {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory,
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let tempPagesURL = tempDirectory.appendingPathComponent("import.pages")
        try pagesData.write(to: tempPagesURL)
        return try convertToMarkdown(contentsOf: tempPagesURL)
    }

    // MARK: - AppleScript Export

    private func exportToRTF(from inputURL: URL, to outputURL: URL) throws {
        let script = """
        on run argv
            set inputPath to POSIX file (item 1 of argv)
            set outputPath to POSIX file (item 2 of argv)
            tell application "Pages"
                set docRef to open inputPath
                export docRef to outputPath as RTF
                close docRef saving no
            end tell
        end run
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, "--", inputURL.path, outputURL.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw PagesParseError.automationUnavailable
        }

        guard process.terminationStatus == 0 else {
            let fallback = "AppleScript failed with exit code \(process.terminationStatus)."
            let message = readErrorOutput(from: errorPipe) ?? fallback
            throw PagesParseError.exportFailed(message)
        }
    }

    private func readErrorOutput(from pipe: Pipe) -> String? {
        let message = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                             encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (message?.isEmpty == false) ? message : nil
    }
}

// MARK: - Errors

public enum PagesParseError: Error, LocalizedError {
    case automationUnavailable
    case exportFailed(String)
    case fileReadFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .automationUnavailable:
            return "Pages import automation is unavailable (ensure Apple Pages is installed and script automation is allowed)."
        case .exportFailed(let message):
            return "Pages import failed: \(message)"
        case .fileReadFailed(let url):
            return "Failed to read Pages file at \(url.path)."
        }
    }
}
#endif
