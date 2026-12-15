import XCTest
@testable import UEditorKit

final class BookmarkTests: XCTestCase {
    func testToggleAndPersist() {
        let defaults = UserDefaults(suiteName: "BookmarkTests")!
        defaults.removePersistentDomain(forName: "BookmarkTests")
        let store = BookmarkStore(defaults: defaults)
        XCTAssertTrue(store.toggle(4, in: "/a.swift"))
        XCTAssertTrue(store.toggle(1, in: "/a.swift"))
        XCTAssertFalse(store.toggle(4, in: "/a.swift"))
        XCTAssertEqual(store.lines(for: "/a.swift"), [1])
        XCTAssertEqual(BookmarkStore(defaults: defaults).lines(for: "/a.swift"), [1])
        store.removeAll(in: "/a.swift")
        XCTAssertTrue(store.all.isEmpty)
    }

    func testNextAndPreviousWrap() {
        let lines: Set<Int> = [3, 10, 20]
        XCTAssertEqual(BookmarkStore.next(from: 10, in: lines, forward: true), 20)
        XCTAssertEqual(BookmarkStore.next(from: 20, in: lines, forward: true), 3)
        XCTAssertEqual(BookmarkStore.next(from: 3, in: lines, forward: false), 20)
        XCTAssertEqual(BookmarkStore.next(from: 15, in: lines, forward: false), 10)
        XCTAssertNil(BookmarkStore.next(from: 0, in: [], forward: true))
    }
}
