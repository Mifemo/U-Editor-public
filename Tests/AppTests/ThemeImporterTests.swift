import XCTest
@testable import UEditorKit

final class ThemeImporterTests: XCTestCase {
    func testVSCodeTheme() throws {
        let json = """
        {
          "name": "Night Owl",
          // comments are allowed
          "colors": { "editor.background": "#011627", "editor.foreground": "#d6deeb" },
          "tokenColors": [
            { "scope": ["comment", "punctuation.definition.comment"], "settings": { "foreground": "#637777" } },
            { "scope": "string.quoted.double, string", "settings": { "foreground": "#ecc48d" } },
            { "scope": "keyword.control.flow", "settings": { "foreground": "#c792ea" } },
            { "scope": "constant.numeric", "settings": { "foreground": "#F78C6C" } },
            { "scope": "entity.name.type.class", "settings": { "foreground": "#ffcb8b" } }
          ]
        }
        """
        let colors = try XCTUnwrap(ThemeImporter.fromVSCode(Data(json.utf8), fallbackName: "x"))
        XCTAssertEqual(colors.name, "Night Owl")
        XCTAssertEqual(colors.id, "imported.night-owl")
        XCTAssertEqual(colors.background, "#011627")
        XCTAssertEqual(colors.text, "#D6DEEB")
        XCTAssertEqual(colors.comment, "#637777")
        XCTAssertEqual(colors.string, "#ECC48D")
        XCTAssertEqual(colors.keyword, "#C792EA")
        XCTAssertEqual(colors.number, "#F78C6C")
        XCTAssertEqual(colors.type, "#FFCB8B")
    }

    func testTextMateTheme() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict>
          <key>name</key><string>Monokai</string>
          <key>settings</key><array>
            <dict><key>settings</key><dict>
              <key>background</key><string>#272822</string><key>foreground</key><string>#F8F8F2</string>
            </dict></dict>
            <dict><key>scope</key><string>comment</string>
              <key>settings</key><dict><key>foreground</key><string>#75715E</string></dict></dict>
            <dict><key>scope</key><string>keyword, storage</string>
              <key>settings</key><dict><key>foreground</key><string>#F92672</string></dict></dict>
          </array>
        </dict></plist>
        """
        let colors = try XCTUnwrap(ThemeImporter.fromTextMate(Data(plist.utf8), fallbackName: "x"))
        XCTAssertEqual(colors.name, "Monokai")
        XCTAssertEqual(colors.background, "#272822")
        XCTAssertEqual(colors.comment, "#75715E")
        XCTAssertEqual(colors.keyword, "#F92672")
        XCTAssertEqual(colors.string, "#F8F8F2") // no string rule: the text color
    }

    func testHexParsing() {
        XCTAssertNotNil(ThemeColors.rgb("#fff"))
        XCTAssertNotNil(ThemeColors.rgb("#11223344"))
        XCTAssertNil(ThemeColors.rgb("red"))
        XCTAssertNil(ThemeImporter.fromVSCode(Data("{}".utf8), fallbackName: "x"))
    }
}
