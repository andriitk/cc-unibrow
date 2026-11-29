import Foundation
import Testing
@testable import UnibrowCore

@Suite struct GitRemoteTests {
    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test func gitHubIsRecognisedInEveryURLFormAndNothingElseIs() {
        for url in [
            "git@github.com:andriitk/cc-unibrow.git", "https://github.com/andriitk/cc-unibrow",
            "ssh://git@github.com/o/r.git", "git@github.com-work:org/repo.git", "https://user@GitHub.com/o/r.git",
            "ssh://git@ssh.github.com:443/o/r.git",
        ] {
            #expect(GitRemote.isGitHub(remoteURL: url), "\(url)")
        }
        for url in [
            "git@gitlab.com:o/r.git", "https://bitbucket.org/o/r", "https://github.com.evil.example/o/r",
            "https://example.com/github.com/r", "/srv/git/github.com/r.git", "../github.com", "",
            "git@notgithub.com:o/r.git",
        ] {
            #expect(!GitRemote.isGitHub(remoteURL: url), "\(url)")
        }
    }

    @Test func originWinsOverOtherRemotes() {
        let config = """
            [remote "backup"]
            \turl = git@gitlab.com:o/r.git
            [remote "origin"]
            \turl = git@github.com:o/r.git
            [branch "main"]
            \tremote = origin
            """
        #expect(GitRemote.remoteURL(inConfig: config) == "git@github.com:o/r.git")
        #expect(GitRemote.remoteURL(inConfig: "[core]\n url = nope") == nil)
    }

    @Test func aRepositoryAWorktreeAndAPlainFolderAreToldApart() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "gitremote-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = root.appending(path: "repo")
        try write("[remote \"origin\"]\n\turl = https://github.com/o/r.git\n", to: repo.appending(path: ".git/config"))
        #expect(GitRemote.isOnGitHub(repositoryRoot: repo.path))

        let tree = root.appending(path: "tree")
        let linked = repo.appending(path: ".git/worktrees/tree")
        try write("gitdir: \(linked.path)\n", to: tree.appending(path: ".git"))
        try write("../..\n", to: linked.appending(path: "commondir"))
        #expect(GitRemote.isOnGitHub(repositoryRoot: tree.path))

        let other = root.appending(path: "other")
        try write("[remote \"origin\"]\n\turl = git@gitlab.com:o/r.git\n", to: other.appending(path: ".git/config"))
        #expect(!GitRemote.isOnGitHub(repositoryRoot: other.path))

        let plain = root.appending(path: "plain")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        #expect(!GitRemote.isOnGitHub(repositoryRoot: plain.path))
    }
}
