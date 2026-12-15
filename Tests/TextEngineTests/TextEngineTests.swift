import XCTest
@testable import TextEngineLib

final class TextBufferTests: XCTestCase {
    
    var buffer: TextBuffer!
    
    override func setUp() {
        super.setUp()
        buffer = TextBuffer(initialContent: "Hello, World!")
    }
    
    override func tearDown() {
        buffer = nil
        super.tearDown()
    }
    
    func testInitialContent() async {
        let content = await buffer.content
        XCTAssertEqual(content, "Hello, World!")
    }
    
    func testBufferLength() async {
        let length = await buffer.length
        XCTAssertEqual(length, 13)
    }
    
    func testInsertion() async {
        await buffer.insert(" This is cool", at: 13)
        let content = await buffer.content
        XCTAssertEqual(content, "Hello, World! This is cool")
    }
    
    func testDeletion() async {
        await buffer.delete(range: 0..<5)
        let content = await buffer.content
        XCTAssertEqual(content, ", World!")
    }
    
    func testReplacement() async {
        await buffer.replace(range: 0..<5, with: "Hi")
        let content = await buffer.content
        XCTAssertEqual(content, "Hi, World!")
    }
    
    func testUndo() async {
        await buffer.insert("!", at: 13)
        let canUndoValue = await buffer.canUndo
        XCTAssertTrue(canUndoValue)
        await buffer.undo()
        let content = await buffer.content
        XCTAssertEqual(content, "Hello, World!")
    }
    
    func testRedo() async {
        await buffer.insert("!", at: 13)
        await buffer.undo()
        let canRedoValue = await buffer.canRedo
        XCTAssertTrue(canRedoValue)
        await buffer.redo()
        let content = await buffer.content
        // Redo re-applies the undone insertion.
        XCTAssertEqual(content, "Hello, World!!")
    }
    
    func testMultipleUndoRedo() async {
        await buffer.insert("!", at: 13)
        await buffer.insert("?", at: 14)
        
        // Undo twice
        await buffer.undo()
        await buffer.undo()
        
        var content = await buffer.content
        XCTAssertEqual(content, "Hello, World!")
        
        // Redo once
        await buffer.redo()
        content = await buffer.content
        XCTAssertEqual(content, "Hello, World!!")
    }
    
    func testLineColumnConversion() async {
        let multilineContent = "Line 1\nLine 2\nLine 3"
        let multilineBuffer = TextBuffer(initialContent: multilineContent)
        
        if let position = await multilineBuffer.lineColumnToPosition(line: 1, column: 3) {
            XCTAssertEqual(position, 10) // "Line 1\nLin"
        }
        
        if let lineCol = await multilineBuffer.positionToLineColumn(position: 10) {
            XCTAssertEqual(lineCol.line, 1)
            XCTAssertEqual(lineCol.column, 3)
        }
    }
    
    func testSubstringExtraction() async {
        let content = await buffer.substring(from: 0, to: 5)
        XCTAssertEqual(content, "Hello")
    }
    
    func testLargeFilePerformance() async {
        // Create a large buffer (10MB of text)
        let largeContent = String(repeating: "Lorem ipsum dolor sit amet, consectetur adipiscing elit.\n", count: 200000)
        let largeBuffer = TextBuffer(initialContent: largeContent)
        
        let startTime = Date()
        
        // Perform multiple operations
        for i in 0..<100 {
            await largeBuffer.insert("X", at: i * 100)
        }
        
        let elapsed = Date().timeIntervalSince(startTime)
        print("Large file operations took \(elapsed)s")
        
        // Should complete in reasonable time (< 5 seconds)
        XCTAssertLessThan(elapsed, 5.0)
    }
    
    func testCursorPositionTracking() async {
        await buffer.insert("!", at: 13)
        let cursorPos = await buffer.cursorPosition
        XCTAssertEqual(cursorPos, 14)
    }
    
    func testUndoStackLimit() async {
        let limitedBuffer = TextBuffer(initialContent: "", maxUndoDepth: 5)
        
        // Insert 10 items (only 5 should remain in undo stack)
        for i in 0..<10 {
            await limitedBuffer.insert("X", at: i)
        }
        
        // Should only be able to undo 5 times
        for _ in 0..<5 {
            let canUndoValue = await limitedBuffer.canUndo
            XCTAssertTrue(canUndoValue)
            await limitedBuffer.undo()
        }
        
        let canUndoValue = await limitedBuffer.canUndo
        XCTAssertFalse(canUndoValue)
    }
}

final class SyntaxHighlighterTests: XCTestCase {
    
    var highlighter: SyntaxHighlighter!
    
