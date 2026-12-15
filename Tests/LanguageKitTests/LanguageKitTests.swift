import XCTest
import LanguageKit

final class LanguagePackTests: XCTestCase {
    private func decodedEmbedded() throws -> [LanguagePack] {
        try EmbeddedPacks.all.map { try LanguagePack.decode(json: $0) }
    }

    func testEveryEmbeddedPackDecodes() throws {
        XCTAssertFalse(EmbeddedPacks.all.isEmpty)
        let packs = try decodedEmbedded()
        XCTAssertEqual(packs.count, EmbeddedPacks.all.count)
        for pack in packs {
            XCTAssertFalse(pack.id.isEmpty)
            XCTAssertFalse(pack.name.isEmpty)
            XCTAssertEqual(pack.id, pack.id.lowercased(), "ids are lowercase: \(pack.id)")
        }
    }

    func testIdsAliasesAndExtensionsAreUnique() throws {
        let packs = try decodedEmbedded()
        var ids = Set<String>()
        var aliases = [String: String]()
        var extensions = [String: String]()
        for pack in packs {
            XCTAssertTrue(ids.insert(pack.id).inserted, "duplicate id \(pack.id)")
            for alias in Set(pack.aliases.map { $0.lowercased() }) {
                XCTAssertNil(aliases[alias], "alias \(alias) of \(pack.id) also used by \(aliases[alias] ?? "")")
                aliases[alias] = pack.id
            }
            for ext in Set(pack.extensions.map { $0.lowercased() }) {
                XCTAssertNil(extensions[ext], "extension \(ext) of \(pack.id) also used by \(extensions[ext] ?? "")")
                extensions[ext] = pack.id
            }
        }
        for alias in aliases.keys {
            XCTAssertFalse(ids.contains(alias) && aliases[alias] != alias, "alias \(alias) clashes with a pack id")
        }
    }

    func testEveryLintMatcherCompiles() throws {
        for pack in try decodedEmbedded() {
            guard let matcher = pack.lint?.matcher else { continue }
            XCTAssertNoThrow(try ProblemMatcher(pattern: matcher), "lint matcher of \(pack.id)")
            XCTAssertNotNil(ProblemMatcher(lint: pack.lint), "lint matcher of \(pack.id)")
        }
    }

    func testToolsHaveCommandsAndInstallHints() throws {
        for pack in try decodedEmbedded() {
            if let lsp = pack.lsp {
                XCTAssertFalse(lsp.cmd.isEmpty, pack.id)
                XCTAssertNotNil(lsp.install?.mac, "\(pack.id) lsp needs a mac install hint")
                XCTAssertNotNil(lsp.install?.linux, "\(pack.id) lsp needs a linux install hint")
            }
            if let format = pack.format { XCTAssertFalse(format.cmd.isEmpty, pack.id) }
            if let dap = pack.dap { XCTAssertFalse(dap.cmd.isEmpty, pack.id) }
        }
    }

    func testSeedPacksCoverPlanLanguages() {
        let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)
        for id in ["swift", "python", "javascript", "typescript", "html", "css", "r", "markdown"] {
            XCTAssertNotNil(store.pack(id: id), id)
        }
        // The CSS bug: the CSS pack must not point at the TypeScript server.
        XCTAssertEqual(store.pack(id: "css")?.lsp?.cmd, "vscode-css-language-server")
        XCTAssertEqual(store.pack(id: "html")?.lsp?.cmd, "vscode-html-language-server")
    }

    func testDecodingIsTolerant() throws {
        let json = """
        {"id":"x","name":"X","extensions":["x"],"future":{"a":1},
         "lsp":{"cmd":"x-ls","args":"not-a-list","initOptions":{"a":[1,true,null,"s"]}},
         "comment":{"line":5},"run":["bad"]}
        """
        let pack = try LanguagePack.decode(json: json)
        XCTAssertEqual(pack.lsp?.cmd, "x-ls")
        XCTAssertEqual(pack.lsp?.args, [])
        XCTAssertNil(pack.comment?.line)
        XCTAssertNil(pack.run)
        XCTAssertEqual(pack.lsp?.initOptions?.jsonString, "{\"a\":[1,true,null,\"s\"]}")
        XCTAssertThrowsError(try LanguagePack.decode(json: "{\"id\":\"x\",\"name\":\"X\"}"))
    }
}

