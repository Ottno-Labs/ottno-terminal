import Foundation

/// Finds the current git branch without running git, so it is cheap and cannot execute hooks.
public enum GitBranchResolver {
    public static func branch(forDirectory directory: String) -> String? {
        var url = URL(fileURLWithPath: directory, isDirectory: true).standardizedFileURL
        for _ in 0..<64 {
            if let gitDirectory = gitDirectory(at: url) {
                return readHead(in: gitDirectory)
            }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { return nil }
            url = parent
        }
        return nil
    }

    private static func gitDirectory(at directory: URL) -> URL? {
        let dotGit = directory.appendingPathComponent(".git")
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDirectory)
        else { return nil }
        if isDirectory.boolValue { return dotGit }
        // Worktrees and submodules store a pointer file: "gitdir: <path>".
        guard let text = readSmallFile(dotGit), text.hasPrefix("gitdir:") else { return nil }
        let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        return path.hasPrefix("/")
            ? URL(fileURLWithPath: path, isDirectory: true)
            : URL(fileURLWithPath: path, isDirectory: true, relativeTo: directory)
                .standardizedFileURL
    }

    private static func readHead(in gitDirectory: URL) -> String? {
        guard
            let head = readSmallFile(gitDirectory.appendingPathComponent("HEAD"))?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !head.isEmpty
        else { return nil }
        let prefix = "ref: refs/heads/"
        if head.hasPrefix(prefix) {
            return UntrustedText.sanitize(String(head.dropFirst(prefix.count)), limit: 80)
        }
        if head.hasPrefix("ref: ") { return nil }
        return String(head.prefix(7))
    }

    private static func readSmallFile(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 4096) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
