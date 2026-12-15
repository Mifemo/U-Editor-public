import XCTest
@testable import UEditorKit

final class LSPRefactorTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String, as type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testLocationsResponse() throws {
        let json = """
        [{"uri":"file:///tmp/a.swift","range":{"start":{"line":3,"character":4},"end":{"line":3,"character":9}}},
         {"uri":"file:///tmp/b.swift","range":{"start":{"line":0,"character":0},"end":{"line":0,"character":5}}}]
        """
        let response = try decode(json, as: LocationsResponse.self)
        XCTAssertEqual(response.locations, [
            LocationTarget(path: "/tmp/a.swift", line: 3, startCharacter: 4, endCharacter: 9),
            LocationTarget(path: "/tmp/b.swift", line: 0, startCharacter: 0, endCharacter: 5),
        ])
        XCTAssertTrue(try decode("null", as: LocationsResponse.self).locations.isEmpty)
    }

    func testWorkspaceEditResponseReadsBothForms() throws {
        let changes = """
        {"changes":{"file:///tmp/a.swift":[{"range":{"start":{"line":0,"character":4},"end":{"line":0,"character":7}},"newText":"bar"}]}}
        """
        XCTAssertEqual(try decode(changes, as: WorkspaceEditResponse.self).edit?.changes.count, 1)

        let documentChanges = """
        {"documentChanges":[
          {"textDocument":{"uri":"file:///tmp/a.swift","version":1},
           "edits":[{"range":{"start":{"line":0,"character":4},"end":{"line":0,"character":7}},"newText":"bar"}]},
          {"kind":"rename","oldUri":"file:///tmp/x.swift","newUri":"file:///tmp/y.swift"}]}
        """
        let edit = try XCTUnwrap(try decode(documentChanges, as: WorkspaceEditResponse.self).edit)
        let edits = try XCTUnwrap(edit.changes["file:///tmp/a.swift"])
        XCTAssertEqual(LSPEditApplier.apply(edits: edits, to: "let foo = 1"), "let bar = 1")
        XCTAssertNil(try decode("null", as: WorkspaceEditResponse.self).edit)
    }

    func testReferenceResultsGroupByFileWithLineText() {
        let results = ReferenceResults(
            symbol: "foo",
            locations: [LocationTarget(path: "/active", line: 1, startCharacter: 0, endCharacter: 3),
                        LocationTarget(path: "/missing", line: 0, startCharacter: 0, endCharacter: 3),
                        LocationTarget(path: "/active", line: 0, startCharacter: 4, endCharacter: 7)],
            activePath: "/active", activeText: "let foo = 1\nfoo()")
        XCTAssertEqual(results.files.map(\.path), ["/active", "/missing"])
        XCTAssertEqual(results.files[0].items.map(\.lineText), ["foo()", "let foo = 1"])
        XCTAssertEqual(results.files[1].items.first?.lineText, "")
    }
}
