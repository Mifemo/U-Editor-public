import XCTest
@testable import UEditorKit

final class ProjectSearchTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)")
        let manager = FileManager.default
        try manager.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try manager.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try "let total = price * 2\n// TODO: rename total\n".write(to: root.appendingPathComponent("src/a.swift"), atomically: true, encoding: .utf8)
        try "# Notes\nTotal: 12\n<!-- FIXME check -->\n".write(to: root.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        try "total".write(to: root.appendingPathComponent("node_modules/skip.js"), atomically: true, encoding: .utf8)
        try Data([0, 1, 2, 116, 111, 116, 97, 108]).write(to: root.appendingPathComponent("binary.bin"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func search(_ query: String, _ options: ProjectSearchOptions = ProjectSearchOptions()) -> [ProjectSearchMatch] {
        ProjectSearch.search(query, in: root.path, options: options, excluded: ["node_modules"], showHidden: false)
    }

    func testFindsCaseInsensitiveSkippingExcludedAndBinary() {
        let matches = search("total")
        XCTAssertEqual(matches.map { ($0.path as NSString).lastPathComponent }, ["notes.md", "a.swift", "a.swift"])
        XCTAssertEqual(matches.first?.line, 1)
        XCTAssertEqual(matches.first?.range, NSRange(location: 0, length: 5))
    }

    func testOptions() {
        var options = ProjectSearchOptions()
        options.caseSensitive = true
        XCTAssertEqual(search("Total", options).count, 1)
        options = ProjectSearchOptions()
        options.include = "*.swift"
        XCTAssertEqual(search("total", options).count, 2)
        options = ProjectSearchOptions()
        options.regex = true
        XCTAssertEqual(search("price \\* \\d", options).count, 1)
        options = ProjectSearchOptions()
        options.wholeWord = true
        XCTAssertEqual(search("tota", options).count, 0)
    }

    func testReplaceAllLiteral() throws {
        let result = ProjectSearch.replaceAll("price * 2", with: "$1 cost", in: root.path, options: ProjectSearchOptions(),
                                              excluded: ["node_modules"], showHidden: false)
        XCTAssertEqual(result.count, 1)
        let text = try String(contentsOf: root.appendingPathComponent("src/a.swift"), encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("let total = $1 cost\n"))
    }

    func testReplaceSkipsDirtyFiles() {
        let skipped = root.appendingPathComponent("notes.md").path
        let result = ProjectSearch.replaceAll("total", with: "sum", in: root.path, options: ProjectSearchOptions(),
                                              excluded: ["node_modules"], showHidden: false, skipping: [skipped])
        XCTAssertEqual(result.files.map { ($0 as NSString).lastPathComponent }, ["a.swift"])
        XCTAssertEqual(result.count, 2)
    }

    func testTodos() {
        let items = ProjectSearch.todos(in: root.path, excluded: ["node_modules"], showHidden: false)
        XCTAssertEqual(items.map(\.kind), ["FIXME", "TODO"])
        XCTAssertEqual(items.map(\.text), ["check", "rename total"])
        XCTAssertEqual(items.last?.line, 1)
    }

    func testGlob() {
        XCTAssertTrue(ProjectSearch.matches("Main.SWIFT", glob: "*.swift"))
        XCTAssertTrue(ProjectSearch.matches("test_a.py", glob: "test_?.py"))
        XCTAssertFalse(ProjectSearch.matches("a.swift.bak", glob: "*.swift"))
    }

    func testReplaceWorksPerLineAndSkipsEmptyMatches() throws {
        let anchored = try XCTUnwrap(ProjectSearch.makeRegex("^- ", options: ProjectSearchOptions(regex: true)))
        let lines = ProjectSearch.replaceMatches(in: "- a\n- b\nc - d", regex: anchored, template: "* ")
        XCTAssertEqual(lines.text, "* a\n* b\nc - d")
        XCTAssertEqual(lines.count, 2)

        let starred = try XCTUnwrap(ProjectSearch.makeRegex("x*", options: ProjectSearchOptions(regex: true)))
        let empty = ProjectSearch.replaceMatches(in: "abxxc", regex: starred, template: "Y")
        XCTAssertEqual(empty.text, "abYc")
        XCTAssertEqual(empty.count, 1)
    }

    func testReplaceKeepsLatin1Encoding() throws {
        let url = root.appendingPathComponent("latin.txt")
        try XCTUnwrap("café total".data(using: .isoLatin1)).write(to: url)
        _ = ProjectSearch.replaceAll("total", with: "sum", in: root.path, options: ProjectSearchOptions(include: "*.txt"),
                                     excluded: [], showHidden: false)
        let data = try Data(contentsOf: url)
        XCTAssertEqual(String(data: data, encoding: .isoLatin1), "café sum")
        XCTAssertNil(String(data: data, encoding: .utf8))
    }
}

final class GitBlameTests: XCTestCase {
    func testPorcelainSummary() {
        let now = Date(timeIntervalSince1970: 1_000_000 + 3 * 86_400)
        let output = """
        3f2a9c1e0b7d6a5f4e3d2c1b0a9f8e7d6c5b4a39 12 12 1
        author Ada Lovelace
        author-mail <ada@example.com>
        author-time 1000000
        summary Fix the parser
        filename Sources/a.swift
        \tlet x = 1
        """
        XCTAssertEqual(GitBlame.summary(fromPorcelain: output, now: now), "Ada Lovelace, 3 days ago · Fix the parser")
        XCTAssertEqual(GitBlame.summary(fromPorcelain: "0000000000000000000000000000000000000000 1 1 1\nauthor Not Committed Yet\n"),
                       "Not committed yet")
        XCTAssertNil(GitBlame.summary(fromPorcelain: ""))
    }

    func testPorcelainDetails() {
        let output = "3f2a9c1e0b7d6a5f4e3d2c1b0a9f8e7d6c5b4a39 12 12 1\nauthor Ada Lovelace\nauthor-mail <ada@example.com>\n"
            + "author-time 1000000\nsummary Fix the parser\nfilename a.swift\n\tlet x = 1\n"
        let details = GitBlame.details(fromPorcelain: output)
        XCTAssertEqual(details?.author, "Ada Lovelace")
        XCTAssertEqual(details?.email, "ada@example.com")
        XCTAssertEqual(details?.subject, "Fix the parser")
        XCTAssertEqual(details?.shortSha, "3f2a9c1e")
        XCTAssertNil(GitBlame.details(fromPorcelain: "0000000000000000000000000000000000000000 1 1 1\n"))
        XCTAssertEqual(GitBlame.body(fromMessage: "Subject\n\nWhy it changed.\n"), "Why it changed.")
        XCTAssertEqual(GitBlame.body(fromMessage: "Only subject\n"), "")
    }

    func testRelativeDates() {
        let now = Date(timeIntervalSince1970: 100_000_000)
        XCTAssertEqual(GitBlame.relativeDate(now.addingTimeInterval(-30), now: now), "just now")
        XCTAssertEqual(GitBlame.relativeDate(now.addingTimeInterval(-7200), now: now), "2 hours ago")
        XCTAssertEqual(GitBlame.relativeDate(now.addingTimeInterval(-86_400), now: now), "yesterday")
        XCTAssertEqual(GitBlame.relativeDate(now.addingTimeInterval(-86_400 * 400), now: now), "1 year ago")
    }
}

final class RunPlanTests: XCTestCase {
    func testSingleFilePlans() {
        let python = RunPlan.filePlan(for: "/tmp/demo dir/it's.py")
        XCTAssertEqual(python?.command, "/bin/zsh")
        XCTAssertEqual(python?.arguments, ["-lc", "python3 'it'\\''s.py'"])
        XCTAssertEqual(python?.workingDirectory, "/tmp/demo dir")
        XCTAssertTrue(RunPlan.filePlan(for: "/tmp/a.c")?.arguments.last?.hasPrefix("cc -std=c17") ?? false)
        XCTAssertNil(RunPlan.filePlan(for: "/tmp/readme.md"))
    }

    func testCustomCommandsWin() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("run-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "{\"scripts\": {\"dev\": \"vite\", \"build\": \"vite build\"}}".write(
            to: folder.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(RunPlan.buildPlan(workingDirectory: folder.path, activeFile: nil)?.summary, "npm run build")
        XCTAssertEqual(RunPlan.runPlan(workingDirectory: folder.path, activeFile: nil)?.summary, "npm run dev")
        XCTAssertEqual(RunPlan.runPlan(workingDirectory: folder.path, activeFile: nil, custom: "make demo")?.summary, "make demo")
    }

    func testRunConfigurationStore() {
        let defaults = UserDefaults(suiteName: "RunPlanTests")!
        defaults.removePersistentDomain(forName: "RunPlanTests")
        RunConfigurationStore.save(build: " make ", run: "", for: "/p", defaults: defaults)
        XCTAssertEqual(RunConfigurationStore.commands(for: "/p", defaults: defaults).build, "make")
        RunConfigurationStore.save(build: "", run: "", for: "/p", defaults: defaults)
        XCTAssertEqual(RunConfigurationStore.commands(for: "/p", defaults: defaults).build, "")
        defaults.removePersistentDomain(forName: "RunPlanTests")
    }
}
