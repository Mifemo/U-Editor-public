import XCTest
@testable import UEditorKit

final class TestDiscoveryTests: XCTestCase {
    func testSwiftPM() {
        let list = TestFramework.swiftPM.parseList("""
        Building for debugging...
        AppTests.LineDiffTests/testIdenticalTextsHaveNoHunks
        AppTests.LineDiffTests/testOperationsDescribeTheChange
        """)
        XCTAssertEqual(list.map(\.name), ["testIdenticalTextsHaveNoHunks", "testOperationsDescribeTheChange"])
        XCTAssertEqual(list.first?.group, "AppTests.LineDiffTests")
        let results = TestFramework.swiftPM.parseResults("""
        Test Case '-[AppTests.LineDiffTests testIdenticalTextsHaveNoHunks]' passed (0.001 seconds).
        Test Case '-[AppTests.LineDiffTests testOperationsDescribeTheChange]' failed (0.002 seconds).
        """)
        XCTAssertEqual(results["AppTests.LineDiffTests/testIdenticalTextsHaveNoHunks"], .passed)
        XCTAssertEqual(results["AppTests.LineDiffTests/testOperationsDescribeTheChange"], .failed)
    }

    func testPytest() {
        let list = TestFramework.pytest.parseList("""
        tests/test_math.py::test_add
        tests/test_math.py::TestDivision::test_by_zero

        2 tests collected in 0.01s
        """)
        XCTAssertEqual(list.map(\.name), ["test_add", "TestDivision.test_by_zero"])
        XCTAssertEqual(list.first?.group, "tests/test_math.py")
        let results = TestFramework.pytest.parseResults("""
        PASSED tests/test_math.py::test_add
        FAILED tests/test_math.py::TestDivision::test_by_zero - ZeroDivisionError
        """)
        XCTAssertEqual(results["tests/test_math.py::test_add"], .passed)
        XCTAssertEqual(results["tests/test_math.py::TestDivision::test_by_zero"], .failed)
    }

    func testCargo() {
        let list = TestFramework.cargo.parseList("tests::adds: test\nparser::tests::empty: test\n\n2 tests, 0 benchmarks")
        XCTAssertEqual(list.map(\.id), ["tests::adds", "parser::tests::empty"])
        XCTAssertEqual(list[1].group, "parser::tests")
        let results = TestFramework.cargo.parseResults("test tests::adds ... ok\ntest parser::tests::empty ... FAILED\ntest x ... ignored")
        XCTAssertEqual(results, ["tests::adds": .passed, "parser::tests::empty": .failed, "x": .skipped])
    }

    func testGo() {
        let list = TestFramework.go.parseList("TestAdd\nTestSub\nok  \texample.com/m\t0.1s")
        XCTAssertEqual(list.map(\.name), ["TestAdd", "TestSub"])
        let results = TestFramework.go.parseResults("=== RUN   TestAdd\n--- PASS: TestAdd (0.00s)\n--- FAIL: TestSub (0.00s)")
        XCTAssertEqual(results, ["TestAdd": .passed, "TestSub": .failed])
        XCTAssertEqual(TestFramework.go.runCommand(for: TestItem(id: "TestAdd", name: "TestAdd", group: "")),
                       "go test -v -run '^TestAdd$' ./...")
    }
}
