import XCTest
@testable import UEditorKit

final class FileHistoryTests: XCTestCase {
    private let rs = "\u{1E}", us = "\u{1F}"

    func testParseLogWithRename() {
        let log = "\(rs)aaa1111\(us)Ada\(us)1700000100\(us)Rename file\n\nnew.txt\n"
            + "\(rs)bbb2222\(us)Bob\(us)1700000000\(us)Init | with\(us)sep\n\nold.txt\n"
        let commits = FileHistory.parseLog(log)
        XCTAssertEqual(commits.count, 2)
        XCTAssertEqual(commits[0].path, "new.txt")
        XCTAssertEqual(commits[0].shortSHA, "aaa1111")
        XCTAssertEqual(commits[0].date, Date(timeIntervalSince1970: 1_700_000_100))
        XCTAssertEqual(commits[1].path, "old.txt")
        XCTAssertEqual(commits[1].subject, "Init | with\(us)sep")
    }

    func testParseLogSkipsMalformedAndEmpty() {
        XCTAssertTrue(FileHistory.parseLog("").isEmpty)
        XCTAssertTrue(FileHistory.parseLog("\(rs)abc\(us)only two").isEmpty)
        XCTAssertTrue(FileHistory.parseLog("\(rs)abc\(us)A\(us)notanumber\(us)s").isEmpty)
    }

    func testLogArgumentsFollowRenames() {
        let args = FileHistory.logArguments(relativePath: "a b.txt")
        XCTAssertTrue(args.contains("--follow"))
        XCTAssertEqual(args.last, "a b.txt")
        XCTAssertEqual(args[args.count - 2], "--")
    }

    func testTimelineMergesNewestFirst() {
        func commit(_ sha: String, _ t: TimeInterval) -> FileCommit {
            FileCommit(sha: sha, author: "A", date: Date(timeIntervalSince1970: t), subject: "s", path: "f")
        }
        let version = LocalHistory.Version(date: Date(timeIntervalSince1970: 150), url: URL(fileURLWithPath: "/tmp/x.snapshot"))
        let items = FileHistory.timeline(commits: [commit("c1", 100), commit("c2", 200)], versions: [version])
        XCTAssertEqual(items.map(\.date.timeIntervalSince1970), [200, 150, 100])
        if case .saved = items[1].kind {} else { XCTFail("middle item should be the saved version") }
    }

    func testTimelineTieKeepsCommitFirst() {
        let date = Date(timeIntervalSince1970: 5)
        let c = FileCommit(sha: "c", author: "A", date: date, subject: "s", path: "f")
        let v = LocalHistory.Version(date: date, url: URL(fileURLWithPath: "/tmp/y.snapshot"))
        let items = FileHistory.timeline(commits: [c], versions: [v])
        if case .commit = items[0].kind {} else { XCTFail("commit should come first") }
    }
}

final class ThreeWayMergeTests: XCTestCase {
    private let text = "a\n<<<<<<< HEAD\nmine\n||||||| base\nold\n=======\nyours\n>>>>>>> topic\nz\n"

    func testNoConflictsIsNil() {
        XCTAssertNil(ThreeWayMerge(text: "plain\ntext\n"))
    }

    func testParsesBlocksAndBase() throws {
        let merge = try XCTUnwrap(ThreeWayMerge(text: text))
        XCTAssertEqual(merge.conflictCount, 1)
        XCTAssertEqual(merge.conflict(0)?.ours, ["mine"])
        XCTAssertEqual(merge.conflict(0)?.base, ["old"])
        XCTAssertEqual(merge.conflict(0)?.theirs, ["yours"])
        XCTAssertFalse(merge.isFullyResolved)
    }

    func testResolveChoices() throws {
        var merge = try XCTUnwrap(ThreeWayMerge(text: text))
        merge.resolve(0, .ours)
        XCTAssertEqual(merge.result, "a\nmine\nz\n")
        merge.resolve(0, .theirs)
        XCTAssertEqual(merge.result, "a\nyours\nz\n")
        merge.resolve(0, .both)
        XCTAssertEqual(merge.result, "a\nmine\nyours\nz\n")
        merge.resolve(0, .bothReversed)
        XCTAssertEqual(merge.result, "a\nyours\nmine\nz\n")
        merge.resolve(0, .base)
        XCTAssertEqual(merge.result, "a\nold\nz\n")
        XCTAssertTrue(merge.isFullyResolved)
    }

    func testUnresolvedKeepsMarkers() throws {
        let merge = try XCTUnwrap(ThreeWayMerge(text: text))
        XCTAssertTrue(merge.result.contains("<<<<<<<"))
        XCTAssertTrue(merge.result.contains(">>>>>>>"))
        XCTAssertEqual(merge.unresolvedCount, 1)
    }

    func testBaseIgnoredWithoutDiff3AndEmptySides() throws {
        var merge = try XCTUnwrap(ThreeWayMerge(text: "<<<<<<< a\nx\n=======\n>>>>>>> b\ntail"))
        XCTAssertNil(merge.conflict(0)?.base)
        XCTAssertEqual(merge.conflict(0)?.theirs, [])
        merge.resolve(0, .base)
        XCTAssertEqual(merge.unresolvedCount, 1)
        merge.resolveAll(.theirs)
        XCTAssertEqual(merge.result, "tail")
    }

    func testTwoConflictsResolveAll() throws {
        var merge = try XCTUnwrap(ThreeWayMerge(text: "<<<<<<<\na\n=======\nb\n>>>>>>>\nmid\n<<<<<<<\nc\n=======\nd\n>>>>>>>\n"))
        XCTAssertEqual(merge.conflictCount, 2)
        merge.resolve(1, .theirs)
        merge.resolveAll(.ours)
        XCTAssertEqual(merge.result, "a\nmid\nd\n")
    }
}
