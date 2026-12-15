import XCTest
@testable import UEditorKit

final class UserSnippetsTests: XCTestCase {
    func testParsesLanguageFile() {
        let json = """
        {
          // comment
          "Print": { "prefix": ["pr", "print"], "body": ["print(\\"$1\\")", "$0"], "description": "Print" },
          "Broken": { "body": "no prefix" }
        }
        """
        let parsed = UserSnippets.parse(Data(json.utf8), fileLanguage: "swift")
        let swift = parsed["swift"] ?? []
        XCTAssertEqual(swift.map(\.trigger), ["pr", "print"])
        XCTAssertEqual(swift.first?.body, "print(\"$1\")\n$0")
        XCTAssertEqual(swift.first?.expand().text, "print(\"\")\n")
    }

    func testScopedCodeSnippets() {
        let json = #"{ "Log": { "prefix": "log", "body": "console.log($1)", "scope": "javascript,typescript" } }"#
        let parsed = UserSnippets.parse(Data(json.utf8), fileLanguage: nil)
        XCTAssertEqual(parsed["javascript"]?.first?.trigger, "log")
        XCTAssertEqual(parsed["typescript"]?.first?.trigger, "log")
        XCTAssertNil(parsed["swift"])
    }

    func testLoadsFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UserSnippetsTests-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try ###"{ "H": { "prefix": "hh", "body": "## $1" } }"###.write(to: folder.appendingPathComponent("md.json"),
                                                                     atomically: true, encoding: .utf8)
        try "ignored".write(to: folder.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        XCTAssertEqual(UserSnippets.load(from: folder)["markdown"]?.map(\.trigger), ["hh"])
    }
}
