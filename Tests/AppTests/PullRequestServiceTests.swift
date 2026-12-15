import XCTest
@testable import UEditorKit

/// Remote URL parsing and the git commands behind Git › Pull Requests.
final class PullRequestServiceTests: XCTestCase {
    func testParsesGitHubRemotes() {
        for url in ["https://github.com/Mifemo/U-Editor.git", "https://github.com/Mifemo/U-Editor",
                    "git@github.com:Mifemo/U-Editor.git", "ssh://git@github.com/Mifemo/U-Editor.git",
                    "https://token@github.com/Mifemo/U-Editor/", "ssh://git@ssh.github.com:443/Mifemo/U-Editor.git"] {
            let repository = RemoteRepository.parse(url, gitLabHost: "")
            XCTAssertEqual(repository?.kind, .gitHub, url)
            XCTAssertEqual(repository?.namespace, "Mifemo", url)
            XCTAssertEqual(repository?.name, "U-Editor", url)
            XCTAssertEqual(repository?.host, "github.com", url)
        }
        XCTAssertNil(RemoteRepository.parse("https://github.com/only-owner", gitLabHost: ""))
        XCTAssertNil(RemoteRepository.parse("https://github.com/a/b/c", gitLabHost: ""))
    }

    func testParsesGitLabRemotesWithSubgroups() {
        let repository = RemoteRepository.parse("git@gitlab.com:group/sub/project.git", gitLabHost: "")
        XCTAssertEqual(repository?.kind, .gitLab)
        XCTAssertEqual(repository?.path, "group/sub/project")
        XCTAssertEqual(repository?.name, "project")
        XCTAssertEqual(repository?.gitLabAPIBase, "https://gitlab.com/api/v4")

        let selfHosted = RemoteRepository.parse("https://code.example.org/team/app.git", gitLabHost: "code.example.org")
        XCTAssertEqual(selfHosted?.kind, .gitLab)
        XCTAssertEqual(selfHosted?.gitLabAPIBase, "https://code.example.org/api/v4")
        XCTAssertNil(RemoteRepository.parse("https://code.example.org/team/app.git", gitLabHost: ""))
    }

    func testRejectsLocalAndUnknownRemotes() {
        XCTAssertNil(RemoteRepository.parse("/Users/me/repos/app.git", gitLabHost: ""))
        XCTAssertNil(RemoteRepository.parse("", gitLabHost: ""))
        XCTAssertNil(RemoteRepository.parse("https://bitbucket.org/team/app.git", gitLabHost: ""))
    }

    func testCheckoutFetchesTheRequestHead() {
        let request = PullRequestSummary(number: 12, title: "t", body: "", author: "a", state: .open,
                                         sourceBranch: "feature", targetBranch: "main", createdAt: nil, updatedAt: nil, url: nil)
        XCTAssertEqual(PullRequestService.fetchArguments(for: request, kind: .gitHub),
                       ["fetch", "origin", "+pull/12/head:pr/12"])
        XCTAssertEqual(PullRequestService.fetchArguments(for: request, kind: .gitLab, remote: "upstream"),
                       ["fetch", "upstream", "+merge-requests/12/head:mr/12"])
    }

    func testParsesAPIDates() {
        XCTAssertNotNil(PullRequestService.parseDate("2026-10-09T23:29:42Z"))
        XCTAssertNotNil(PullRequestService.parseDate("2026-10-09T23:29:42.123Z"))
        XCTAssertNil(PullRequestService.parseDate("yesterday"))
    }
}

/// `git status --porcelain=v1 -z` parsing behind the Git panel's file lists.
final class GitStatusParsingTests: XCTestCase {
    func testStagedUnstagedUntrackedRenamedAndConflicted() {
        let output = ["M  staged.swift", " M changed.swift", "MM both.swift", "?? new file.txt",
                      "R  new name.md", "old name.md", "UU conflict.c", "A  added.txt", "!! ignored.log", "D  gone.txt"]
            .joined(separator: "\0") + "\0"
        let result = ProcessGitBackend.parsePorcelainStatus(output)
        XCTAssertEqual(result.staged.map(\.path), ["staged.swift", "both.swift", "new name.md", "added.txt", "gone.txt"])
        XCTAssertEqual(result.staged.map(\.status), [.modified, .modified, .renamed, .added, .deleted])
        XCTAssertEqual(result.unstaged.map(\.path), ["changed.swift", "both.swift", "new file.txt", "conflict.c"])
        XCTAssertEqual(result.unstaged.map(\.status), [.modified, .modified, .untracked, .unmerged])
    }

    func testEmptyOutput() {
        XCTAssertTrue(ProcessGitBackend.parsePorcelainStatus("").staged.isEmpty)
    }
}
