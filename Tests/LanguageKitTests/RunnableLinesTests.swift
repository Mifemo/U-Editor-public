import XCTest
import LanguageKit

final class RunnableLinesTests: XCTestCase {
    func testPythonMainAndTests() {
        let text = "import x\n\ndef test_add():\n    pass\n\nclass T:\n    def test_sub(self):\n        pass\n\ndef helper():\n    pass\n\nif __name__ == \"__main__\":\n    pass\n"
        let found = RunnableLines.find(in: text, languageID: "python")
        XCTAssertEqual(found.map(\.line), [2, 6, 12])
        XCTAssertEqual(found.map(\.kind), [.test, .test, .main])
        XCTAssertEqual(found.first?.name, "test_add")
    }

    func testRustAttributeTests() {
        let text = "fn main() {}\n\n#[test]\nfn adds() {}\n\nfn helper() {}\n"
        let found = RunnableLines.find(in: text, languageID: "rust")
        XCTAssertEqual(found, [RunnableLine(line: 0, kind: .main, name: "main"),
                               RunnableLine(line: 3, kind: .test, name: "adds")])
    }

    func testGoAndSwift() {
        XCTAssertEqual(RunnableLines.find(in: "func main() {}\nfunc TestFoo(t *testing.T) {}\nfunc Testing() {}\n", languageID: "go").map(\.name),
                       ["main", "TestFoo"])
        let swift = "@main\nstruct App {}\nfinal class T: XCTestCase {\n    func testOne() {}\n    func helper() {}\n}\n"
        let found = RunnableLines.find(in: swift, languageID: "swift")
        XCTAssertEqual(found.map(\.line), [0, 3])
    }

    func testUnsupportedLanguageAndCommands() {
        XCTAssertTrue(RunnableLines.find(in: "main", languageID: "markdown").isEmpty)
        XCTAssertEqual(RunnableLines.testCommand(languageID: "swift", name: "testOne", relativeFile: "a.swift"),
                       "swift test --filter testOne")
        XCTAssertEqual(RunnableLines.testCommand(languageID: "python", name: "test_a", relativeFile: "t/it's.py"),
                       "python3 -m pytest -rA 't/it'\\''s.py' -k test_a")
        XCTAssertNil(RunnableLines.testCommand(languageID: "go", name: "a;b", relativeFile: "x"))
    }

    func testFixCommandInPython() {
        let pack = LanguagePackStore.shared.pack(forLanguageId: "python")
        XCTAssertEqual(pack?.fix?.cmd, "ruff")
        XCTAssertNil(LanguagePackStore.shared.pack(forLanguageId: "markdown")?.fix)
        var empty = LanguagePack(id: "x", name: "X", extensions: ["x"])
        empty.fix = nil
        XCTAssertEqual(PackTooling.fix(text: "a", file: "/t/a.x", pack: empty, workspace: nil), .noFormatter)
    }
}
