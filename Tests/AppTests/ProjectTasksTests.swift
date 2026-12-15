import XCTest
@testable import UEditorKit

final class ProjectTasksTests: XCTestCase {
    func testUEditorTasksFile() {
        let tasks = ProjectTasks.ueditorTasks(from: Data(ProjectTasks.template.utf8))
        XCTAssertEqual(tasks.map(\.name), ["Build", "Test", "Serve docs"])
        XCTAssertEqual(tasks[2].cwd, "docs")
        XCTAssertEqual(tasks[1].command, "make test")
    }

    func testVSCodeTasksWithComments() {
        let json = """
        {
          // Build tasks
          "version": "2.0.0",
          "tasks": [
            { "label": "build", "type": "shell", "command": "swift", "args": ["build", "-c", "release"], },
            /* no command: skipped */
            { "label": "group only" },
            { "label": "docs", "command": "make", "options": { "cwd": "${workspaceFolder}/docs" } }
          ]
        }
        """
        let tasks = ProjectTasks.vscodeTasks(from: Data(json.utf8))
        XCTAssertEqual(tasks.map(\.name), ["build", "docs"])
        XCTAssertEqual(tasks[0].command, "swift build -c release")
        XCTAssertEqual(tasks[1].cwd, "docs")
    }

    func testNpmScriptsAndMakeTargets() {
        let npm = ProjectTasks.npmTasks(from: Data(#"{"scripts":{"test":"jest","build":"tsc"}}"#.utf8))
        XCTAssertEqual(npm.map(\.command), ["npm run build", "npm run test"])
        let make = ProjectTasks.makeTasks(from: """
        CC = clang
        .PHONY: all test
        all: build
        build test: deps
        \tcc main.c
        %.o: %.c
        lint:
        """)
        XCTAssertEqual(make.map(\.name), ["all", "build", "test", "lint"])
    }

    func testStrippingCommentsKeepsStrings() throws {
        let data = ProjectTasks.strippingComments(Data(#"{"url": "http://x//y", /* c */ "a": [1,2,], }"#.utf8))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(object?["url"] as? String, "http://x//y")
        XCTAssertEqual(object?["a"] as? [Int], [1, 2])
    }
}
