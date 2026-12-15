import Foundation
import LanguageKit

#if os(macOS)

/// Runs the `synctex` command line tool of a TeX installation for forward and inverse search.
enum LaTeXSyncTeX {
    private static let searchDirs = ["/Library/TeX/texbin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/local/texlive/bin", "/usr/bin"]

    /// The `synctex` executable, or nil when no TeX installation has it.
    static func tool(named name: String = "synctex") -> URL? {
        for dir in searchDirs {
            let path = "\(dir)/\(name)"
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    /// Where `line` (1-based) of `file` ended up in `pdf`.
    static func forward(line: Int, column: Int, file: String, pdf: URL) async -> SyncTeXPosition? {
        let args = SyncTeX.forwardArguments(line: line, column: column, file: file, pdf: pdf.path)
        guard let output = await run(args) else { return nil }
        return SyncTeX.parseForward(output)
    }

    /// The source place at `x`/`y` (PDF points from the page's top left) of `page` (1-based) in `pdf`.
    static func inverse(page: Int, x: Double, y: Double, pdf: URL) async -> SyncTeXSource? {
        let args = SyncTeX.inverseArguments(page: page, x: x, y: y, pdf: pdf.path)
        guard let output = await run(args) else { return nil }
        return SyncTeX.parseInverse(output)
    }

    /// Words of a saved file according to `texcount` (nil when it is not installed).
    static func texcountWords(file: String) async -> Int? {
        guard let output = await run(["-brief", "-sum", "-1", file], tool: tool(named: "texcount")) else { return nil }
        return LaTeXTools.parseTexcount(output)
    }

    private static func run(_ arguments: [String], tool explicit: URL? = nil) async -> String? {
        guard let tool = explicit ?? tool() else { return nil }
        return await Task.detached { () -> String? in
            let process = Process()
            process.executableURL = tool
            process.arguments = arguments
            process.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}

#endif