    override func setUp() {
        super.setUp()
        highlighter = SyntaxHighlighter(language: .swift, isDarkMode: false)
    }
    
    override func tearDown() {
        highlighter = nil
        super.tearDown()
    }
    
    func testMarkdownHighlighting() async {
        let markdownHighlighter = SyntaxHighlighter(language: .markdown)
        let content = "# Header\nThis is **bold** text."
        
        let highlights = await markdownHighlighter.highlight(content: content)
        XCTAssertGreaterThan(highlights.count, 0)
    }
    
    func testJSONHighlighting() async {
        let jsonHighlighter = SyntaxHighlighter(language: .json)
        let content = """
        {
            "name": "value",
            "number": 42
        }
        """
        
        let highlights = await jsonHighlighter.highlight(content: content)
        XCTAssertGreaterThan(highlights.count, 0)
        
        // Should have string highlights
        let stringHighlights = highlights.filter { $0.type == .string }
        XCTAssertGreaterThan(stringHighlights.count, 0)
    }
    
    func testSwiftHighlighting() async {
        let swiftHighlighter = SyntaxHighlighter(language: .swift)
        let content = """
        let name = "John"
        func greet() {
            print("Hello")
        }
        """
        
        let highlights = await swiftHighlighter.highlight(content: content)
        XCTAssertGreaterThan(highlights.count, 0)
        
        // Should have keyword highlights
        let keywordHighlights = highlights.filter { $0.type == .keyword }
        XCTAssertGreaterThan(keywordHighlights.count, 0)
    }
    
    func testPythonHighlighting() async {
        let pythonHighlighter = SyntaxHighlighter(language: .python)
        let content = """
        def greet(name):
            print(f"Hello {name}")
            return True
        """
        
        let highlights = await pythonHighlighter.highlight(content: content)
        XCTAssertGreaterThan(highlights.count, 0)
    }
    
    func testThemeSwitch() async {
        let lightHighlighter = SyntaxHighlighter(language: .swift, isDarkMode: false)
        await lightHighlighter.setDarkMode(false)
        
        let content = "let x = 42"
        let lightHighlights = await lightHighlighter.highlight(content: content)
        
        await lightHighlighter.setDarkMode(true)
        let darkHighlights = await lightHighlighter.highlight(content: content)
        
        // Same range structure, different colors
        XCTAssertEqual(lightHighlights.count, darkHighlights.count)
    }
    
    func testLanguageDetection() {
        XCTAssertEqual(SupportedLanguage.fromFileExtension("swift"), .swift)
        XCTAssertEqual(SupportedLanguage.fromFileExtension("py"), .python)
        XCTAssertEqual(SupportedLanguage.fromFileExtension("md"), .markdown)
        XCTAssertEqual(SupportedLanguage.fromFileExtension("json"), .json)
        XCTAssertNil(SupportedLanguage.fromFileExtension("unknown"))
    }
}

final class SyntaxHighlightTypeTests: XCTestCase {
    
    func testColorRepresentation() {
        let keyword = SyntaxHighlightType.keyword
        
        let lightColor = keyword.lightModeColor()
        XCTAssertGreaterThanOrEqual(lightColor.red, 0)
        XCTAssertLessThanOrEqual(lightColor.red, 255)
        
        let darkColor = keyword.darkModeColor()
        XCTAssertGreaterThanOrEqual(darkColor.red, 0)
        XCTAssertLessThanOrEqual(darkColor.red, 255)
    }
    
    func testAllHighlightTypesHaveColors() {
        for highlightType in SyntaxHighlightType.allCases {
            let lightColor = highlightType.lightModeColor()
            let darkColor = highlightType.darkModeColor()
            
            XCTAssertGreaterThanOrEqual(lightColor.red, 0)
            XCTAssertGreaterThanOrEqual(darkColor.red, 0)
        }
    }
}

/// `.editorconfig` lookup walks up to the filesystem root and stops there.
final class EditorConfigLookupTests: XCTestCase {
    func testLookupTerminatesForMissingAndRootFiles() {
        // Used to loop forever: URL("/").deletingLastPathComponent() is "/.." rather than "/".
        _ = EditorConfig.settings(forFile: "/nonexistent-dir/file.swift")
        _ = EditorConfig.settings(forFile: "/file.swift")
    }

    func testNearestConfigApplies() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ue-ec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try "root = true\n[*.swift]\nindent_style = space\nindent_size = 2\n"
            .write(to: dir.appendingPathComponent(".editorconfig"), atomically: true, encoding: .utf8)
        let settings = EditorConfig.settings(forFile: dir.appendingPathComponent("a.swift").path)
        XCTAssertEqual(settings.indentSize, 2)
    }
}

