import XCTest
@testable import UEditorKit

final class LocalHistoryTests: XCTestCase {
    private var root: URL!

    override func setUp() {
        super.setUp()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("LocalHistoryTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
        super.tearDown()
    }

    func testRecordsVersionsNewestFirstAndSkipsUnchanged() {
        let history = LocalHistory(root: root)
        let start = Date(timeIntervalSince1970: 1_000_000)
        history.record("one", for: "/tmp/a.md", at: start)
        history.record("one", for: "/tmp/a.md", at: start.addingTimeInterval(10))
        history.record("two", for: "/tmp/a.md", at: start.addingTimeInterval(20))
        let versions = history.versions(for: "/tmp/a.md")
        XCTAssertEqual(versions.count, 2)
        XCTAssertEqual(try String(contentsOf: versions[0].url, encoding: .utf8), "two")
        XCTAssertTrue(history.versions(for: "/tmp/b.md").isEmpty)
    }

    func testPruningByCountAndAgeKeepsNewest() {
        let now = Date(timeIntervalSince1970: 10_000)
        let versions = (0..<5).map { index in
            LocalHistory.Version(date: now.addingTimeInterval(Double(-index * 100)),
                                 url: URL(fileURLWithPath: "/tmp/\(index)"))
        }
        let byCount = LocalHistory.versionsToRemove(versions, now: now, maxCount: 3, maxAge: 1_000_000)
        XCTAssertEqual(byCount.map(\.url.lastPathComponent), ["3", "4"])
        let byAge = LocalHistory.versionsToRemove(versions, now: now, maxCount: 50, maxAge: 150)
        XCTAssertEqual(byAge.map(\.url.lastPathComponent), ["2", "3", "4"])
        let old = [LocalHistory.Version(date: .distantPast, url: URL(fileURLWithPath: "/tmp/only"))]
        XCTAssertTrue(LocalHistory.versionsToRemove(old, now: now, maxCount: 1, maxAge: 1).isEmpty)
    }
}
