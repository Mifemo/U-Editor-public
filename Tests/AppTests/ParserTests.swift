import XCTest
@testable import UEditorKit

final class DiffParserTests: XCTestCase {
    func testLineNumbersAndHeaderLookalikesInsideHunk() {
        let diff = """
        diff --git a/a b.txt b/a b.txt
        index 111..222 100644
        --- a/a b.txt
        +++ b/a b.txt
        @@ -1,3 +1,3 @@
         keep
        --- sql comment
        +++counter
         tail
        """
        let files = DiffParser.parse(unifiedDiffOutput: diff)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files[0].filePath, "a b.txt")   // path with a space
        let lines = files[0].hunks[0].lines
        XCTAssertEqual(lines.map(\.type), [.context, .removed, .added, .context])
        XCTAssertEqual(lines[1].content, "-- sql comment")
        XCTAssertEqual(lines[2].content, "++counter")
        XCTAssertEqual(lines.map(\.oldLineNumber), [1, 2, nil, 3])
        XCTAssertEqual(lines.map(\.newLineNumber), [1, nil, 2, 3])
    }

    func testRename() {
        let diff = """
        diff --git a/old.txt b/new.txt
        similarity index 100%
        rename from old.txt
        rename to new.txt
        """
        let files = DiffParser.parse(unifiedDiffOutput: diff)
        XCTAssertEqual(files.first?.filePath, "new.txt")
        XCTAssertEqual(files.first?.oldFilePath, "old.txt")
        XCTAssertEqual(files.first?.status, .renamed)
    }
}

final class Conflict3WayParserTests: XCTestCase {
    func testSections() {
        let text = "before\n<<<<<<< HEAD\nours\n=======\ntheirs\n>>>>>>> topic\nafter"
        let sections = Conflict3WayParser().parse(text)
        XCTAssertEqual(sections.map(\.type), [.normal, .ours, .theirs, .normal])
        XCTAssertEqual(sections[1].content, "ours")
        XCTAssertEqual(sections[2].content, "theirs")
    }

    func testEmptySideIsKept() {
        let text = "<<<<<<< HEAD\n=======\nadded\n>>>>>>> topic"
        let sections = Conflict3WayParser().parse(text)
        XCTAssertEqual(sections.map(\.type), [.ours, .theirs])
        XCTAssertEqual(sections[0].content, "")
    }

    func testBaseMarkerWithoutLabel() {
        let text = "<<<<<<< HEAD\na\n|||||||\nb\n=======\nc\n>>>>>>> t"
        XCTAssertEqual(Conflict3WayParser().parse(text).map(\.type), [.ours, .base, .theirs])
    }

    func testHasConflictsIgnoresMarkdownUnderline() {
        let parser = Conflict3WayParser()
        XCTAssertFalse(parser.hasConflicts("Title\n=======\ntext"))
        XCTAssertTrue(parser.hasConflicts("<<<<<<< a\nx\n=======\ny\n>>>>>>> b"))
    }
}

final class ANSIParserTests: XCTestCase {
    func testColorAndReset() {
        let segments = ANSIParser.parse("\u{1B}[31mred\u{1B}[0m plain")
        XCTAssertEqual(segments.map(\.text), ["red", " plain"])
        XCTAssertEqual(segments[0].attributes, [.foregroundColor(.red)])
        XCTAssertEqual(segments[1].attributes, [])
    }

    func testEmptySGRIsReset() {
        let segments = ANSIParser.parse("\u{1B}[1mbold\u{1B}[mplain")
        XCTAssertEqual(segments[1].attributes, [])
    }

    func testTrueColorAnd256Color() {
        let rgb = ANSIParser.parse("\u{1B}[38;2;1;2;3mx")
        XCTAssertEqual(rgb[0].attributes, [.foregroundColor(.rgb(1, 2, 3))])
        let indexed = ANSIParser.parse("\u{1B}[48;5;300mx") // out of range must clamp, not trap
        XCTAssertEqual(indexed[0].attributes, [.backgroundColor(.index(255))])
    }

    func testUnknownCSISequencesAreDroppedWithoutSwallowingText() {
        let text = ANSIParser.parse("a\u{1B}[2Kb\u{1B}[?25lc").map(\.text).joined()
        XCTAssertEqual(text, "abc")
    }

