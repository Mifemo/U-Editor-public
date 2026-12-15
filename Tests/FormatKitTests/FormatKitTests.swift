import XCTest
@testable import FormatKit

final class FormatKitTests: XCTestCase {
    private func data(_ s: String) -> Data { Data(s.utf8) }

    // MARK: JSON

    func testJSONPrettyAndMinify() throws {
        let pretty = try JSONTools.format("{\"a\":[1,2],\"b\":{}}", pretty: true)
        XCTAssertEqual(pretty, "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {}\n}")
        XCTAssertEqual(try JSONTools.format(pretty, pretty: false), "{\"a\":[1,2],\"b\":{}}")
    }

    func testStrictJSONRejectsCommentsAndTrailingComma() {
        XCTAssertThrowsError(try JSONParser.parse("{\"a\":1,}"))
        XCTAssertThrowsError(try JSONParser.parse("// c\n{}"))
    }

    func testJSONCAllowsCommentsAndTrailingComma() throws {
        let v = try JSONParser.parse("{ // c\n \"a\": 1, /* x */ \"b\": [1,], }", dialect: .jsonc)
        XCTAssertEqual(JSONTools.serialize(v, pretty: false), "{\"a\":1,\"b\":[1]}")
    }

    func testJSON5Features() throws {
        let v = try JSONParser.parse("{a: 'x', b: 0x10, c: +.5, d: Infinity,}", dialect: .json5)
        XCTAssertEqual(JSONTools.serialize(v, pretty: false), "{\"a\":\"x\",\"b\":16,\"c\":0.5,\"d\":Infinity}")
    }

    func testJSONErrorHasPosition() {
        XCTAssertThrowsError(try JSONParser.parse("{\n  \"a\" 1}")) { error in
            XCTAssertTrue("\(error)".contains("line 2"))
        }
    }

    func testJSONUnicodeEscape() throws {
        XCTAssertEqual(try JSONParser.parse("\"\\u00e9\\ud83d\\ude00\""), .string("é😀"))
    }

    func testJSONPathQuery() throws {
        let v = try JSONParser.parse("{\"a\":{\"b\":[10,20,{\"c\":\"x\"}]}}")
        XCTAssertEqual(JSONTools.query(v, path: "$.a.b[1]"), [.number("20")])
        XCTAssertEqual(JSONTools.query(v, path: "a.b[2].c"), [.string("x")])
        XCTAssertEqual(JSONTools.query(v, path: "$.a.b[*]").count, 3)
        XCTAssertEqual(JSONTools.query(v, path: "$.zzz"), [])
    }

    func testNDJSON() throws {
        let doc = try NDJSONFormat().read(data("{\"a\":1}\n\n{\"a\":2}\n"))
        guard case .tree(let node) = doc else { return XCTFail() }
        XCTAssertEqual(node.children.count, 2)
        XCTAssertThrowsError(try NDJSONFormat().read(data("{\"a\":1}\n{bad}\n"))) { XCTAssertTrue("\($0)".contains("Line 2")) }
    }

    // MARK: plist, XML, OPML

    func testPlistXMLAndBinary() throws {
        let xml = "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>n</key><integer>3</integer><key>f</key><true/></dict></plist>"
        guard case .tree(let node) = try PlistFormat().read(data(xml)) else { return XCTFail() }
        XCTAssertEqual(node.children.map { $0.name }, ["f", "n"])
        XCTAssertEqual(node.children[0].value, "true")
        XCTAssertEqual(node.children[1].value, "3")
        let binary = try PropertyListSerialization.data(fromPropertyList: ["k": "v"], format: .binary, options: 0)
        XCTAssertTrue(PlistFormat().sniff(binary))
        XCTAssertTrue(try PlistFormat.xmlText(from: binary).contains("<key>k</key>"))
    }

    func testXMLTree() throws {
        guard case .tree(let node) = try XMLFormat().read(data("<a id=\"1\"><b>hi</b><c/></a>")) else { return XCTFail() }
        XCTAssertEqual(node.name, "a")
        XCTAssertEqual(node.children.map { $0.name }, ["@id", "b", "c"])
        XCTAssertEqual(node.children[1].value, "hi")
        XCTAssertThrowsError(try XMLFormat().read(data("<a><b></a>")))
    }

    func testOPMLToMarkdown() throws {
        let opml = "<opml version=\"2.0\"><head><title>Feeds</title></head><body><outline text=\"News\"><outline text=\"Site\" xmlUrl=\"https://x.org/rss\"/></outline></body></opml>"
        let md = try FormatRegistry.standard.markdown(fileName: "a.opml", data: data(opml))
        XCTAssertEqual(md, "# Feeds\n\n- News\n  - [Site](https://x.org/rss)\n")
    }

