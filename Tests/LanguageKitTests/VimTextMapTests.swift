import XCTest
import LanguageKit

final class VimTextMapTests: XCTestCase {
    func testOffsets() {
        let text = "ab\ncd"
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 0, column: 0), in: text), 0)
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 0, column: 1), in: text), 1)
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 1, column: 0), in: text), 3)
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 1, column: 1), in: text), 4)
        // Past the end of the line: the line end; past the last line: the text end.
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 0, column: 9), in: text), 2)
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 5, column: 0), in: text), 5)
    }

    func testOffsetsCountUTF16Units() {
        let text = "a😀b\nc"
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 0, column: 2), in: text), 3)
        XCTAssertEqual(VimTextMap.utf16Offset(of: VimPosition(line: 1, column: 0), in: text), 5)
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 3, in: text), VimPosition(line: 0, column: 2))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 5, in: text), VimPosition(line: 1, column: 0))
    }

    func testPositions() {
        let text = "ab\ncd"
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 0, in: text), VimPosition(line: 0, column: 0))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 2, in: text), VimPosition(line: 0, column: 2))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 3, in: text), VimPosition(line: 1, column: 0))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 4, in: text), VimPosition(line: 1, column: 1))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 99, in: text), VimPosition(line: 1, column: 2))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: -4, in: text), VimPosition(line: 0, column: 0))
        XCTAssertEqual(VimTextMap.position(ofUTF16Offset: 0, in: ""), VimPosition(line: 0, column: 0))
    }

    func testPositionAndOffsetAreInverse() {
        let text = "one\n\ntwo é\nthree"
        for line in 0..<4 {
            for column in 0...3 {
                let position = VimPosition(line: line, column: column)
                let offset = VimTextMap.utf16Offset(of: position, in: text)
                let back = VimTextMap.position(ofUTF16Offset: offset, in: text)
                XCTAssertEqual(VimTextMap.utf16Offset(of: back, in: text), offset)
            }
        }
    }

    func testReplacementIsTheSmallestEdit() {
        XCTAssertNil(VimTextMap.replacement(from: "same", to: "same"))
        var edit = VimTextMap.replacement(from: "hello world", to: "hello brave world")
        XCTAssertEqual(edit?.range, NSRange(location: 6, length: 0))
        XCTAssertEqual(edit?.text, "brave ")
        edit = VimTextMap.replacement(from: "abc", to: "abd")
        XCTAssertEqual(edit?.range, NSRange(location: 2, length: 1))
        XCTAssertEqual(edit?.text, "d")
        edit = VimTextMap.replacement(from: "a", to: "")
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: 1))
        XCTAssertEqual(edit?.text, "")
        edit = VimTextMap.replacement(from: "aa", to: "aaa")
        XCTAssertEqual(edit?.range, NSRange(location: 2, length: 0))
        XCTAssertEqual(edit?.text, "a")
        edit = VimTextMap.replacement(from: "one\ntwo\nfour", to: "one\nfour")
        XCTAssertEqual(edit?.range, NSRange(location: 4, length: 4))
        XCTAssertEqual(edit?.text, "")
    }

    func testReplacementKeepsSurrogatePairsWhole() {
        let edit = VimTextMap.replacement(from: "😀", to: "😁")
        XCTAssertEqual(edit?.range, NSRange(location: 0, length: 2))
        XCTAssertEqual(edit?.text, "😁")
    }

    func testReplacementAppliesToTheText() {
        let pairs = [("the quick fox", "the slow quick fox"), ("abc\ndef", "abXc\nde"), ("", "new"), ("old", ""),
                     ("aaaa", "aa"), ("x😀y", "x😁😁y")]
        for (old, new) in pairs {
            guard let edit = VimTextMap.replacement(from: old, to: new) else {
                XCTAssertEqual(old, new)
                continue
            }
            let result = (old as NSString).replacingCharacters(in: edit.range, with: edit.text)
            XCTAssertEqual(result, new, "\(old.debugDescription) -> \(new.debugDescription)")
        }
    }
}
