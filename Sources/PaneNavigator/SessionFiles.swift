import Darwin
import Foundation

/// Bounded, read-only file access for the session readers. A file is opened only when it is a
/// regular file, never through a symbolic link, and a folder is used only when it is a real
/// folder.
enum SessionFiles {
    /// At most `limit` bytes from the start of the file.
    static func readHead(_ url: URL, limit: Int) -> Data? {
        guard let handle = openRegularFile(url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }

    /// At most the last `limit` bytes of the file. A tail that starts mid-file begins with a
    /// partial line, which `jsonObjects(in:dropFirstPartialLine:containing:)` drops, so a tail
    /// that covers the whole file gets an empty first line in its place.
    static func readTail(_ url: URL, limit: Int) -> Data? {
        guard let handle = openRegularFile(url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        guard (try? handle.seek(toOffset: start)) != nil,
            let data = try? handle.read(upToCount: limit)
        else { return nil }
        return start == 0 ? Data("\n".utf8) + data : data
    }

    /// The whole file, when it is no larger than `limit` bytes.
    static func readWhole(_ url: URL, limit: Int) -> Data? {
        guard let handle = openRegularFile(url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1), data.count <= limit else {
            return nil
        }
        return data
    }

    static func isRegularFile(_ url: URL) -> Bool {
        guard
            let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .isSymbolicLinkKey,
            ])
        else { return false }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    static func isDirectory(_ url: URL) -> Bool {
        guard
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        else { return false }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    /// At most `limit` names in a real folder.
    static func names(in directory: URL, limit: Int) -> [String] {
        guard isDirectory(directory),
            let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        return Array(names.prefix(limit))
    }

    /// The path of a folder with its symbolic links resolved, which is how the system reports
    /// the paths of files a process has open (for example `/private/var` for `/var`). Unlike
    /// `resolvingSymlinksInPath()`, this keeps `/private`.
    static func resolvedPath(_ url: URL) -> String {
        let standardized = url.standardizedFileURL.path
        guard let resolved = realpath(standardized, nil) else { return standardized }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The path components of `path` below `directory`, or nil when it is not inside it.
    static func components(of path: String, below directory: String) -> [String]? {
        let prefix = directory.hasSuffix("/") ? directory : directory + "/"
        guard path.hasPrefix(prefix) else { return nil }
        let parts = path.dropFirst(prefix.count).split(
            separator: "/", omittingEmptySubsequences: false
        )
        .map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        else { return nil }
        return parts
    }

    /// JSON objects, one per line. With markers, lines that contain none of them are skipped
    /// unparsed, which keeps large rows cheap. Empty lines are kept until the partial first
    /// line is dropped, so a tail that starts at the top of the file loses no row.
    static func jsonObjects(
        in data: Data, dropFirstPartialLine: Bool, containing markers: [String] = []
    ) -> some Sequence<[String: Any]> {
        var lines = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        if dropFirstPartialLine, !lines.isEmpty { lines.removeFirst() }
        let needles = markers.map { Data($0.utf8) }
        return lines.lazy
            .filter { line in
                !line.isEmpty
                    && (needles.isEmpty || needles.contains { line.range(of: $0) != nil })
            }
            .compactMap { (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any] }
    }

    /// JSON objects, one per line, from the end of the file back toward its start, so the latest
    /// comes first. The file is read in chunks of `chunk` bytes and at most `limit` bytes in
    /// all, and `body` returns false to stop, so a record near the end costs one chunk. With
    /// markers, lines that contain none of them are skipped unparsed. A line cut by the limit,
    /// and a last line still being written, are skipped.
    static func forEachJSONObjectFromEnd(
        of url: URL, chunk: Int, limit: Int, containing markers: [String] = [],
        _ body: ([String: Any]) -> Bool
    ) {
        guard chunk > 0, limit > 0, let handle = openRegularFile(url) else { return }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return }
        let needles = markers.map { Data($0.utf8) }
        let floor = size > UInt64(limit) ? size - UInt64(limit) : 0
        var end = size
        // The start of the earliest line read so far, which may begin in an earlier chunk.
        var rest = Data()
        while end > floor {
            let start = max(floor, end > UInt64(chunk) ? end - UInt64(chunk) : 0)
            let count = Int(end - start)
            guard (try? handle.seek(toOffset: start)) != nil,
                let data = try? handle.read(upToCount: count), data.count == count
            else { return }
            var lines = (data + rest).split(
                separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            rest = start > 0 ? Data(lines.removeFirst()) : Data()
            for line in lines.reversed() where !line.isEmpty {
                guard needles.isEmpty || needles.contains(where: { line.range(of: $0) != nil }),
                    let object = (try? JSONSerialization.jsonObject(with: Data(line)))
                        as? [String: Any]
                else { continue }
                if !body(object) { return }
            }
            end = start
        }
    }

    /// Identifiers that become file or folder names: 1 to 128 ASCII letters, digits, `-`, or
    /// `_` when allowed.
    static func isIdentifier(_ value: String, allowingUnderscore: Bool = false) -> Bool {
        !value.isEmpty && value.utf16.count <= 128
            && value.utf16.allSatisfy { unit in
                (0x30...0x39).contains(unit) || (0x41...0x5A).contains(unit)
                    || (0x61...0x7A).contains(unit) || unit == 0x2D
                    || (allowingUnderscore && unit == 0x5F)
            }
    }

    /// Opens a file for reading without following a symbolic link and keeps it only when it
    /// is a regular file. Opening never blocks, even on a named pipe.
    private static func openRegularFile(_ url: URL) -> FileHandle? {
        let descriptor = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(descriptor)
            return nil
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}