    // MARK: subtitles

    func testSRTParseShiftAndWrite() throws {
        let srt = "1\n00:00:01,000 --> 00:00:02,500\nHello\n\n2\n00:01:00,000 --> 00:01:01,000\nBye\nAgain\n"
        let cues = SubtitleFormat.parseCues(srt)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].end, 2.5)
        XCTAssertEqual(cues[1].text, "Bye\nAgain")
        let shifted = SubtitleFormat.shift(srt, by: 1.5, kind: .srt)
        XCTAssertTrue(shifted.contains("00:00:02,500 --> 00:00:04,000"))
        XCTAssertTrue(SubtitleFormat.shift(srt, by: -5, kind: .srt).contains("00:00:00,000 --> 00:00:00,000"))
    }

    func testVTTWithHeaderAndShortTimes() {
        let cues = SubtitleFormat.parseCues("WEBVTT\n\nintro\n01:02.500 --> 01:04.000 align:start\nText\n")
        XCTAssertEqual(cues.count, 1)
        XCTAssertEqual(cues[0].start, 62.5)
        XCTAssertTrue(SubtitleFormat.serialize(cues, kind: .vtt).hasPrefix("WEBVTT\n\n00:01:02.500 --> 00:01:04.000"))
    }

    // MARK: calendar, contacts

    func testICSUnfoldingAndNesting() throws {
        let ics = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Long\r\n  title\\, ok\r\nDTSTART;TZID=Europe/Vienna:20260101T100000\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        guard case .tree(let root) = try ICalendarFormat(kind: .ics).read(data(ics)) else { return XCTFail() }
        XCTAssertEqual(root.name, "VCALENDAR")
        let event = root.children[0]
        XCTAssertEqual(event.name, "VEVENT")
        XCTAssertEqual(event.children[0].value, "Long title, ok")
        XCTAssertEqual(event.children[1].name, "DTSTART")
    }

    func testVCFMultipleCards() throws {
        let vcf = "BEGIN:VCARD\nFN:Ann\nEND:VCARD\nBEGIN:VCARD\nFN:Bob\nEND:VCARD\n"
        guard case .tree(let root) = try ICalendarFormat(kind: .vcf).read(data(vcf)) else { return XCTFail() }
        XCTAssertEqual(root.children.count, 2)
        XCTAssertTrue(ICalendarFormat(kind: .vcf).sniff(data(vcf)))
    }

    // MARK: bibliography

    func testBibTeX() throws {
        let bib = "@article{key1,\n  author = {Doe, J. and {Smith}},\n  title = \"A {Title}\",\n  year = 2020\n}\n@comment{x}\n@book{k2, title={B}}"
        let entries = BibTeXFormat.parse(bib)
        XCTAssertEqual(entries.map { $0.key }, ["key1", "k2"])
        XCTAssertEqual(entries[0].field("author"), "Doe, J. and {Smith}")
        XCTAssertEqual(entries[0].field("title"), "A {Title}")
        XCTAssertEqual(entries[0].field("year"), "2020")
    }

    func testRIS() {
        let ris = "TY  - JOUR\nAU  - Doe, J\nTI  - Title\nER  - \n\nTY  - BOOK\nTI  - Two\nER  - \n"
        let entries = RISFormat.parse(ris)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].field("au"), "Doe, J")
    }

    func testCSLJSON() throws {
        let csl = "[{\"id\":\"a1\",\"type\":\"book\",\"title\":\"T\",\"author\":[{\"family\":\"Doe\",\"given\":\"J\"}],\"issued\":{\"date-parts\":[[1999]]}}]"
        guard case .tree(let node) = try CSLJSONFormat().read(data(csl)) else { return XCTFail() }
        XCTAssertEqual(node.children[0].name, "a1 (book)")
        XCTAssertEqual(node.children[0].children.first { $0.name == "author" }?.value, "J Doe")
        XCTAssertEqual(node.children[0].children.first { $0.name == "year" }?.value, "1999")
    }

    // MARK: notebook, HTML

    func testNotebookToMarkdown() throws {
        let nb = "{\"cells\":[{\"cell_type\":\"markdown\",\"source\":[\"# Hi\\n\",\"text\"]},{\"cell_type\":\"code\",\"source\":\"print(1)\",\"outputs\":[{\"output_type\":\"stream\",\"text\":[\"1\\n\"]}]}],\"metadata\":{\"language_info\":{\"name\":\"python\"}}}"
        let md = try FormatRegistry.standard.markdown(fileName: "n.ipynb", data: data(nb))
        XCTAssertEqual(md, "# Hi\ntext\n\n```python\nprint(1)\n```\n\n```text\n1\n```\n")
    }

    func testHTMLToMarkdown() {
        let html = "<html><head><title>x</title><style>p{}</style></head><body><h1>Title</h1><p>Some <b>bold</b> and <a href=\"https://a.b\">link</a> &amp; more&#33;</p><ul><li>One</li><li>Two</li></ul><script>alert(1)</script></body></html>"
        let md = HTMLText.convert(html, markdown: true)
        XCTAssertEqual(md, "# Title\n\nSome **bold** and [link](https://a.b) & more!\n\n- One\n- Two\n")
        XCTAssertFalse(HTMLText.convert(html, markdown: false).contains("**"))
    }

    func testHTMLPre() {
        XCTAssertEqual(HTMLText.convert("<pre>a\n  b</pre>", markdown: true), "```\na\n  b\n```\n")
    }

    // MARK: mail

    func testEMLMultipartAndEncodedSubject() throws {
        let eml = "From: a@x.org\nTo: b@x.org\nSubject: =?UTF-8?B?w4RwZmVs?=\nContent-Type: multipart/alternative; boundary=\"B\"\n\n--B\nContent-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: quoted-printable\n\nCaf=C3=A9 =\nok\n--B\nContent-Type: text/html\n\n<p>html</p>\n--B--\n"
        let md = try XCTUnwrap(try FormatRegistry.standard.markdown(fileName: "m.eml", data: data(eml)))
        XCTAssertTrue(md.hasPrefix("# Äpfel\n"))
        XCTAssertTrue(md.contains("**From:** a@x.org"))
        XCTAssertTrue(md.contains("Café ok"))
        XCTAssertFalse(md.contains("html"))
    }

    func testMBOXSplit() throws {
        let mbox = "From a@x Mon Jan 1\nSubject: One\n\nbody\n>From quoted\nFrom b@x Mon Jan 2\nSubject: Two\n\nbody2\n"
        XCTAssertEqual(MBOXFormat.split(mbox).count, 2)
        let md = try XCTUnwrap(try FormatRegistry.standard.markdown(fileName: "box.mbox", data: data(mbox)))
        XCTAssertTrue(md.contains("# One") && md.contains("# Two") && md.contains("From quoted"))
    }

    func testMHTMLHTMLPart() throws {
        let mht = "From: x\nContent-Type: multipart/related; boundary=\"Z\"\n\n--Z\nContent-Type: text/html; charset=utf-8\n\n<h2>Head</h2><p>Body</p>\n--Z--\n"
        let md = try FormatRegistry.standard.markdown(fileName: "p.mhtml", data: data(mht))
        XCTAssertEqual(md, "## Head\n\nBody\n")
    }

    // MARK: registry, tools

    func testRegistryLookupAndSniff() {
        let r = FormatRegistry.standard
        XCTAssertEqual(r.format(forExtension: ".JSON")?.id, "json")
        XCTAssertEqual(r.format(forExtension: "jsonl")?.id, "ndjson")
        XCTAssertNil(r.format(forExtension: "unknownext"))
        XCTAssertEqual(r.detect(fileName: "noext", data: data("WEBVTT\n"))?.id, "vtt")
        XCTAssertTrue(r.importableExtensions.isSuperset(of: ["opml", "ipynb", "eml", "srt", "bib"]))
        XCTAssertEqual(Set(r.formats.map { $0.id }).count, r.formats.count)
    }

    func testMarkdownTable() {
        let md = FormatMarkdown.renderTable(TableModel(header: ["a", "b"], rows: [["1", "x|y"]]))
        XCTAssertEqual(md, "| a | b |\n| --- | --- |\n| 1 | x\\|y |\n")
    }

    func testMissingToolGivesHint() {
        XCTAssertThrowsError(try ExternalTool.run("definitely-not-a-tool-xyz", arguments: [])) { error in
            guard case FormatError.toolMissing(_, let hint) = error else { return XCTFail() }
            XCTAssertFalse(hint.isEmpty)
        }
    }

    func testShellZipRoundTrip() throws {
        try XCTSkipIf(ExternalTool.find("zip") == nil || ExternalTool.find("unzip") == nil, "zip/unzip not installed")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fk-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: url) }
        try ShellZipArchive.write(entries: [("mimetype", data("x")), ("dir/a.txt", data("hello"))], to: url)
        let zip = ShellZipArchive(url: url)
        XCTAssertEqual(try zip.entryNames(), ["mimetype", "dir/a.txt"])
        XCTAssertEqual(try zip.read("dir/a.txt"), data("hello"))
    }
}
