import XCTest
@testable import UEditorKit

final class CalcEngineTests: XCTestCase {
    private func eval(_ text: String, _ variables: [String: Double] = [:]) throws -> Double {
        var engine = CalcEngine()
        engine.variables = variables
        return try engine.evaluate(text)
    }

    func testPrecedenceAndAssociativity() throws {
        XCTAssertEqual(try eval("2 + 3 * 4"), 14)
        XCTAssertEqual(try eval("(2 + 3) * 4"), 20)
        XCTAssertEqual(try eval("2 ^ 3 ^ 2"), 512)
        XCTAssertEqual(try eval("-2^2"), -4)
        XCTAssertEqual(try eval("10 / 4"), 2.5)
        XCTAssertEqual(try eval("7 mod 3"), 1)
        XCTAssertEqual(try eval("2**10"), 1024)
        XCTAssertEqual(try eval("6 × 7 ÷ 2"), 21)
    }

    func testNumbersAndPercent() throws {
        XCTAssertEqual(try eval("1,234.5 + 0.5"), 1235)
        // Inside a call a comma separates arguments, even before three digits.
        XCTAssertEqual(try eval("sum(950,320)"), 1270)
        XCTAssertEqual(try eval("max(1,234)"), 234)
        XCTAssertEqual(try eval("2 * (1,000 + 1)"), 2002)
        XCTAssertEqual(try eval("1e3 + .5"), 1000.5)
        XCTAssertEqual(try eval("200 + 10%"), 220, accuracy: 1e-9)
        XCTAssertEqual(try eval("200 - 25%"), 150, accuracy: 1e-9)
        XCTAssertEqual(try eval("50% * 80"), 40, accuracy: 1e-9)
        XCTAssertEqual(try eval("$12 * 3"), 36)
        XCTAssertEqual(try eval("5!"), 120)
    }

    func testFunctionsConstantsVariables() throws {
        XCTAssertEqual(try eval("sqrt(16) + abs(-2)"), 6)
        XCTAssertEqual(try eval("round(3.14159, 2)"), 3.14, accuracy: 1e-12)
        XCTAssertEqual(try eval("max(1, 5, 3) + min(4, 2)"), 7)
        XCTAssertEqual(try eval("avg(2, 4, 6)"), 4)
        XCTAssertEqual(try eval("sin(pi / 2)"), 1, accuracy: 1e-12)
        XCTAssertEqual(try eval("log(1000)"), 3, accuracy: 1e-12)
        XCTAssertEqual(try eval("price * 2", ["price": 21]), 42)
        var engine = CalcEngine()
        _ = try engine.evaluate("6 * 7")
        XCTAssertEqual(try engine.evaluate("ans + 1"), 43)
    }

    func testErrors() {
        XCTAssertThrowsError(try eval("2 +"))
        XCTAssertThrowsError(try eval("(1 + 2"))
        XCTAssertThrowsError(try eval("foo + 1"))
        XCTAssertThrowsError(try eval("bar(2)"))
        XCTAssertThrowsError(try eval("1 / 0")) // infinity is not a result
    }

    func testFormatting() {
        XCTAssertEqual(CalcEngine.format(0.1 + 0.2), "0.3")
        XCTAssertEqual(CalcEngine.format(1.0 / 3.0, fractionDigits: 4), "0.3333")
        XCTAssertEqual(CalcEngine.format(42), "42")
        XCTAssertEqual(CalcEngine.format(-0.0), "0")
        XCTAssertEqual(CalcEngine.format(2e20), "2e+20")
    }
}

final class CalcAnalyzerTests: XCTestCase {
    private let options = CalcOptions()

    private func annotations(_ text: String, _ language: String?) -> [CalcAnnotation] {
        CalcAnalyzer.annotations(for: text, languageId: language, options: options)
    }

    func testInlineResultInProse() {
        let text = "Shopping\n(12 + 8) * 1.19 =\nTotal: 3 * 4 =\nnothing here = \n- 2^8 ="
        let result = annotations(text, "markdown")
        XCTAssertEqual(result.map(\.text), ["23.8", "12", "256"])
        XCTAssertEqual(result.map(\.line), [1, 2, 4])
        XCTAssertTrue(result.allSatisfy { $0.kind == .inline })
        // The result goes right after the "=".
        let ns = text as NSString
        XCTAssertEqual(ns.substring(with: NSRange(location: result[0].location - 1, length: 1)), "=")
    }