    func testNewColorReplacesOldAndStylesSwitchOff() {
        let segments = ANSIParser.parse("\u{1B}[1;31mA\u{1B}[32;22mB")
        XCTAssertEqual(segments[1].attributes, [.foregroundColor(.green)])
    }
}

final class CompilerErrorParserTests: XCTestCase {
    func testSwiftError() {
        let error = CompilerErrorParser.parse(line: "/tmp/x.swift:10:5: error: boom")
        XCTAssertEqual(error?.file.path, "/tmp/x.swift")
        XCTAssertEqual(error?.lineNumber, 10)
        XCTAssertEqual(error?.columnNumber, 5)
        XCTAssertEqual(error?.severity, .error)
        XCTAssertEqual(error?.message, "boom")
    }

    func testColoredOutputIsParsed() {
        let line = "\u{1B}[1m/tmp/x.swift:3:1: \u{1B}[31merror: \u{1B}[0mbad"
        XCTAssertNotNil(CompilerErrorParser.parse(line: line))
    }

    func testTimestampIsNotAnError() {
        XCTAssertNil(CompilerErrorParser.parse(line: "10:20:30: started"))
    }

    func testRustArrow() {
        let error = CompilerErrorParser.parse(line: "  --> src/main.rs:3:9", workingDirectory: URL(fileURLWithPath: "/proj"))
        XCTAssertEqual(error?.file.path, "/proj/src/main.rs")
        XCTAssertEqual(error?.lineNumber, 3)
        XCTAssertEqual(error?.language, "rust")
    }
}

final class UTF8StreamDecoderTests: XCTestCase {
    func testSplitCharacterIsReassembled() {
        let decoder = UTF8StreamDecoder()
        XCTAssertEqual(decoder.decode([0xC3]), "")
        XCTAssertEqual(decoder.decode([0xA9, 0x21]), "é!")
    }

    func testFlushReplacesIncompleteTail() {
        let decoder = UTF8StreamDecoder()
        _ = decoder.decode([0xE2, 0x82])
        XCTAssertEqual(decoder.flush(), "\u{FFFD}")
    }

    func testInvalidBytesDoNotStallTheStream() {
        let decoder = UTF8StreamDecoder()
        XCTAssertEqual(decoder.decode([0xFF, 0x61]), "\u{FFFD}a")
    }
}

final class JSONRPCIDTests: XCTestCase {
    func testIntAndStringIds() throws {
        let intMessage = try JSONDecoder().decode(JSONRPCMessage.self, from: Data(#"{"jsonrpc":"2.0","id":7,"method":"m"}"#.utf8))
        XCTAssertEqual(intMessage.id, .int(7))
        let stringMessage = try JSONDecoder().decode(JSONRPCMessage.self, from: Data(#"{"jsonrpc":"2.0","id":"abc","method":"m"}"#.utf8))
        XCTAssertEqual(stringMessage.id, .string("abc"))
    }

    func testZeroAndOneStayNumbers() throws {
        let value = try JSONDecoder().decode(AnyCodable.self, from: Data(#"{"line":1,"character":0,"flag":true}"#.utf8))
        guard case .object(let object) = value else { return XCTFail("object expected") }
        guard case .int(1)? = object["line"], case .int(0)? = object["character"], case .bool(true)? = object["flag"] else {
            return XCTFail("numbers must not turn into booleans")
        }
    }
}

final class SessionStoreTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "SessionStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testRoundTripAndClear() {
        let defaults = makeDefaults()
        let session = EditorSession(projectPath: "/p", openFiles: ["/p/a", "/p/b"], activeFile: "/p/b")
        SessionStore.save(session, defaults: defaults)
        XCTAssertEqual(SessionStore.load(defaults: defaults), session)
        SessionStore.save(EditorSession(), defaults: defaults)
        XCTAssertNil(SessionStore.load(defaults: defaults))
    }

    func testPruneDropsMissingFilesAndFixesActive() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let existing = dir.appendingPathComponent("a.txt")
        try "x".write(to: existing, atomically: true, encoding: .utf8)

        let pruned = SessionStore.pruned(EditorSession(
            projectPath: dir.path + "/missing",
            openFiles: [existing.path, dir.path + "/gone.txt", existing.path],
            activeFile: dir.path + "/gone.txt"
        ))
        XCTAssertNil(pruned.projectPath)
        XCTAssertEqual(pruned.openFiles, [existing.path])
        XCTAssertEqual(pruned.activeFile, existing.path)
    }
}