final class TaskVariablesTests: XCTestCase {
    private let variables = TaskVariables(file: "/Users/me/proj/src/main.swift", workspace: "/Users/me/proj",
                                          word: "print", selection: "a b")

    func testExpandsAllVariables() {
        XCTAssertEqual(variables.expand("${file}"), "/Users/me/proj/src/main.swift")
        XCTAssertEqual(variables.expand("${fileDir}"), "/Users/me/proj/src")
        XCTAssertEqual(variables.expand("${fileBase}"), "main.swift")
        XCTAssertEqual(variables.expand("${fileBasenameNoExtension}"), "main")
        XCTAssertEqual(variables.expand("${workspace}"), "/Users/me/proj")
        XCTAssertEqual(variables.expand("${workspaceBase}"), "proj")
        XCTAssertEqual(variables.expand("https://x/?q=${word}&s=${selection}"), "https://x/?q=print&s=a b")
    }

    func testExpandsArguments() {
        XCTAssertEqual(variables.expand(["-o", "${fileDir}/${fileBasenameNoExtension}", "${file}"]),
                       ["-o", "/Users/me/proj/src/main", "/Users/me/proj/src/main.swift"])
    }

    func testUnknownAndUnterminatedVariablesStay() {
        XCTAssertEqual(variables.expand("${nope} ${file"), "${nope} ${file")
        XCTAssertEqual(variables.expand("no variables"), "no variables")
    }

    func testValuesAreNotExpandedTwice() {
        let tricky = TaskVariables(file: "/a.txt", selection: "${file}")
        XCTAssertEqual(tricky.expand("${selection}"), "${file}")
    }

    func testMissingValuesExpandToNothing() {
        XCTAssertEqual(TaskVariables().expand("[${file}][${workspace}][${word}]"), "[][][]")
    }

    func testShellExpansionQuotes() {
        let spaced = TaskVariables(file: "/tmp/demo dir/it's.py")
        XCTAssertEqual(spaced.expandForShell("python3 ${file}"), "python3 '/tmp/demo dir/it'\\''s.py'")
        XCTAssertEqual(spaced.expandForShell("python3 ${file}", fileRelativeToDirectory: true), "python3 'it'\\''s.py'")
        XCTAssertEqual(TaskVariables(file: "/tmp/-x.py").expandForShell("python3 ${file}", fileRelativeToDirectory: true),
                       "python3 './-x.py'")
    }
}

final class ProblemMatcherTests: XCTestCase {
    func testParsesGccStyleLines() throws {
        let matcher = try ProblemMatcher(
            pattern: "^(?<file>[^:\\n]+):(?<line>\\d+):(?<col>\\d+): (?<sev>\\w+): (?<msg>.*)$")
        let output = """
        In file included from main.c:1:
        main.c:12:5: error: use of undeclared identifier 'x'
        main.c:20:9: warning: unused variable 'y' [-Wunused-variable]
        src/util.c:3:1: note: declared here
        2 problems generated.
        """
        let problems = matcher.parse(output)
        XCTAssertEqual(problems.count, 3)
        XCTAssertEqual(problems[0], Problem(file: "main.c", line: 12, column: 5, severity: .error,
                                            message: "use of undeclared identifier 'x'"))
        XCTAssertEqual(problems[1].severity, .warning)
        XCTAssertEqual(problems[1].line, 20)
        XCTAssertEqual(problems[2].file, "src/util.c")
        XCTAssertEqual(problems[2].severity, .info)
    }

    func testOptionalGroupsMayBeMissing() throws {
        let matcher = try ProblemMatcher(pattern: "^(?<file>[^:\\n]+):(?<line>\\d+)(?::(?<col>\\d+))? (?<msg>.*)$")
        let problems = matcher.parse("README.md:4 Line too long\r\nREADME.md:9:2 Trailing space\r\n")
        XCTAssertEqual(problems.map(\.line), [4, 9])
        XCTAssertNil(problems[0].column)
        XCTAssertEqual(problems[1].column, 2)
        XCTAssertEqual(problems[0].severity, .error)
    }

    func testInvalidPatternThrows() {
        XCTAssertThrowsError(try ProblemMatcher(pattern: "([unclosed"))
        XCTAssertNil(ProblemMatcher(lint: LanguagePack.Lint(cmd: "x", matcher: "([unclosed")))
    }

