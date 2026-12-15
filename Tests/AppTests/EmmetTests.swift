import XCTest
@testable import UEditorKit

final class EmmetTests: XCTestCase {
    private func html(_ abbreviation: String) -> String? {
        guard let body = Emmet.expand(abbreviation) else { return nil }
        return Snippet(trigger: "", title: "", detail: "", body: body).expand().text
    }

    func testSimpleElements() {
        XCTAssertEqual(html("p"), "<p></p>")
        XCTAssertEqual(html("a"), "<a href=\"\"></a>")
        XCTAssertEqual(html("img"), "<img src=\"\" alt=\"\">")
        XCTAssertEqual(html("div#main.box.wide"), "<div id=\"main\" class=\"box wide\"></div>")
        XCTAssertEqual(html(".card"), "<div class=\"card\"></div>")
    }

    func testChildrenMultiplicationAndNumbering() {
        XCTAssertEqual(html("ul>li.item$*3"), """
        <ul>
          <li class="item1"></li>
          <li class="item2"></li>
          <li class="item3"></li>
        </ul>
        """)
        XCTAssertEqual(html("ol>li*2>a[href=#]{Item $$}"), """
        <ol>
          <li><a href="#">Item 01</a></li>
          <li><a href="#">Item 02</a></li>
        </ol>
        """)
    }

    func testSiblingsClimbUpAndGroups() {
        XCTAssertEqual(html("h1{Title}+p"), "<h1>Title</h1>\n<p></p>")
        XCTAssertEqual(html("div>p^span"), "<div>\n  <p></p>\n</div>\n<span></span>")
        XCTAssertEqual(html("(header>nav)+footer"), "<header>\n  <nav></nav>\n</header>\n<footer></footer>")
        XCTAssertEqual(html("input[type=email name='e mail' required]"),
                       "<input type=\"email\" name=\"e mail\" required=\"\">")
    }

    func testFieldsAreTabStops() {
        let body = Emmet.expand("a")
        XCTAssertEqual(body, "<a href=\"${1}\">${2}</a>$0")
    }

    func testRejectsNonAbbreviations() {
        XCTAssertNil(Emmet.expand("hello"))
        XCTAssertNil(Emmet.expand("div>"))
        XCTAssertNil(Emmet.expand("p*0"))
        XCTAssertNil(Emmet.expand(""))
    }

    func testAbbreviationAtCaret() {
        let text = "  <body>ul>li{Hello world}"
        let range = Emmet.abbreviationRange(in: text, caret: (text as NSString).length)
        XCTAssertEqual(range.map { (text as NSString).substring(with: $0) }, "ul>li{Hello world}")
        XCTAssertNil(Emmet.abbreviationRange(in: "<div", caret: 4))
    }
}
