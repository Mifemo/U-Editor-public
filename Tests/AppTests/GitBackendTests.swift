import XCTest
@testable import UEditorKit

/// Runs the real `git` binary in a temporary repository.
final class GitBackendTests: XCTestCase {
    private var directory: URL!
    private let git = ProcessGitBackend()

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/git"), "git is not installed")
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("git-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try await git.initializeRepository(at: directory.path)
        for (key, value) in [("user.email", "t@example.com"), ("user.name", "Test")] {
            _ = try await git.runGitCommand(args: ["config", key, value], workingDirectory: directory.path)
        }
    }

    override func tearDown() async throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
        try await super.tearDown()
    }

    private func write(_ name: String, _ text: String) throws {
        try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testPorcelainLeadingSpaceIsPreserved() async throws {
        try write("a.txt", "one\n")
        try await git.stageFile(repositoryPath: directory.path, filePath: "a.txt")
        _ = try await git.commit(repositoryPath: directory.path, message: "init")
        try write("a.txt", "two\n")          // " M a.txt": modified, not staged
        try write("b.txt", "new\n")          // "?? b.txt"
        let status = try await git.getRepositoryStatus(repositoryPath: directory.path)
        XCTAssertEqual(status.unstagedChanges, 1)
        XCTAssertEqual(status.untrackedFiles, 1)
        XCTAssertEqual(status.stagedChanges, 0)
    }

    func testLargeDiffDoesNotDeadlock() async throws {
        try write("big.txt", "x\n")
        try await git.stageFile(repositoryPath: directory.path, filePath: "big.txt")
        _ = try await git.commit(repositoryPath: directory.path, message: "init")
        try write("big.txt", String(repeating: "a line of text that fills the pipe\n", count: 60_000)) // about 2 MB of diff
        let (output, _) = try await git.runGitCommand(args: ["diff"], workingDirectory: directory.path)
        XCTAssertGreaterThan(output.count, 1_000_000)
    }

    func testIsRepositoryInSubfolderAndOutside() async throws {
        let sub = directory.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let inside = try await git.isRepository(at: sub.path)
        XCTAssertTrue(inside)
        let outside = try await git.isRepository(at: FileManager.default.temporaryDirectory.path)
        XCTAssertFalse(outside)
    }

    func testOptionLikeNamesAreRejected() async throws {
        do {
            try await git.switchBranch(repositoryPath: directory.path, branchName: "--detach")
            XCTFail("expected invalidRefName")
        } catch let error as GitError {
            XCTAssertEqual(error, .invalidRefName(name: "--detach"))
        }
        do {
            try await git.addRemote(repositoryPath: directory.path, name: "origin", url: "--upload-pack=evil")
            XCTFail("expected invalidURL")
        } catch let error as GitError {
            XCTAssertEqual(error, .invalidURL)
        }
    }

    func testResolveConflictBothKeepsBothSides() async throws {
        try write("f.txt", "base\n")
        try await git.stageFile(repositoryPath: directory.path, filePath: "f.txt")
        _ = try await git.commit(repositoryPath: directory.path, message: "base")
        let main = try await git.getCurrentBranch(repositoryPath: directory.path)
        try await git.createBranch(repositoryPath: directory.path, branchName: "topic", fromBranch: nil)
        try write("f.txt", "main side\n")
        try await git.stageFile(repositoryPath: directory.path, filePath: "f.txt")
        _ = try await git.commit(repositoryPath: directory.path, message: "main change")
        try await git.switchBranch(repositoryPath: directory.path, branchName: "topic")
        try write("f.txt", "topic side\n")
        try await git.stageFile(repositoryPath: directory.path, filePath: "f.txt")
        _ = try await git.commit(repositoryPath: directory.path, message: "topic change")
        try await git.switchBranch(repositoryPath: directory.path, branchName: main)
        do { try await git.merge(repositoryPath: directory.path, branchName: "topic") } catch { /* conflict expected */ }

        try await git.resolveConflict(repositoryPath: directory.path, filePath: "f.txt", side: .both)
        let merged = try String(contentsOf: directory.appendingPathComponent("f.txt"), encoding: .utf8)
        XCTAssertTrue(merged.contains("main side"))
        XCTAssertTrue(merged.contains("topic side"))
        XCTAssertFalse(merged.contains("<<<<<<<"))
    }
}
