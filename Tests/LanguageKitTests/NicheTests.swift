import XCTest
import LanguageKit

final class GCodeTests: XCTestCase {
    func testLinearAbsolute() {
        let path = GCodeParser.parse("G21\nG90\nG0 X0 Y0\nG1 X10 Y0 F100\nG1 X10 Y10\n")
        XCTAssertEqual(path.segments.count, 3)
        XCTAssertEqual(path.segments[0].kind, .rapid)
        XCTAssertFalse(path.segments[0].isCutting)
        XCTAssertEqual(path.segments[2].end, GCodePoint(x: 10, y: 10, z: 0))
        XCTAssertEqual(path.cuttingLength, 20, accuracy: 1e-9)
        XCTAssertEqual(path.maximum.x, 10)
    }

    func testRelativeMoves() {
        let path = GCodeParser.parse("G91\nG1 X5\nG1 X5 Y2\n")
        XCTAssertEqual(path.segments.last?.end, GCodePoint(x: 10, y: 2, z: 0))
    }

    func testInchesConvertToMillimetres() {
        let path = GCodeParser.parse("G20\nG1 X1\n")
        XCTAssertTrue(path.usesInches)
        XCTAssertEqual(path.segments[0].end.x, 25.4, accuracy: 1e-9)
    }

    func testCommentsAndLineNumbers() {
        let path = GCodeParser.parse("N10 G1 X1 (move) Y2 ; tail X99\n(G1 X50)\n")
        XCTAssertEqual(path.segments.count, 1)
        XCTAssertEqual(path.segments[0].end, GCodePoint(x: 1, y: 2, z: 0))
    }

    func testFullCircleClockwise() {
        let path = GCodeParser.parse("G0 X10 Y0\nG2 X10 Y0 I-10 J0\n")
        let arcs = path.segments.filter { $0.kind == .arc }
        XCTAssertGreaterThanOrEqual(arcs.count, 36)
        XCTAssertEqual(arcs.last?.end, GCodePoint(x: 10, y: 0, z: 0))
        XCTAssertEqual(path.minimum.x, -10, accuracy: 0.05)
    }

    func testQuarterArcCounterClockwise() {
        let path = GCodeParser.parse("G0 X10 Y0\nG3 X0 Y10 I-10 J0\n")
        let mid = path.segments.filter { $0.kind == .arc }
        XCTAssertTrue(mid.allSatisfy { $0.end.x >= -1e-9 && $0.end.y >= -1e-9 })
        XCTAssertEqual(mid.last?.end, GCodePoint(x: 0, y: 10, z: 0))
    }

    func testRadiusArc() {
        let path = GCodeParser.parse("G0 X0 Y0\nG2 X10 Y0 R5\n")
        let arcs = path.segments.filter { $0.kind == .arc }
        XCTAssertFalse(arcs.isEmpty)
        // Clockwise from (0,0) to (10,0) around (5,0) passes through positive Y.
        XCTAssertGreaterThan(arcs.map { $0.end.y }.max() ?? 0, 4.9)
    }

    func testLayersFollowExtrudingZ() {
        let text = """
        G90
        M82
        G1 Z0.2
        G1 X10 E1
        G1 X0 Y5 E2
        G1 Z0.4
        G1 X10 E3
        """
        let path = GCodeParser.parse(text)
        XCTAssertEqual(path.layers.count, 2)
        XCTAssertEqual(path.layers[0].z, 0.2, accuracy: 1e-9)
        XCTAssertEqual(path.layers[1].z, 0.4, accuracy: 1e-9)
    }

    func testTravelWithoutExtrusionIsNotCutting() {
        let path = GCodeParser.parse("G1 X5 E1\nG1 X10\nG1 X15 E2\n")
        XCTAssertEqual(path.segments.map { $0.isCutting }, [true, false, true])
    }

    func testG92SetsPositionWithoutMove() {
        let path = GCodeParser.parse("G92 X5 Y5\nG1 X6\n")
        XCTAssertEqual(path.segments.count, 1)
        XCTAssertEqual(path.segments[0].start, GCodePoint(x: 5, y: 5, z: 0))
    }

    func testUnknownGCodeWarns() {
        let path = GCodeParser.parse("G999 X1\n")
        XCTAssertEqual(path.warnings.first?.line, 0)
    }
}

