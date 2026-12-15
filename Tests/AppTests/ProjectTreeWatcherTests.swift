import XCTest
import CoreServices
@testable import UEditorKit

final class ProjectTreeWatcherTests: XCTestCase {
    func testRelevantPaths() {
        let excluded: Set<String> = [".git", "node_modules"]
        XCTAssertTrue(ProjectTreeWatcher.isRelevant("/p/src/a.swift", root: "/p", excludedNames: excluded))
        XCTAssertFalse(ProjectTreeWatcher.isRelevant("/p/.git/index", root: "/p", excludedNames: excluded))
        XCTAssertFalse(ProjectTreeWatcher.isRelevant("/p/web/node_modules/x/y.js", root: "/p", excludedNames: excluded))
        XCTAssertFalse(ProjectTreeWatcher.isRelevant("/p/.tmp_1234", root: "/p", excludedNames: excluded))
        XCTAssertFalse(ProjectTreeWatcher.isRelevant("/project2/a", root: "/p", excludedNames: excluded))
    }

    func testOnlyStructuralEventsCount() {
        XCTAssertTrue(ProjectTreeWatcher.isStructural(FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated)))
        XCTAssertTrue(ProjectTreeWatcher.isStructural(FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed)))
        XCTAssertFalse(ProjectTreeWatcher.isStructural(FSEventStreamEventFlags(kFSEventStreamEventFlagItemModified)))
    }
}
