import XCTest
@testable import UEditorKit

final class SignatureHelpTests: XCTestCase {
    private func decode(_ json: String) throws -> SignatureHelpResponse {
        try JSONDecoder().decode(SignatureHelpResponse.self, from: Data(json.utf8))
    }

    func testActiveParameterByText() throws {
        let response = try decode("""
        {"signatures":[{"label":"func move(from: Int, to: Int)","parameters":[{"label":"from: Int"},{"label":"to: Int"}]}],
         "activeSignature":0,"activeParameter":1}
        """)
        XCTAssertEqual(response.text, "func move(from: Int, **to: Int**)")
    }

    func testActiveParameterByOffsetsAndNull() throws {
        let response = try decode("""
        {"signatures":[{"label":"f(a, b)","parameters":[{"label":[2,3]},{"label":[5,6]}],"activeParameter":0}]}
        """)
        XCTAssertEqual(response.text, "f(**a**, b)")
        XCTAssertNil(try decode("null").text)
        XCTAssertNil(try decode(#"{"signatures":[]}"#).text)
    }
}
