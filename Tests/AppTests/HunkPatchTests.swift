import XCTest
@testable import UEditorKit

final class HunkPatchTests: XCTestCase {
    private func diff() -> FileDiff {
        let old = (1...12).map { "line \($0)" }.joined(separator: "\n") + "\n"
        var new = (1...12).map { "line \($0)" }
        new[2] = "changed 3"
        new.remove(at: 9)
        return LineDiff.fileDiff(old: old, new: new.joined(separator: "\n") + "\n", path: "a.txt", context: 1)
    }

    func testFindsHunkByNewLine() {
        let diff = diff()
        XCTAssertEqual(diff.hunks.count, 2)
        XCTAssertEqual(HunkPatch.hunk(containing: 2, in: diff), diff.hunks[0])
        XCTAssertEqual(HunkPatch.hunk(containing: 9, in: diff), diff.hunks[1])
        XCTAssertNil(HunkPatch.hunk(containing: 6, in: diff))
    }

    func testPatchText() {
        let diff = diff()
        let patch = HunkPatch.patch(for: diff.hunks[0], path: "dir/a.txt")
        XCTAssertEqual(patch, """
        diff --git a/dir/a.txt b/dir/a.txt
        --- a/dir/a.txt
        +++ b/dir/a.txt
        @@ -2,3 +2,3 @@
         line 2
        -line 3
        +changed 3
         line 4

        """)
        XCTAssertEqual(HunkPatch.fileDiff(with: diff.hunks[1], from: diff).removedLineCount, 1)
    }
}