final class SDEFTests: XCTestCase {
    private let sample = """
    <?xml version="1.0" encoding="UTF-8"?>
    <dictionary title="Demo Terminology">
      <suite name="Standard Suite" code="????" description="Common classes and commands.">
        <command name="open" code="aevtodoc" description="Open a document.">
          <direct-parameter description="The file." type="file"/>
          <parameter name="with properties" code="prdt" type="record" optional="yes" description="Initial values."/>
          <result type="document"/>
        </command>
        <class name="application" code="capp" description="The application.">
          <property name="name" code="pnam" type="text" access="r" description="Its name."/>
          <element type="window"/>
        </class>
        <enumeration name="save options" code="savo">
          <enumerator name="yes" code="yes "/>
          <enumerator name="no" code="no  "/>
        </enumeration>
      </suite>
      <suite name="Text Suite" code="TEXT">
        <command name="count" code="corecnte"/>
      </suite>
    </dictionary>
    """

    func testParsesSuitesAndCommands() throws {
        let dictionary = try XCTUnwrap(SDEFParser.parse(sample))
        XCTAssertEqual(dictionary.title, "Demo Terminology")
        XCTAssertEqual(dictionary.suites.map(\.name), ["Standard Suite", "Text Suite"])
        XCTAssertEqual(dictionary.commandCount, 2)
        let open = dictionary.suites[0].commands[0]
        XCTAssertEqual(open.parameters.first?.isOptional, true)
        XCTAssertEqual(open.resultType, "document")
        XCTAssertEqual(open.signature, "open file [with properties record] → document")
    }

    func testParsesClassesAndEnumerations() throws {
        let suite = try XCTUnwrap(SDEFParser.parse(sample)?.suites.first)
        XCTAssertEqual(suite.classes.first?.properties.first?.name, "name")
        XCTAssertEqual(suite.classes.first?.elements, ["window"])
        XCTAssertEqual(suite.enumerations.first?.values, ["yes", "no"])
    }

    func testFilter() throws {
        let dictionary = try XCTUnwrap(SDEFParser.parse(sample))
        let filtered = SDEFParser.filter(dictionary, query: "COUNT")
        XCTAssertEqual(filtered.suites.map(\.name), ["Text Suite"])
        XCTAssertEqual(SDEFParser.filter(dictionary, query: "").suites.count, 2)
    }

    func testMalformedXMLReturnsNil() {
        XCTAssertNil(SDEFParser.parse("<dictionary><suite>"))
    }
}

final class FixedFormTests: XCTestCase {
    func testZones() {
        XCTAssertEqual(FixedForm.zone(ofColumn: 3), .sequence)
        XCTAssertEqual(FixedForm.zone(ofColumn: 7), .indicator)
        XCTAssertEqual(FixedForm.zone(ofColumn: 72), .code)
        XCTAssertEqual(FixedForm.zone(ofColumn: 73), .identification)
    }

    func testCommentsAndOverflow() {
        XCTAssertTrue(FixedForm.isComment("      * note"))
        XCTAssertTrue(FixedForm.isComment("C comment", cobol: false))
        XCTAssertEqual(FixedForm.overflow(String(repeating: "A", count: 75)), 3)
        XCTAssertEqual(FixedForm.overflow("      * " + String(repeating: "A", count: 80)), 0)
    }

    func testCopyName() {
        XCTAssertEqual(CobolCopybook.copyName(inLine: "       COPY CUSTOMER."), "CUSTOMER")
        XCTAssertEqual(CobolCopybook.copyName(inLine: "       COPY \"CUST-REC\" OF LIB."), "CUST-REC")
        XCTAssertNil(CobolCopybook.copyName(inLine: "      * COPY IGNORED."))
        XCTAssertNil(CobolCopybook.copyName(inLine: "       MOVE A TO B."))
    }

    func testResolveSearchesDirectoriesInOrder() {
        let existing: Set<String> = ["/lib/CUSTOMER.cpy", "/src/other.cbl"]
        let found = CobolCopybook.resolve("CUSTOMER", in: ["/src", "/lib"]) { existing.contains($0) }
        XCTAssertEqual(found, "/lib/CUSTOMER.cpy")
        XCTAssertNil(CobolCopybook.resolve("MISSING", in: ["/src"]) { existing.contains($0) })
    }
}
