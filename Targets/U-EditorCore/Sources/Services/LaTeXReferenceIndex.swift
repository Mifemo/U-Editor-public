import Foundation
import LanguageKit

/// Citation keys and labels for LaTeX completion, read from the document's `.bib` / `.tex` files.
/// Files are re-read only when their modification date changes.
final class LaTeXReferenceIndex: @unchecked Sendable {
    static let shared = LaTeXReferenceIndex()

    private let lock = NSLock()
    private var bibCache: [String: (modified: Date, entries: [LaTeXCitations.Entry])] = [:]
    private var labelCache: [String: (modified: Date, labels: [String])] = [:]
    private let maxFileSize = 2_000_000

    /// Entries of the `.bib` files the text names (`\bibliography`, `\addbibresource`); without any,
    /// the `.bib` files next to the document.
    func entries(text: String, documentPath: String?) -> [LaTeXCitations.Entry] {
        guard let folder = documentPath.map({ ($0 as NSString).deletingLastPathComponent }) else { return [] }
        var paths = LaTeXCitations.bibResources(in: text).map { name in
            name.hasPrefix("/") ? name : (folder as NSString).appendingPathComponent(name)
        }
        if paths.isEmpty {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            paths = names.sorted().filter { $0.lowercased().hasSuffix(".bib") }.prefix(10)
                .map { (folder as NSString).appendingPathComponent($0) }
        }
        var seen = Set<String>()
        var result: [LaTeXCitations.Entry] = []
        for path in paths {
            for entry in bibEntries(at: path) where seen.insert(entry.key).inserted { result.append(entry) }
        }
        return result
    }

    /// Labels of the open text plus the other `.tex` files in its folder.
    func labels(text: String, documentPath: String?) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for label in LaTeXCitations.labels(in: text) where seen.insert(label).inserted { result.append(label) }
        guard let documentPath else { return result }
        let folder = (documentPath as NSString).deletingLastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        for name in names.sorted() where name.lowercased().hasSuffix(".tex") && result.count < 2000 {
            let path = (folder as NSString).appendingPathComponent(name)
            if path == documentPath { continue }
            for label in texLabels(at: path) where seen.insert(label).inserted { result.append(label) }
        }
        return result
    }

    private func modificationDate(_ path: String) -> Date? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attributes[.size] as? Int, size <= maxFileSize else { return nil }
        return attributes[.modificationDate] as? Date ?? .distantPast
    }

    private func bibEntries(at path: String) -> [LaTeXCitations.Entry] {
        guard let modified = modificationDate(path) else { return [] }
        lock.lock()
        if let cached = bibCache[path], cached.modified == modified { lock.unlock(); return cached.entries }
        lock.unlock()
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        let entries = LaTeXCitations.parseBib(text)
        lock.lock(); bibCache[path] = (modified, entries); lock.unlock()
        return entries
    }

    private func texLabels(at path: String) -> [String] {
        guard let modified = modificationDate(path) else { return [] }
        lock.lock()
        if let cached = labelCache[path], cached.modified == modified { lock.unlock(); return cached.labels }
        lock.unlock()
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        let labels = LaTeXCitations.labels(in: text)
        lock.lock(); labelCache[path] = (modified, labels); lock.unlock()
        return labels
    }
}
