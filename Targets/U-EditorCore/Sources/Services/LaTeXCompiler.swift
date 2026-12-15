import Foundation
import LanguageKit

#if os(macOS)

/// Compiles `.tex` sources to PDF with a locally installed TeX engine.
/// Runs in the source file's directory, so `\includegraphics`, `\input`
/// and TikZ externalized figures resolve relative to the document.
/// Prefers LuaLaTeX/XelaTeX for full Unicode (emoji) support.
public enum LaTeXCompiler {

    /// Compile outcome: the PDF URL (nil on failure) and the engine log.
    public struct Result: Sendable {
        public let pdfURL: URL?
        public let log: String
        /// The temporary copy of the source that was compiled (SyncTeX names this file).
        public let texURL: URL?
        public var succeeded: Bool { pdfURL != nil }
    }

    /// Why compilation could not start: no TeX engine (lualatex/xelatex/pdflatex) was found.
    public enum CompileError: LocalizedError {
        case noEngine
        case noLatexmk
        public var errorDescription: String? {
            switch self {
            case .noEngine: return "No TeX engine found. Install MacTeX or BasicTeX (lualatex/xelatex/pdflatex)."
            case .noLatexmk: return "latexmk not found. Install MacTeX or BasicTeX (tlmgr install latexmk) to build on save."
            }
        }
    }

    /// `latexmk` (reruns the engine, runs biber/bibtex), when installed.
    public static func findLatexmk() -> URL? {
        for dir in searchDirs {
            let path = "\(dir)/latexmk"
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    private static let searchDirs = [
        "/Library/TeX/texbin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/local/texlive/bin", "/usr/bin"
    ]

    /// First available engine, honouring a `% !TEX program = …` magic comment.
    public static func findEngine(for source: String) -> URL? {
        var names = ["lualatex", "xelatex", "pdflatex"]
        if let name = LaTeXMagicComments.parse(source).program, ["lualatex", "xelatex", "pdflatex", "latex"].contains(name) {
            names.insert(name, at: 0)
        }
        for name in names {
            for dir in searchDirs {
                let path = "\(dir)/\(name)"
                if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }

    /// The longest a compile may run (a document with an endless loop must not keep an engine running).
    public static let timeout: TimeInterval = 120

    /// Compile `source`. `directory` is the document's folder (working dir for relative paths); the PDF is written
    /// to a temp folder of its own, so compiles running at the same time cannot overwrite each other's files.
    /// Cancelling the calling task (or the timeout) terminates the engine.
    /// With `useLatexmk` the build runs through `latexmk` (rerun until references settle, biber/bibtex as needed).
    public static func compile(source: String, in directory: URL?, useLatexmk: Bool = false) async throws -> Result {
        let engineURL = useLatexmk ? findLatexmk() : findEngine(for: source)
        guard let engine = engineURL else { throw useLatexmk ? CompileError.noLatexmk : CompileError.noEngine }
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("u-editor-latex", isDirectory: true)
        removeOldOutput(in: parent)
        let outDir = parent.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let jobName = "document"
        let texURL = outDir.appendingPathComponent("\(jobName).tex")
        try source.write(to: texURL, atomically: true, encoding: .utf8)

        let workDir = directory ?? outDir
        let running = RunningProcess()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let process = Process()
                process.executableURL = engine
                if useLatexmk {
                    process.arguments = LaTeXCitations.latexmkArguments(
                        program: LaTeXMagicComments.parse(source).program, outputDirectory: outDir.path,
                        jobName: jobName, source: texURL.path)
                } else {
                    process.arguments = [
                        "-interaction=nonstopmode", "-halt-on-error", "-file-line-error", "-synctex=1",
                        "-output-directory=\(outDir.path)", "-jobname=\(jobName)", texURL.path
                    ]
                }
                process.currentDirectoryURL = workDir
                var env = ProcessInfo.processInfo.environment
                // Let the engine find images/inputs next to the document and in the temp dir.
                env["TEXINPUTS"] = "\(workDir.path)//:\(outDir.path)//:" + (env["TEXINPUTS"] ?? "")
                env["BIBINPUTS"] = "\(workDir.path)//:\(outDir.path)//:" + (env["BIBINPUTS"] ?? "")
                env["BSTINPUTS"] = "\(workDir.path)//:" + (env["BSTINPUTS"] ?? "")
                env["PATH"] = (searchDirs + [env["PATH"] ?? ""]).joined(separator: ":")
                process.environment = env

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                process.standardInput = FileHandle.nullDevice

                var data = Data()
                let lock = NSLock()
                pipe.fileHandleForReading.readabilityHandler = { h in
                    let chunk = h.availableData
                    lock.lock(); data.append(chunk); lock.unlock()
                }
                process.terminationHandler = { p in
                    pipe.fileHandleForReading.readabilityHandler = nil
                    lock.lock()
                    data.append(pipe.fileHandleForReading.readDataToEndOfFile())
                    var log = String(decoding: data, as: UTF8.self)
                    lock.unlock()
                    if running.timedOut {
                        log += "\n\nStopped after \(Int(timeout)) seconds."
                    }
                    if running.cancelled {
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    let pdf = outDir.appendingPathComponent("\(jobName).pdf")
                    let ok = p.terminationStatus == 0 && FileManager.default.fileExists(atPath: pdf.path)
                    cont.resume(returning: Result(pdfURL: ok ? pdf : nil, log: log, texURL: texURL))
                }
                do {
                    try process.run()
                    running.started(process)
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { running.stop(timedOut: true) }
                } catch {
                    cont.resume(throwing: error)
                }
            }
        } onCancel: {
            running.stop(timedOut: false)
        }
    }

    /// Output folders of earlier compiles (older than ten minutes: a preview may still show a newer one).
    private static func removeOldOutput(in parent: URL) {
        let fileManager = FileManager.default
        guard let items = try? fileManager.contentsOfDirectory(at: parent, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let limit = Date().addingTimeInterval(-600)
        for item in items {
            let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if modified < limit { try? fileManager.removeItem(at: item) }
        }
    }

    /// The engine process of one compile, stopped on cancellation or timeout.
    private final class RunningProcess: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var stopRequested = false
        private(set) var cancelled = false
        private(set) var timedOut = false

        func started(_ process: Process) {
            lock.lock()
            self.process = process
            let stop = stopRequested
            lock.unlock()
            if stop { process.terminate() }
        }

        func stop(timedOut: Bool) {
            lock.lock()
            stopRequested = true
            if timedOut { self.timedOut = true } else { cancelled = true }
            let process = self.process
            lock.unlock()
            if let process, process.isRunning { process.terminate() }
        }
    }
}

#endif
