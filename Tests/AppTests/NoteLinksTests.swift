import XCTest
@testable import UEditorKit

final class NoteLinksTests: XCTestCase {
    func testWikiLinks() {
        let text = "See [[Project Plan]], [[Ideas#Later|later ideas]] and ![[image.png]]. `[[not a link]]`"
        let links = NoteLinks.wikiLinks(in: text)
        XCTAssertEqual(links.map(\.target), ["Project Plan", "Ideas"])
        XCTAssertEqual(links[1].heading, "Later")
        XCTAssertEqual(links[1].alias, "later ideas")
        XCTAssertEqual(NoteLinks.wikiLink(at: 6, in: text)?.target, "Project Plan")
        XCTAssertNil(NoteLinks.wikiLink(at: 0, in: text))
    }

    func testResolve() {
        let files = ["/n/Project Plan.md", "/n/archive/Ideas.md", "/n/Ideas.txt", "/n/img.png"]
        XCTAssertEqual(NoteLinks.resolve("project plan", in: files, relativeTo: "/n"), "/n/Project Plan.md")
        XCTAssertEqual(NoteLinks.resolve("Ideas", in: files, relativeTo: "/n"), "/n/archive/Ideas.md")
        XCTAssertEqual(NoteLinks.resolve("archive/Ideas", in: files, relativeTo: "/n"), "/n/archive/Ideas.md")
        XCTAssertNil(NoteLinks.resolve("Missing", in: files, relativeTo: "/n"))
    }

    func testTags() {
        let text = """
        ---
        title: Note
        tags: [work, Planning]
        ---
        # Heading
        Some #idea and #project/alpha, not#this, not a #1 issue, `#code` and https://x.com/#anchor
        """
        XCTAssertEqual(NoteLinks.tags(in: text), ["work", "planning", "idea", "project/alpha"])
        XCTAssertEqual(NoteLinks.frontMatterTags(in: "---\ntags:\n  - a\n  - b\nother: 1\n---\n"), ["a", "b"])
    }

    func testBacklinksAndUnlinkedMentions() {
        let texts = [
            "/n/Alpha.md": "Links to [[Beta]].\nAnother line.",
            "/n/Beta.md": "Beta is here.",
            "/n/Gamma.md": "We talked about beta today.\nAnd [[Beta|the beta note]] again.\nAlphabet soup.",
        ]
        let index = NoteLinks.index(files: Array(texts.keys).sorted(), root: "/n") { texts[$0] }
        XCTAssertEqual(index.backlinks(to: "/n/Beta.md").map(\.path), ["/n/Alpha.md", "/n/Gamma.md"])
        XCTAssertEqual(index.backlinks(to: "/n/Beta.md").last?.line, 1)
        let mentions = index.unlinkedMentions(of: "/n/Beta.md")
        XCTAssertEqual(mentions.map(\.path), ["/n/Gamma.md"])
        XCTAssertEqual(mentions.first?.line, 0)
        XCTAssertTrue(index.unlinkedMentions(of: "/n/Alpha.md").isEmpty) // "Alphabet" is not a word match
    }
}
