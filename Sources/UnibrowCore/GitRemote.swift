public import Foundation

/// Tells where a repository is hosted from its own config file, without
/// spawning `git`: the URL of `origin` (else of the first remote) in
/// `<root>/.git/config`. Handles worktrees, where `.git` is a file that points
/// at the real git directory. Reads at most three small files.
public enum GitRemote {
    /// Largest config read; a larger one is not looked at.
    static let maxConfigBytes = 256 * 1024

    /// Whether the repository at `root` (the folder that contains `.git`) has
    /// its `origin` on GitHub.
    public static func isOnGitHub(repositoryRoot root: String, fileManager: FileManager = .default) -> Bool {
        guard root.hasPrefix("/"),
              let directory = gitDirectory(of: URL(filePath: root, directoryHint: .isDirectory), fileManager),
              let config = text(directory.appending(path: "config"), limit: maxConfigBytes),
              let url = remoteURL(inConfig: config)
        else { return false }
        return isGitHub(remoteURL: url)
    }

    /// GitHub in any of git's URL forms (`git@github.com:o/r.git`,
    /// `https://github.com/o/r`, `ssh://git@github.com/o/r`), including an SSH
    /// host alias of it (`git@github.com-work:o/r.git`).
    public static func isGitHub(remoteURL raw: String) -> Bool {
        let url = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !url.isEmpty, url.utf8.count <= 2048 else { return false }
        var rest = Substring(url)
        if let scheme = rest.range(of: "://") {
            rest = rest[scheme.upperBound...].prefix { $0 != "/" }
        } else if rest.contains(":"), !rest.hasPrefix("/"), !rest.hasPrefix(".") {
            // scp-like `user@host:path`.
            rest = rest.prefix { $0 != ":" }
        } else {
            return false
        }
        if let at = rest.lastIndex(of: "@") { rest = rest[rest.index(after: at)...] }
        let host = rest.prefix { $0 != ":" }
        return host == "github.com" || host.hasSuffix(".github.com") || host.hasPrefix("github.com-")
    }

    /// The URL of `origin`, else of the first remote that has one.
    static func remoteURL(inConfig config: String) -> String? {
        var remote: String?
        var first: String?
        for line in config.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                remote = nil
                guard trimmed.hasPrefix("[remote \""), let close = trimmed.range(of: "\"]") else { continue }
                remote = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 9)..<close.lowerBound])
            } else if let name = remote, trimmed.hasPrefix("url"), let equals = trimmed.firstIndex(of: "=") {
                guard trimmed[..<equals].trimmingCharacters(in: .whitespaces) == "url" else { continue }
                let url = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                if name == "origin" { return url }
                if first == nil { first = url }
            }
        }
        return first
    }

    /// The directory holding `config`: `.git` itself, or, when `.git` is a
    /// file (`gitdir: <path>`), that directory's common directory.
    private static func gitDirectory(of root: URL, _ fileManager: FileManager) -> URL? {
        let dotGit = root.appending(path: ".git")
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: dotGit.path, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue { return dotGit }
        guard let pointer = text(dotGit, limit: 4096)?.trimmingCharacters(in: .whitespacesAndNewlines),
              pointer.hasPrefix("gitdir:")
        else { return nil }
        let target = pointer.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        let linked = URL(fileURLWithPath: target, relativeTo: root).standardizedFileURL
        guard let common = text(linked.appending(path: "commondir"), limit: 4096)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !common.isEmpty
        else { return linked }
        return URL(fileURLWithPath: common, relativeTo: linked).standardizedFileURL
    }

    private static func text(_ url: URL, limit: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
