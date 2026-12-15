import XCTest
@testable import UEditorKit

final class TextFileFormatTests: XCTestCase {
    func testUTF8WithAndWithoutBOM() {
        let plain = TextFileFormat.decode(Data("héllo\n".utf8))
        XCTAssertEqual(plain.text, "héllo\n")
        XCTAssertEqual(plain.format, TextFileFormat(encoding: .utf8, hasBOM: false, lineEnding: .lf))

        let bom = TextFileFormat.decode(Data([0xEF, 0xBB, 0xBF]) + Data("a\r\nb\r\n".utf8))
        XCTAssertEqual(bom.text, "a\nb\n")
        XCTAssertEqual(bom.format, TextFileFormat(encoding: .utf8, hasBOM: true, lineEnding: .crlf))
        XCTAssertEqual(bom.format.encode(bom.text), Data([0xEF, 0xBB, 0xBF]) + Data("a\r\nb\r\n".utf8))
    }

    func testUTF16LittleEndianBOM() throws {
        let data = Data([0xFF, 0xFE]) + "hi\n".data(using: .utf16LittleEndian)!
        let decoded = TextFileFormat.decode(data)
        XCTAssertEqual(decoded.text, "hi\n")
        XCTAssertEqual(decoded.format.encoding, .utf16LittleEndian)
        XCTAssertTrue(decoded.format.hasBOM)
        XCTAssertEqual(decoded.format.encode(decoded.text), data)
    }

    func testLatin1FallbackRoundTrips() throws {
        let data = try XCTUnwrap("Grüße\n".data(using: .windowsCP1252))
        let decoded = TextFileFormat.decode(data)
        XCTAssertEqual(decoded.text, "Grüße\n")
        XCTAssertNotEqual(decoded.format.encoding, .utf8)
        XCTAssertEqual(decoded.format.encode(decoded.text), data)
    }

    func testLineEndingDetection() {
        XCTAssertEqual(TextFileFormat.detectLineEnding("a\nb\n"), .lf)
        XCTAssertEqual(TextFileFormat.detectLineEnding("a\r\nb\r\nc\n"), .crlf)
        XCTAssertEqual(TextFileFormat.detectLineEnding("a\rb\r"), .cr)
        XCTAssertEqual(TextFileFormat.detectLineEnding("no newline"), .lf)
        XCTAssertEqual(TextFileFormat.normalizedLineEndings("a\r\nb\rc"), "a\nb\nc")
    }

    func testEncodeFailsForUnrepresentableCharacters() {
        XCTAssertNil(TextFileFormat(encoding: .ascii).encode("€"))
        XCTAssertEqual(TextFileFormat(encoding: .utf8, lineEnding: .crlf).encode("a\nb"), Data("a\r\nb".utf8))
    }

    func testDecodeWithChosenEncoding() {
        let data = Data([0x47, 0x72, 0xFC, 0x0A]) // "Grü\n" in Latin 1
        XCTAssertEqual(TextFileFormat.decode(data, as: .isoLatin1)?.text, "Grü\n")
        XCTAssertNil(TextFileFormat.decode(Data([0xFF, 0xFF, 0xC3]), as: .utf8))
    }
}
