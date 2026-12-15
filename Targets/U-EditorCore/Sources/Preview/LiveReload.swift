import Foundation
import SwiftUI

/// A cheap fingerprint of the web files (HTML, CSS, scripts, images, fonts) in a folder, to notice edits made outside
/// the open document: a linked stylesheet saved, an image replaced.
struct WebAssetSignature: Equatable, Sendable {
    var count = 0
    var newest: TimeInterval = 0
    var total: TimeInterval = 0

    static let extensions: Set<String> = [
        "html", "htm", "xhtml", "css", "js", "mjs", "json", "svg", "png", "jpg", "jpeg", "gif", "webp", "ico",
        "woff", "woff2", "ttf", "otf",
    ]
    static let skippedFolders: Set<String> = ["node_modules", ".git", "Pods", "DerivedData", "build", ".build"]
    static let maxFiles = 1500
    static let maxDepth = 4

    /// Fingerprint of the web files below `folder`, leaving out `excluding` (the document itself: the editor shows it).
    static func compute(in folder: URL, excluding file: String? = nil) -> WebAssetSignature {
        var signature = WebAssetSignature()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return signature }
        let excluded = file.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if skippedFolders.contains(url.lastPathComponent) || enumerator.level > maxDepth { enumerator.skipDescendants() }
                continue
            }
            guard extensions.contains(url.pathExtension.lowercased()) else { continue }
            if let excluded, url.lastPathComponent == (excluded as NSString).lastPathComponent,
               url.resolvingSymlinksInPath().path == excluded { continue }
            let time = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
            signature.count += 1
            signature.newest = max(signature.newest, time)
            signature.total += time
            if signature.count >= maxFiles { break }
        }
        return signature
    }
}

#if os(macOS)
import Combine

/// Polls the folder of the previewed document once a second (off the main thread) and bumps `token` when a web file
/// in it changed, so the preview reloads. A folder with thousands of files is read only up to a limit.
@MainActor
final class LiveReloadWatcher: ObservableObject {
    @Published private(set) var token = 0
    private var folder: URL?
    private var file: String?
    private var task: Task<Void, Never>?

    /// Starts watching `folder` (nil stops).
    func watch(folder: URL?, excluding file: String?) {
        if folder == self.folder && file == self.file && task != nil { return }
        stop()
        guard let folder else { return }
        self.folder = folder
        self.file = file
        task = Task { [weak self] in
            var last = await Task.detached(priority: .utility) { WebAssetSignature.compute(in: folder, excluding: file) }.value
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled || self == nil { break }
                let now = await Task.detached(priority: .utility) { WebAssetSignature.compute(in: folder, excluding: file) }.value
                if now != last {
                    last = now
                    self?.token += 1
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        folder = nil
        file = nil
    }
}

/// The document preview with live reload: it reloads when files of the document's folder change on disk (HTML files
/// only; other formats are not linked to sibling assets often enough to be worth the polling).
struct LiveReloadPreview: View {
    let html: String
    let baseURL: URL?
    /// The open document's path (its own saves are not a reason to reload).
    let file: String?
    let zoom: CGFloat
    let scrollSync: Bool
    let findRequest: PreviewFindRequest?
    let handle: PreviewHandle?
    let onFindResult: ((Bool) -> Void)?

    @StateObject private var watcher = LiveReloadWatcher()

    init(html: String, baseURL: URL?, file: String?, zoom: CGFloat, scrollSync: Bool,
         findRequest: PreviewFindRequest?, handle: PreviewHandle?, onFindResult: ((Bool) -> Void)?) {
        self.html = html
        self.baseURL = baseURL
        self.file = file
        self.zoom = zoom
        self.scrollSync = scrollSync
        self.findRequest = findRequest
        self.handle = handle
        self.onFindResult = onFindResult
    }

    /// True for `.html`, `.htm` and `.xhtml` files.
    static func isLiveReloadFile(_ path: String?) -> Bool {
        guard let path else { return false }
        return ["html", "htm", "xhtml"].contains((path as NSString).pathExtension.lowercased())
    }

    private var watchedFolder: URL? { Self.isLiveReloadFile(file) ? baseURL : nil }

    var body: some View {
        DocumentPreviewView(html: html, baseURL: baseURL, zoom: zoom, scrollSync: scrollSync,
                            findRequest: findRequest, handle: handle, onFindResult: onFindResult,
                            reloadToken: watcher.token)
            .onAppear { watcher.watch(folder: watchedFolder, excluding: file) }
            .onChange(of: file) { _ in watcher.watch(folder: watchedFolder, excluding: file) }
            .onDisappear { watcher.stop() }
    }
}
#endif
