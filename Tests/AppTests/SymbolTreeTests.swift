import XCTest
@testable import UEditorKit

final class SymbolTreeTests: XCTestCase {
    func testHeadingsNestByLevel() {
        let headings: [(level: Int, title: String, line: Int)] = [
            (level: 1, title: "Intro", line: 0), (level: 2, title: "A", line: 3), (level: 3, title: "A.1", line: 5),
            (level: 2, title: "B", line: 8), (level: 1, title: "End", line: 12),
        ]
        let tree = SymbolTree.fromHeadings(headings, lineCount: 15)
        XCTAssertEqual(tree.map(\.name), ["Intro", "End"])
        XCTAssertEqual(tree[0].endLine, 11)
        XCTAssertEqual(tree[0].children.map(\.name), ["A", "B"])
        XCTAssertEqual(tree[0].children[0].endLine, 7)
        XCTAssertEqual(tree[1].endLine, 14)
        XCTAssertEqual(SymbolTree.path(at: 6, in: tree).map(\.name), ["Intro", "A", "A.1"])
        XCTAssertEqual(SymbolTree.path(at: 9, in: tree).map(\.name), ["Intro", "B"])
    }

    func testFlatSymbolsNestByRange() {
        let flat = [
            SymbolNode(name: "method", kind: .method, startLine: 2, endLine: 4, selectionLine: 2),
            SymbolNode(name: "Type", kind: .class, startLine: 0, endLine: 10, selectionLine: 0),
            SymbolNode(name: "free", kind: .function, startLine: 12, endLine: 14, selectionLine: 12),
        ]
        let tree = SymbolTree.nested(flat)
        XCTAssertEqual(tree.map(\.name), ["Type", "free"])
        XCTAssertEqual(tree[0].children.map(\.name), ["method"])
        XCTAssertEqual(SymbolTree.path(at: 3, in: tree).map(\.name), ["Type", "method"])
        XCTAssertTrue(SymbolTree.path(at: 11, in: tree).isEmpty)
    }

    func testDocumentSymbolResponse() throws {
        let json = """
        [{"name":"Type","kind":5,"range":{"start":{"line":0,"character":0},"end":{"line":9,"character":1}},
          "selectionRange":{"start":{"line":0,"character":6},"end":{"line":0,"character":10}},
          "children":[{"name":"run","kind":6,"range":{"start":{"line":2,"character":2},"end":{"line":4,"character":3}},
                       "selectionRange":{"start":{"line":2,"character":7},"end":{"line":2,"character":10}}}]}]
        """
        let response = try JSONDecoder().decode(DocumentSymbolResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.symbols.first?.kind, .class)
        XCTAssertEqual(response.symbols.first?.children.first?.name, "run")
        XCTAssertEqual(response.symbols.first?.children.first?.systemImage, "m.square")
    }
}
