import Foundation
#if os(macOS)
import CoreServices

/// Watches a project folder with FSEvents and reports files and folders that were created, removed or renamed
/// (by Git, a build tool, the Finder, …), so the file tree can refresh itself. Content changes are not reported.
final class ProjectTreeWatcher {
    private var stream: FSEventStreamRef?
    private(set) var root: String?
    /// Called on the main queue with the changed paths.
    var onChange: ([String]) -> Void = { _ in }
    /// Names whose subtrees don't matter (`.git`, `node_modules`, `.build`, …).
    var excludedNames: Set<String> = []

    func start(path: String) {
        guard path != root else { return }
        stop()
        root = path
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let watcher = Unmanaged<ProjectTreeWatcher>.fromOpaque(info).takeUnretainedValue()
            let all = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var changed: [String] = []
            for index in 0..<min(count, all.count) where ProjectTreeWatcher.isStructural(flags[index]) {
                changed.append(all[index])
            }
            watcher.report(changed)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
                                             | kFSEventStreamCreateFlagWatchRoot)
        guard let stream = FSEventStreamCreate(kCFAllocatorDefault, callback, &context, [path] as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.6, flags) else {
            root = nil
            return
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
        root = nil
    }

    deinit { stop() }

    private func report(_ paths: [String]) {
        guard let root else { return }
        let relevant = paths.filter { Self.isRelevant($0, root: root, excludedNames: excludedNames) }
        if !relevant.isEmpty { onChange(relevant) }
    }

    /// Created, removed or renamed items, or a rescan the system asks for.
    static func isStructural(_ flags: FSEventStreamEventFlags) -> Bool {
        let mask = UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved
                          | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagMustScanSubDirs
                          | kFSEventStreamEventFlagRootChanged)
        return flags & mask != 0
    }

    /// A path inside `root` that isn't in an excluded folder (and isn't one of the editor's temporary save files).
    static func isRelevant(_ path: String, root: String, excludedNames: Set<String>) -> Bool {
        guard path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else { return false }
        let relative = path.dropFirst(root.count).split(separator: "/").map(String.init)
        if relative.contains(where: { excludedNames.contains($0) }) { return false }
        if let last = relative.last, last.hasPrefix(".tmp_") || last == ".DS_Store" { return false }
        return true
    }
}
#endif
