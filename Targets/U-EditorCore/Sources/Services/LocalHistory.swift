import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// File ▸ Local History…: a copy of a document is kept every time it is saved, independent of Git, in
/// `~/Library/Application Support/U-Editor/History/<hash of the path>/`. Old versions are pruned by count and age.
struct LocalHistory: Sendable {
    struct Version: Identifiable, Equatable, Sendable {
        let date: Date
        let url: URL
        var id: URL { url }
    }

    static let shared = LocalHistory()

    /// At most this many versions per file…
    var maxVersions = 50
    /// …and none older than this.
    var maxAge: TimeInterval = 30 * 24 * 60 * 60
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("U-Editor/History", isDirectory: true)
    }

    /// The folder holding the versions of `path`.
    func folder(for path: String) -> URL {
        #if canImport(CryptoKit)
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        // FNV-1a, only for building the logic on Linux (the app uses SHA-256).
        let digest = String(path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }, radix: 16)
        #endif
        return root.appendingPathComponent(String(digest.prefix(32)), isDirectory: true)
    }

    /// Keeps `contents` as a new version of `path`, unless it equals the newest version. Then prunes.
    func record(_ contents: String, for path: String, at date: Date = Date()) {
        let folder = folder(for: path)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try path.write(to: folder.appendingPathComponent("path.txt"), atomically: true, encoding: .utf8)
            if let newest = versions(for: path).first,
               let previous = try? String(contentsOf: newest.url, encoding: .utf8), previous == contents {
                return
            }
            let name = String(format: "%.3f", date.timeIntervalSince1970) + ".snapshot"
            try contents.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            let all = versions(for: path)
            for version in Self.versionsToRemove(all, now: date, maxCount: maxVersions, maxAge: maxAge) {
                try? fm.removeItem(at: version.url)
            }
        } catch {
            // History is best effort; saving the document itself already succeeded.
        }
    }

    /// The versions of `path`, newest first.
    func versions(for path: String) -> [Version] {
        let folder = folder(for: path)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name -> Version? in
            guard name.hasSuffix(".snapshot"), let seconds = Double(name.dropLast(".snapshot".count)) else { return nil }
            return Version(date: Date(timeIntervalSince1970: seconds), url: folder.appendingPathComponent(name))
        }
        .sorted { $0.date > $1.date }
    }

    /// Versions (newest first) beyond `maxCount` or older than `maxAge`. The newest version is always kept.
    static func versionsToRemove(_ versions: [Version], now: Date, maxCount: Int, maxAge: TimeInterval) -> [Version] {
        versions.enumerated().compactMap { index, version in
            guard index > 0 else { return nil }
            return index >= maxCount || now.timeIntervalSince(version.date) > maxAge ? version : nil
        }
    }
}
