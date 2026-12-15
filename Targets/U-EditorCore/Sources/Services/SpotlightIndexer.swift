import Foundation
#if os(macOS)
import CoreSpotlight
import UniformTypeIdentifiers

/// Makes recently opened documents and projects findable in Spotlight (Settings › General). Choosing a result opens
/// it in U-Editor (`AppDelegate.application(_:continue:restorationHandler:)`).
enum SpotlightIndexer {
    static let domain = "com.mifemo.ueditor.recent"
    /// Text read from a file for the result's description (Spotlight shows a few lines).
    static let summaryLength = 300

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.spotlightIndexing) as? Bool ?? true
    }

    /// Adds or updates the item for a file or folder.
    static func index(path: String) {
        guard isEnabled, CSSearchableIndex.isIndexingAvailable() else { return }
        DispatchQueue.global(qos: .utility).async {
            let item = searchableItem(for: path)
            CSSearchableIndex.default().indexSearchableItems([item]) { _ in }
        }
    }

    static func remove(path: String) {
        CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [path]) { _ in }
    }

    static func removeAll() {
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
    }

    /// Rebuilds the index from the recent items (after the setting is turned on).
    static func reindex(files: [String], projects: [String]) {
        guard isEnabled else { removeAll(); return }
        for path in projects + files { index(path: path) }
    }

    private static func searchableItem(for path: String) -> CSSearchableItem {
        let url = URL(fileURLWithPath: path)
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
        let type = isFolder.boolValue ? UTType.folder : (UTType(filenameExtension: url.pathExtension) ?? .plainText)
        let attributes = CSSearchableItemAttributeSet(contentType: type)
        attributes.title = url.lastPathComponent
        attributes.displayName = url.lastPathComponent
        attributes.contentURL = url
        attributes.path = path
        if isFolder.boolValue {
            attributes.contentDescription = "Project · " + (path as NSString).abbreviatingWithTildeInPath
        } else if let text = readPrefix(of: url) {
            attributes.contentDescription = summary(of: text)
            attributes.textContent = text
        }
        attributes.lastUsedDate = Date()
        return CSSearchableItem(uniqueIdentifier: path, domainIdentifier: domain, attributeSet: attributes)
    }

    /// The beginning of a text file (at most 64 KB), or nil for binaries.
    private static func readPrefix(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 65_536) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// The first lines of prose: front matter, Markdown markup and blank lines dropped, whitespace collapsed.
    static func summary(of text: String, limit: Int = summaryLength) -> String {
        var lines = text.components(separatedBy: .newlines)
        if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
           let end = lines.dropFirst().firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }) {
            lines.removeSubrange(0...end)
        }
        let cleaned = lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("```") }
            .map { line in line.drop(while: { "#>-*+ ".contains($0) }) }
            .map(String.init)
            .joined(separator: " ")
        let collapsed = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
#endif