    func testVariablesInProse() {
        let text = "price = 120\ntax = price * 19%\nprice + tax ="
        let result = annotations(text, "md")
        XCTAssertEqual(result.map(\.text), ["22.8", "142.8"])
        XCTAssertEqual(result.map(\.kind), [.value, .inline])
    }

    func testCodeFilesOnlyUseComments() {
        let swift = "let x = 5\nlet y = 3 * 4 =\n// 60 * 60 * 24 ="
        XCTAssertEqual(annotations(swift, "swift").map(\.text), ["86400"])
        let python = "# 2 ** 10 =\nprint(1)"
        XCTAssertEqual(annotations(python, "python").map(\.text), ["1024"])
    }

    func testNoResultForBareNumbersAndComparisons() {
        XCTAssertTrue(annotations("Page 5 =\na == b\nx >= 3", "markdown").isEmpty)
    }

    func testCalcBlock() {
        let text = "Intro\n```calc\nrent = 950\nfood = 320 # groceries\n\nrent + food\ntotal\nbogus +\n```\nleft = rent * 2 ="
        let result = annotations(text, "markdown")
        XCTAssertEqual(result.filter { $0.kind == .value }.map(\.text), ["950", "320", "1270", "1270"])
        XCTAssertEqual(result.filter { $0.kind == .error }.count, 1)
        // Block variables are available after the block.
        XCTAssertEqual(result.last?.text, "1900")
    }

    func testModAsFunctionAndOperator() throws {
        var engine = CalcEngine()
        XCTAssertEqual(try engine.evaluate("mod(7, 3)"), 1)
        XCTAssertEqual(try engine.evaluate("7 mod 3"), 1)
    }

    func testHalvesRoundUpAndZeroDecimals() {
        XCTAssertEqual(CalcEngine.format(2.5, fractionDigits: 0), "3")
        XCTAssertEqual(CalcEngine.format(0.125, fractionDigits: 2), "0.13")
        XCTAssertEqual(CalcEngine.format(0.04, fractionDigits: 0), "0")
        XCTAssertEqual(CalcEngine.format(-2.5, fractionDigits: 0), "-3")
    }

    func testTotalDoesNotCountEarlierTotals() {
        let text = "```calc\nrent = 950\nfood = 320\ntotal\ntotal\n```"
        let values = annotations(text, "markdown").filter { $0.kind == .value }.map(\.text)
        XCTAssertEqual(values, ["950", "320", "1270", "1270"])
    }

    func testHugeTableRangesAreClamped() {
        let text = "| A | B |\n|---|---|\n| 1 | =SUM(A1:A999999999) |\n| 2 | |"
        let result = annotations(text, "markdown")
        XCTAssertTrue(result.contains { $0.text == "3" }, "\(result.map(\.text))")
    }

    func testInlineResultsInClosedComments() {
        XCTAssertEqual(annotations("<!-- 2 * 3 = -->", "html").first?.text, "6")
        XCTAssertEqual(annotations("/* 2 * 3 = */", "css").first?.text, "6")
    }

    func testDisabled() {
        var off = options
        off.enabled = false
        XCTAssertTrue(CalcAnalyzer.annotations(for: "1 + 1 =", languageId: "markdown", options: off).isEmpty)
    }

    func testTableFormulas() {
        let text = """
        | Item | Qty | Price | Sum |
        |------|----:|------:|----:|
        | Pen  | 2   | 1.50  | =B1*C1 |
        | Book | 1   | $12   | =B2*C2 |
        | Total | =SUM(above) | | =SUM(D1:D2) |
        | Avg  | | =AVG(C) | |
        """
        let result = annotations(text, "markdown")
        XCTAssertEqual(result.map(\.text), ["3", "12", "3", "15", "6.75"])
        XCTAssertTrue(result.allSatisfy { $0.kind == .table })
    }

    func testTableFormulasInPreview() {
        let lines = ["| A | B |", "|---|---|", "| 1 | 2 |", "| =SUM(above) | =A1+B1 |"]
        let replaced = TableCalculator.replacingFormulas(inTableLines: lines, options: options)
        XCTAssertEqual(replaced.last, "| **1** | **3** |")
    }

    func testColumnLetters() {
        XCTAssertEqual(TableCalculator.columnLetter(0), "A")
        XCTAssertEqual(TableCalculator.columnLetter(27), "AB")
        XCTAssertEqual(TableCalculator.columnIndex("AB"), 27)
    }
}
