import XCTest
@testable import LSPClient

final class LSPClientTests: XCTestCase {
    func testExample() throws {
        let client = LSPClient()
        XCTAssertNotNil(client)
    }
}