    func testSeverityWords() {
        XCTAssertEqual(ProblemSeverity(tool: "Warning"), .warning)
        XCTAssertEqual(ProblemSeverity(tool: "fatal error"), .error)
        XCTAssertEqual(ProblemSeverity(tool: "note"), .info)
        XCTAssertEqual(ProblemSeverity(tool: "style"), .hint)
        XCTAssertEqual(ProblemSeverity(tool: "???"), .error)
    }
}

final class LanguagePackStoreTests: XCTestCase {
    private let store = LanguagePackStore(embeddedJSON: EmbeddedPacks.all)

    func testLookupByExtensionIsCaseInsensitive() {
        XCTAssertEqual(store.pack(forExtension: "PY")?.id, "python")
        XCTAssertEqual(store.pack(forExtension: ".swift")?.id, "swift")
        XCTAssertEqual(store.pack(forExtension: "R")?.id, "r")
        XCTAssertEqual(store.pack(forExtension: "r")?.id, "r")
        XCTAssertEqual(store.pack(forExtension: "tsx")?.id, "typescript")
        XCTAssertNil(store.pack(forExtension: "doesnotexist"))
    }

    func testLookupByIdAndAlias() {
        XCTAssertEqual(store.pack(id: "Python")?.id, "python")
        XCTAssertEqual(store.pack(alias: "ts")?.id, "typescript")
        XCTAssertEqual(store.pack(forLanguageId: "js")?.id, "javascript")
        XCTAssertEqual(store.pack(forLanguageId: "md")?.id, "markdown")
        XCTAssertEqual(store.pack(forLanguageId: "scss")?.id, "css")
        XCTAssertNil(store.pack(forLanguageId: "plaintext"))
    }

    func testLookupByFilename() {
        XCTAssertEqual(store.pack(forFilename: ".Rprofile")?.id, "r")
        XCTAssertEqual(store.pack(forFilename: "/home/me/.rprofile")?.id, "r")
        XCTAssertEqual(store.pack(forFilename: "Makefile")?.id, "makefile")
        XCTAssertNil(store.pack(forFilename: "unknown-filename"))
    }

    func testLookupByShebang() {
        XCTAssertEqual(store.pack(forShebang: "#!/usr/bin/env python3")?.id, "python")
        XCTAssertEqual(store.pack(forShebang: "#!/usr/bin/python3.12 -u")?.id, "python")
        XCTAssertEqual(store.pack(forShebang: "#!/usr/bin/env -S node --no-warnings")?.id, "javascript")
        XCTAssertEqual(store.pack(forShebang: "#! /usr/local/bin/Rscript")?.id, "r")
        XCTAssertNil(store.pack(forShebang: "#!/bin/unknown-shell"))
        XCTAssertNil(store.pack(forShebang: "python3"))
    }

    func testLookupByPath() {
        XCTAssertEqual(store.pack(forPath: "/tmp/a/b.PY")?.id, "python")
        XCTAssertEqual(store.pack(forPath: "/tmp/script", firstLine: "#!/usr/bin/env node")?.id, "javascript")
        XCTAssertNil(store.pack(forPath: "/tmp/script"))
        XCTAssertNil(store.pack(forPath: "/tmp/.hidden"))
    }

