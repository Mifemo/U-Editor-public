import Foundation

/// Read access to a zip container (docx, xlsx, epub, ipa…).
public protocol ZipArchive: Sendable {
    /// Entry names in archive order (directories end with "/").
    func entryNames() throws -> [String]
    /// The bytes of one entry.
    func read(_ entry: String) throws -> Data
}

/// `unzip` / `zip` through Process.
public struct ShellZipArchive: ZipArchive {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func entryNames() throws -> [String] {
        let output = try ExternalTool.run("unzip", arguments: ["-Z1", url.path])
        return decodeText(output).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    public func read(_ entry: String) throws -> Data {
        // unzip treats names as patterns: escape the wildcard characters.
        var escaped = ""
        for ch in entry {
            if "*?[]\\".contains(ch) { escaped.append("\\") }
            escaped.append(ch)
        }
        return try ExternalTool.run("unzip", arguments: ["-p", url.path, escaped])
    }

    /// Writes a new archive with `entries` in the given order (put "mimetype" first for epub/odt).
    public static func write(entries: [(name: String, data: Data)], to destination: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("formatkit-zip-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for entry in entries {
            let file = staging.appendingPathComponent(entry.name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try entry.data.write(to: file)
        }
        try? fm.removeItem(at: destination)
        var names = entries.map { $0.name }
        // EPUB (OCF) and ODF require "mimetype" first and stored uncompressed: add it alone with -0, then append the rest.
        if names.first == "mimetype" {
            _ = try ExternalTool.run(
                "zip", arguments: ["-q", "-X", "-D", "-0", destination.path, "mimetype"], currentDirectory: staging)
            names.removeFirst()
        }
        if !names.isEmpty {
            _ = try ExternalTool.run(
                "zip", arguments: ["-q", "-X", "-D", destination.path] + names, currentDirectory: staging)
        }
    }
}