    func testUserPackOverridesEmbeddedPack() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("languagekit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let override = """
        {"id":"python","name":"Python (mine)","extensions":["py","pyx"],"run":"python3.12 ${file}"}
        """
        let added = """
        {"id":"zork","name":"Zork","extensions":["zork"],"run":"zork ${file}"}
        """
        try override.write(to: directory.appendingPathComponent("python.json"), atomically: true, encoding: .utf8)
        try added.write(to: directory.appendingPathComponent("zork.json"), atomically: true, encoding: .utf8)
        try "not json".write(to: directory.appendingPathComponent("broken.json"), atomically: true, encoding: .utf8)
        try "{}".write(to: directory.appendingPathComponent("ignored.txt"), atomically: true, encoding: .utf8)

        let merged = LanguagePackStore(embeddedJSON: EmbeddedPacks.all,
                                       userPacks: LanguagePackStore.loadUserPacks(from: directory))
        XCTAssertEqual(merged.pack(id: "python")?.name, "Python (mine)")
        XCTAssertEqual(merged.pack(id: "python")?.run, "python3.12 ${file}")
        XCTAssertNil(merged.pack(id: "python")?.lsp, "the user pack replaces the embedded one completely")
        XCTAssertEqual(merged.pack(forExtension: "pyx")?.id, "python")
        XCTAssertNil(merged.pack(forExtension: "pyi"), "extensions of the replaced pack are gone")
        XCTAssertEqual(merged.pack(forExtension: "zork")?.id, "zork")
        XCTAssertEqual(merged.packs.count, store.packs.count + 1)
        XCTAssertEqual(merged.packs.map(\.id), merged.packs.map(\.id).sorted())

        // The embedded store is untouched.
        XCTAssertEqual(store.pack(id: "python")?.name, "Python")
    }

    func testMissingUserDirectoryIsIgnored() {
        let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString)")
        XCTAssertTrue(LanguagePackStore.loadUserPacks(from: missing).isEmpty)
        XCTAssertEqual(LanguagePackStore.load(userDirectory: missing).packs.count, store.packs.count)
    }
}

final class ToolProbeTests: XCTestCase {
    func testFindsExecutableOnPathAndSkipsOthers() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("toolprobe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let tool = directory.appendingPathComponent("my-tool")
        try "#!/bin/sh\nexit 0\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        let plain = directory.appendingPathComponent("not-executable")
        try "data".write(to: plain, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plain.path)

        let probe = ToolProbe(extraDirectories: [], pathOverride: directory.path)
        XCTAssertEqual(probe.find("my-tool"), directory.path + "/my-tool")
        XCTAssertEqual(probe.find("my-tool"), directory.path + "/my-tool", "second lookup uses the cache")
        XCTAssertNil(probe.find("not-executable"))
        XCTAssertNil(probe.find("missing-tool"))
        XCTAssertEqual(probe.find(tool.path), tool.path)
        XCTAssertEqual(probe.firstInstalled(of: ["missing-tool", "my-tool"])?.name, "my-tool")

        try FileManager.default.removeItem(at: tool)
        XCTAssertNil(probe.find("my-tool"), "a removed tool is not served from the cache")
    }

    func testInstallHint() {
        let install = LanguagePack.Install(mac: "brew install x", linux: "apt install x")
        let hint = ToolProbe.installHint(tool: "x", install: install)
        XCTAssertTrue(hint.contains("x is not installed"))
        XCTAssertTrue(hint.contains("install x"))
        XCTAssertEqual(ToolProbe.installHint(tool: "y", install: nil), "y is not installed.")
    }
}

final class LanguagePackSharedExtensionTests: XCTestCase {
    private func pack(_ id: String, extensions: [String] = [], weak weakExts: [String]? = nil, hints: [String]? = nil,
                      patterns: [String]? = nil, filenames: [String] = []) -> LanguagePack {
        var pack = LanguagePack(id: id, name: id, extensions: extensions)
        pack.weakExtensions = weakExts
        pack.contentHints = hints
        pack.pathPatterns = patterns
        pack.filenames = filenames
        return pack
    }

    private var objcMatlab: LanguagePackStore {
        LanguagePackStore(packs: [
            pack("objc", extensions: ["m", "mm"], hints: ["^\\s*@(interface|implementation|import)\\b"]),
            pack("matlab", weak: ["m"], hints: ["^\\s*function\\b[^\\n]*=", "^\\s*%%"]),
        ])
    }

    func testNewFieldsDecodeAndAreTolerant() throws {
        let json = """
        {"id":"matlab","name":"MATLAB","extensions":["mat"],"weakExtensions":[".m"],
         "contentHints":["^function"],"pathPatterns":["*.mlx"]}
        """
        let decoded = try LanguagePack.decode(json: json)
        XCTAssertEqual(decoded.weakExtensions, [".m"])
        XCTAssertEqual(decoded.contentHints, ["^function"])
        XCTAssertEqual(decoded.pathPatterns, ["*.mlx"])
        let bad = try LanguagePack.decode(json: #"{"id":"x","name":"X","extensions":[],"weakExtensions":5,"pathPatterns":"no"}"#)
        XCTAssertNil(bad.weakExtensions)
        XCTAssertNil(bad.pathPatterns)
        XCTAssertNil(bad.contentHints)
    }

    func testStrongOwnerWinsWithoutContent() {
        let store = objcMatlab
        XCTAssertEqual(store.pack(forExtension: "m")?.id, "objc")
        XCTAssertEqual(store.pack(forPath: "/src/a.m")?.id, "objc")
        XCTAssertEqual(store.pack(forPath: "/src/a.m", content: nil)?.id, "objc")
        XCTAssertEqual(store.pack(forPath: "/src/a.m", content: "")?.id, "objc")
        XCTAssertEqual(store.pack(forLanguageId: "m")?.id, "objc")
    }

    func testWeakPackWinsWhenContentHintMatches() {
        let store = objcMatlab
        XCTAssertEqual(store.pack(forPath: "/src/f.m", content: "function y = f(x)\n  y = x;\nend\n")?.id, "matlab")
        XCTAssertEqual(store.pack(forPath: "/src/f.M", content: "%% Section\nx = 1;\n")?.id, "matlab")
    }

    func testStrongOwnerWinsWhenNoWeakHintMatches() {
        let store = objcMatlab
        XCTAssertEqual(store.pack(forPath: "/src/a.m", content: "#import <Foundation/Foundation.h>\n@interface A : NSObject\n@end")?.id, "objc")
        XCTAssertEqual(store.pack(forPath: "/src/a.m", content: "x = 1;\n")?.id, "objc")
    }

    func testOwnersOwnHintBeatsWeakHint() {
        let store = objcMatlab
        let both = "function y = f(x)\n@interface A\n"
        XCTAssertEqual(store.pack(forPath: "/src/a.m", content: both)?.id, "objc")
    }

    func testStrongExtensionIgnoresWeakPacksOfOtherExtensions() {
        XCTAssertEqual(objcMatlab.pack(forPath: "/src/a.mm", content: "function y = f(x)")?.id, "objc")
    }

    func testWeakPackIsUsedWhenNoStrongOwner() {
        let store = LanguagePackStore(packs: [
            pack("zeta", weak: ["dat"], hints: ["^ZETA"]),
            pack("alpha", weak: [".DAT"]),
        ])
        XCTAssertEqual(store.pack(forPath: "/a/b.dat")?.id, "alpha", "first weak pack by id")
        XCTAssertEqual(store.pack(forPath: "/a/b.dat", content: "no hint here")?.id, "alpha")
        XCTAssertEqual(store.pack(forPath: "/a/b.dat", content: "ZETA 1")?.id, "zeta")
        XCTAssertEqual(store.pack(forExtension: "dat")?.id, "alpha")
    }

    func testFirstMatchingWeakPackByIdWins() {
        let store = LanguagePackStore(packs: [
            pack("owner", extensions: ["x"]),
            pack("c-weak", weak: ["x"], hints: ["magic"]),
            pack("b-weak", weak: ["x"], hints: ["magic"]),
        ])
        XCTAssertEqual(store.pack(forPath: "f.x", content: "a magic word")?.id, "b-weak")
        XCTAssertEqual(store.pack(forPath: "f.x", content: "plain")?.id, "owner")
    }

    func testInvalidRegexIsIgnored() {
        let store = LanguagePackStore(packs: [
            pack("owner", extensions: ["x"]),
            pack("weakling", weak: ["x"], hints: ["(unclosed", "[", "good\\d"]),
            pack("onlybad", weak: ["y"], hints: ["(unclosed"]),
        ])
        XCTAssertEqual(store.pack(forPath: "f.x", content: "good1")?.id, "weakling")
        XCTAssertEqual(store.pack(forPath: "f.x", content: "(unclosed")?.id, "owner")
        XCTAssertEqual(store.pack(forPath: "f.y", content: "(unclosed")?.id, "onlybad", "no owner: weak pack still wins")
    }

    func testContentHintsMatchPerLine() {
        let store = LanguagePackStore(packs: [
            pack("owner", extensions: ["x"]),
            pack("lines", weak: ["x"], hints: ["^second$"]),
        ])
        XCTAssertEqual(store.pack(forPath: "a.x", content: "first\nsecond\nthird")?.id, "lines")
        XCTAssertEqual(store.pack(forPath: "a.x", content: "first\nsecond line\n")?.id, "owner")
    }

    func testPathPatterns() {
        let store = LanguagePackStore(packs: [
            pack("yaml", extensions: ["yml", "yaml"]),
            pack("actions", patterns: [".github/workflows/*.yml", ".github/workflows/*.yaml"]),
            pack("docker", patterns: ["*.dockerfile", "docker-compose*.yml"]),
        ])
        XCTAssertEqual(store.pack(forPath: "/repo/.github/workflows/ci.yml")?.id, "actions")
        XCTAssertEqual(store.pack(forPath: ".github/workflows/Release.YAML")?.id, "actions")
        XCTAssertEqual(store.pack(forPath: "/repo/.github/ci.yml")?.id, "yaml")
        XCTAssertEqual(store.pack(forPath: "/repo/x.github/workflows/ci.yml")?.id, "yaml", "tail must start at a component")
        XCTAssertEqual(store.pack(forPath: "/repo/api.Dockerfile")?.id, "docker")
        XCTAssertEqual(store.pack(forPath: "/repo/docker-compose.yml")?.id, "docker")
        XCTAssertEqual(store.pack(forPath: "/repo/docker-compose.override.yml")?.id, "docker")
        XCTAssertEqual(store.pack(forPath: "/repo/compose.yml")?.id, "yaml")
        XCTAssertEqual(store.pack(forPath: "/repo/a.yml", content: "x: 1")?.id, "yaml")
    }

    func testPathPatternWildcardsStayInsideComponents() {
        let store = LanguagePackStore(packs: [
            pack("single", patterns: ["config/*.conf"]),
            pack("deep", patterns: ["etc/**/*.rules"]),
            pack("one", patterns: ["file?.cfg"]),
        ])
        XCTAssertEqual(store.pack(forPath: "/a/config/app.conf")?.id, "single")
        XCTAssertNil(store.pack(forPath: "/a/config/sub/app.conf"))
        XCTAssertEqual(store.pack(forPath: "/etc/udev/rules.d/x.rules")?.id, "deep")
        XCTAssertEqual(store.pack(forPath: "/etc/x.rules")?.id, "deep")
        XCTAssertEqual(store.pack(forPath: "/a/file1.cfg")?.id, "one")
        XCTAssertNil(store.pack(forPath: "/a/file12.cfg"))
    }

    func testFilenamePrecedence() {
        let store = LanguagePackStore(packs: [
            pack("make", extensions: ["mk"], filenames: ["Makefile"]),
            pack("text", extensions: ["txt", "m"]),
            pack("pattern", weak: ["m"], hints: ["^function"], patterns: ["Makefile*", "*.mk"]),
            pack("other", extensions: ["conf"], patterns: ["*.conf"]),
        ])
        // Exact file name beats a path pattern that also matches.
        XCTAssertEqual(store.pack(forPath: "/p/Makefile", content: "function")?.id, "make")
        // A path pattern beats the extension owner and a weak content hint.
        XCTAssertEqual(store.pack(forPath: "/p/Makefile.m", content: "function f")?.id, "pattern")
        XCTAssertEqual(store.pack(forPath: "/p/a.mk")?.id, "pattern")
        XCTAssertEqual(store.pack(forPath: "/p/a.conf")?.id, "other")
        // No file name or pattern: extension rules apply.
        XCTAssertEqual(store.pack(forPath: "/p/a.m", content: "function f")?.id, "pattern")
        XCTAssertEqual(store.pack(forPath: "/p/a.m", content: "nothing")?.id, "text")
    }

    func testShebangStillWorksWithContent() {
        let store = LanguagePackStore(packs: [
            {
                var pack = LanguagePack(id: "node", name: "Node", extensions: ["js"])
                pack.shebangs = ["node"]
                return pack
            }(),
        ])
        XCTAssertEqual(store.pack(forPath: "/bin/tool", content: "#!/usr/bin/env node\nconsole.log(1)")?.id, "node")
        XCTAssertEqual(store.pack(forPath: "/bin/tool", firstLine: "#!/usr/bin/env node")?.id, "node")
        XCTAssertNil(store.pack(forPath: "/bin/tool", content: "console.log(1)"))
    }

    func testUserPackReplacingEmbeddedDropsItsWeakClaims() {
        let first = pack("matlab", weak: ["m"], hints: ["^function"])
        let replaced = pack("matlab", extensions: ["mat"])
        let store = LanguagePackStore(packs: [pack("objc", extensions: ["m"]), first, replaced])
        XCTAssertEqual(store.pack(forPath: "a.m", content: "function y = f(x)")?.id, "objc")
    }
}
