import Foundation
import Testing

@testable import PaneNavigator

// Fixtures follow the record types and key names Claude Code 2.1.332 writes; every value in
// them is synthetic.

private let sessionID = "0f8e2c1a-7b3d-4e5f-9a6b-1c2d3e4f5a6b"
private let workingDirectory = "/tmp/ottno fixture/app.v2"
private let ownFolder = ClaudeCodeSessionReader.projectFolderName(
    forWorkingDirectory: workingDirectory)

private func temporaryRoot() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ottno-claude-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes `sessions/<pid>.json` as Claude Code does when it starts.
@discardableResult
private func writePIDFile(
    root: URL, pid: Int32, recordedPID: Int32? = nil, session: String = sessionID,
    cwd: String = workingDirectory
) throws -> URL {
    let sessions = root.appendingPathComponent("sessions", isDirectory: true)
    try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
    let object: [String: Any] = [
        "pid": Int(recordedPID ?? pid), "sessionId": session, "cwd": cwd,
        "startedAt": 1_700_000_000_000, "version": "2.1.332", "kind": "interactive",
        "entrypoint": "cli", "pidDomain": "darwin", "name": "fixture", "nameSource": "derived",
        "status": "idle",
    ]
    let file = sessions.appendingPathComponent("\(pid).json")
    try JSONSerialization.data(withJSONObject: object).write(to: file)
    return file
}

/// Writes `projects/<folder>/<session>.jsonl`, by default in the folder named after the
/// fixture's working directory.
@discardableResult
private func writeTranscript(
    root: URL, folder: String = ownFolder, session: String = sessionID, rows: [String]
) throws -> URL {
    let directory = root.appendingPathComponent("projects/\(folder)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("\(session).jsonl")
    try (rows.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
    return file
}

private func row(_ object: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
}

private func permissionModeRow(_ mode: String) throws -> String {
    try row(["type": "permission-mode", "permissionMode": mode, "sessionId": "s"])
}

private func userRow(_ content: Any, _ fields: [String: Any] = [:]) throws -> String {
    var object: [String: Any] = [
        "type": "user", "isSidechain": false, "message": ["role": "user", "content": content],
    ]
    object.merge(fields) { $1 }
    return try row(object)
}

/// A prompt the operator typed, as the current format marks it.
private func humanRow(_ content: String, permissionMode: String = "auto") throws -> String {
    try userRow(
        content,
        [
            "origin": ["kind": "human"], "promptSource": "typed", "turnOrigin": "human",
            "permissionMode": permissionMode,
        ])
}

private func harnessRows() throws -> [String] {
    [
        try userRow(
            "<local-command-caveat>Caveat</local-command-caveat>",
            ["isMeta": true, "rowSource": "harness"]),
        try userRow("<command-name>/model</command-name>", ["rowSource": "local"]),
        try userRow("<local-command-stdout>Done</local-command-stdout>", ["rowSource": "local"]),
    ]
}

private func assistantRow(_ text: String = "Hi") throws -> String {
    try row([
        "type": "assistant",
        "message": ["role": "assistant", "content": [["type": "text", "text": text]]],
    ])
}

private func readerAndPIDFile(
    root: URL, pid: Int32 = 4242
) throws -> (ClaudeCodeSessionReader, URL) {
    try writePIDFile(root: root, pid: pid)
    let reader = ClaudeCodeSessionReader(root: root)
    return (reader, try #require(reader.sessionLocation(forPID: pid)))
}

// MARK: Claude Code

@Test func claudeReaderTiesAPaneProcessToItsOwnPIDFileOnly() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = ClaudeCodeSessionReader(root: root)
    #expect(reader.sessionLocation(forPID: 4242) == nil)

    let file = try writePIDFile(root: root, pid: 4242)
    #expect(reader.sessionLocation(forPID: 4242) == file)
    #expect(reader.details(at: file)?.sessionID == sessionID)
    #expect(reader.sessionLocation(forPID: 999) == nil)
    #expect(reader.sessionLocation(forPID: 0) == nil)
    #expect(reader.sessionLocation(forPID: -1) == nil)

    // A pid file whose own pid disagrees, or whose session ID could escape the folder, is
    // not this process's session.
    try writePIDFile(root: root, pid: 51, recordedPID: 52)
    #expect(reader.sessionLocation(forPID: 51) == nil)
    try writePIDFile(root: root, pid: 53, session: "../outside")
    #expect(reader.sessionLocation(forPID: 53) == nil)
    try writePIDFile(root: root, pid: 54, session: String(repeating: "a", count: 129))
    #expect(reader.sessionLocation(forPID: 54) == nil)

    // A pid file copied under another process's name is not read as that process's session.
    let copied = root.appendingPathComponent("sessions/77.json")
    try FileManager.default.copyItem(at: file, to: copied)
    #expect(reader.sessionLocation(forPID: 77) == nil)
    #expect(reader.details(at: copied) == nil)

    // The secret key file beside a pid file is never taken for one.
    try #"{"pid":61,"sessionId":"k"}"#.write(
        to: root.appendingPathComponent("sessions/61.abc123.key"), atomically: true,
        encoding: .utf8)
    #expect(reader.sessionLocation(forPID: 61) == nil)
}

@Test func claudeReaderFindsTheTranscriptByItsFolderOrByAScan() throws {
    #expect(
        ClaudeCodeSessionReader.projectFolderName(forWorkingDirectory: "/a/../b é😀")
            == "-a----b----")
    #expect(ownFolder == "-tmp-ottno-fixture-app-v2")

    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let (reader, location) = try readerAndPIDFile(root: root)
    try writeTranscript(root: root, rows: [humanRow("By folder")])
    #expect(reader.details(at: location)?.initialPrompt == "By folder")

    // A transcript in a folder with another name, as for a long path, is found by a scan.
    let other = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: other) }
    let (scanner, scanned) = try readerAndPIDFile(root: other)
    try writeTranscript(root: other, folder: "-unrelated", session: "other", rows: [])
    try writeTranscript(root: other, folder: "-tmp-ottno-fix-1a2b3c", rows: [humanRow("Scan")])
    #expect(scanner.details(at: scanned)?.initialPrompt == "Scan")

    // The same session in two such folders cannot be told apart, so neither is read.
    try writeTranscript(root: other, folder: "-tmp-ottno-fix-4d5e6f", rows: [humanRow("Twin")])
    let ambiguous = try #require(scanner.details(at: scanned))
    #expect(ambiguous.sessionID == sessionID)
    #expect(ambiguous.initialPrompt == nil)

    // The folder named after the working directory still wins over a scan.
    try writeTranscript(root: other, rows: [humanRow("Own folder")])
    #expect(scanner.details(at: scanned)?.initialPrompt == "Own folder")
}

@Test func claudeReaderTakesTheFirstTypedPromptAndSkipsEverythingElse() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let (reader, location) = try readerAndPIDFile(root: root)
    let human: [String: Any] = ["origin": ["kind": "human"]]
    var rows = [
        try permissionModeRow("auto"),
        try row(["type": "file-history-snapshot", "messageId": "m", "snapshot": [:]]),
    ]
    rows += try harnessRows()
    rows += [
        try userRow("<command-name>/clear</command-name>", ["turnOrigin": "human"]),
        try userRow("Meta", human.merging(["isMeta": true]) { $1 }),
        try userRow("Subagent task", human.merging(["isSidechain": true]) { $1 }),
        try userRow(
            [["type": "text", "text": "Result"], ["type": "tool_result", "content": "ok"]], human),
        try userRow("Not typed", ["origin": ["kind": "other"]]),
        "not json at all",
        try assistantRow(),
        try humanRow("Fix the\u{202E} flaky\nbuild"),
        try humanRow("Second prompt"),
    ]
    try writeTranscript(root: root, rows: rows)
    let details = try #require(reader.details(at: location))
    #expect(details.initialPrompt == "Fix the flaky build")

    // Rows without origin fields count only when they are not tags or tool results.
    try writeTranscript(
        root: root,
        rows: [
            try userRow("<local-command-caveat>x"),
            try userRow("<other-tag>y"),
            try userRow([["type": "tool_result"]]),
            try userRow([["type": "image"]]),
            try userRow([["type": "text", "text": "Older"], ["type": "image"]]),
        ])
    #expect(reader.details(at: location)?.initialPrompt == "Older")

    try writeTranscript(root: root, rows: [humanRow(String(repeating: "word ", count: 400))])
    let truncated = try #require(reader.details(at: location)?.initialPrompt)
    #expect(truncated.count <= UntrustedText.promptLimit + 1)
    #expect(truncated.hasSuffix("…"))
}

@Test func claudeReaderFollowsTheLatestRecordedPermissionMode() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let (reader, location) = try readerAndPIDFile(root: root)
    var rows = [
        try permissionModeRow("auto"), try humanRow("Go"), try assistantRow(),
        try row(["type": "mode", "mode": "normal"]), try permissionModeRow("plan"),
    ]
    try writeTranscript(root: root, rows: rows)
    let planned = try #require(reader.details(at: location))
    #expect(planned.mode == ClaudeCodeAdapter.plan)

    // The session's mode outranks the launch flags in the pane's status.
    let status = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "claude", foregroundPID: 4242,
            foregroundArguments: ["claude", "--permission-mode", "auto"], session: planned),
        previous: nil, now: Date(timeIntervalSince1970: 0))
    #expect(status.mode == ClaudeCodeAdapter.plan)
    #expect(status.detectedIntent == "Go")

    rows.append(try humanRow("Edit", permissionMode: "acceptEdits"))
    try writeTranscript(root: root, rows: rows)
    #expect(reader.details(at: location)?.mode == ClaudeCodeAdapter.acceptEdits)

    rows.append(try permissionModeRow("default"))
    try writeTranscript(root: root, rows: rows)
    #expect(reader.details(at: location)?.mode == ClaudeCodeAdapter.manual)

    // Unknown values and a subagent's rows do not change it.
    rows.append(try permissionModeRow("someFutureMode"))
    rows.append(
        try userRow(
            "Subagent",
            [
                "isSidechain": true, "origin": ["kind": "human"],
                "permissionMode": "bypassPermissions",
            ]))
    try writeTranscript(root: root, rows: rows)
    #expect(reader.details(at: location)?.mode == ClaudeCodeAdapter.manual)
}

@Test func claudeReaderReturnsTheSessionBeforeItsTranscriptExists() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let (reader, location) = try readerAndPIDFile(root: root)
    #expect(reader.details(at: location) == AgentSessionDetails(sessionID: sessionID))

    // A short transcript is read from its first row, so the mode recorded at start counts.
    try writeTranscript(root: root, rows: [permissionModeRow("plan")] + harnessRows())
    let started = try #require(reader.details(at: location))
    #expect(started.mode == ClaudeCodeAdapter.plan)
    #expect(started.initialPrompt == nil)
    #expect(started.name == nil)
    #expect(started.isTurnActive == nil)
}

@Test func claudeReaderNeverFollowsSymbolicLinks() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let reader = ClaudeCodeSessionReader(root: root)
    let files = FileManager.default

    // A linked pid file.
    try writePIDFile(root: outside, pid: 4242)
    try files.createDirectory(
        at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
    let pidLink = root.appendingPathComponent("sessions/4242.json")
    try files.createSymbolicLink(
        at: pidLink, withDestinationURL: outside.appendingPathComponent("sessions/4242.json"))
    #expect(reader.sessionLocation(forPID: 4242) == nil)

    // A linked sessions folder.
    let linkedRoot = try temporaryRoot()
    defer { try? files.removeItem(at: linkedRoot) }
    try files.createSymbolicLink(
        at: linkedRoot.appendingPathComponent("sessions"),
        withDestinationURL: outside.appendingPathComponent("sessions"))
    #expect(ClaudeCodeSessionReader(root: linkedRoot).sessionLocation(forPID: 4242) == nil)

    // A linked transcript.
    try files.removeItem(at: pidLink)
    let location = try readerAndPIDFile(root: root).1
    let secret = try writeTranscript(root: outside, rows: [humanRow("Leaked")])
    let folder = root.appendingPathComponent("projects/\(ownFolder)", isDirectory: true)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try files.createSymbolicLink(
        at: folder.appendingPathComponent("\(sessionID).jsonl"), withDestinationURL: secret)
    #expect(reader.details(at: location)?.initialPrompt == nil)

    // A linked project folder, whether named after the working directory or found by a scan.
    try files.removeItem(at: folder)
    try files.createSymbolicLink(at: folder, withDestinationURL: secret.deletingLastPathComponent())
    #expect(reader.details(at: location)?.initialPrompt == nil)
    try files.removeItem(at: folder)
    try files.createSymbolicLink(
        at: root.appendingPathComponent("projects/-elsewhere"),
        withDestinationURL: secret.deletingLastPathComponent())
    let unlinked = try #require(reader.details(at: location))
    #expect(unlinked.sessionID == sessionID)
    #expect(unlinked.initialPrompt == nil)

    // A named pipe in the transcript's place is neither read nor waited on.
    try files.removeItem(at: root.appendingPathComponent("projects/-elsewhere"))
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    let pipe = folder.appendingPathComponent("\(sessionID).jsonl")
    #expect(mkfifo(pipe.path, 0o600) == 0)
    #expect(reader.details(at: location)?.initialPrompt == nil)
    #expect(SessionFiles.readHead(pipe, limit: 16) == nil)
    #expect(SessionFiles.readTail(pipe, limit: 16) == nil)
}

@Test func claudeReaderBoundsLargeTranscripts() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let (reader, location) = try readerAndPIDFile(root: root)
    let filler = try assistantRow(String(repeating: "x", count: 2000))

    // The first prompt is in the head and the latest mode is in the tail.
    var rows = [try permissionModeRow("plan"), try humanRow("Initial ask")]
    rows += Array(repeating: filler, count: 700)
    rows.append(try permissionModeRow("acceptEdits"))
    try writeTranscript(root: root, rows: rows)
    let details = try #require(reader.details(at: location))
    #expect(details.initialPrompt == "Initial ask")
    #expect(details.mode == ClaudeCodeAdapter.acceptEdits)

    // A long turn does not hide the mode it started in, but a prompt past the head is not read.
    rows = Array(repeating: filler, count: 600)
    rows.append(try humanRow("Too late", permissionMode: "plan"))
    rows += Array(repeating: filler, count: 1_000)
    try writeTranscript(root: root, rows: rows)
    let longTurn = try #require(reader.details(at: location))
    #expect(longTurn.initialPrompt == nil)
    #expect(longTurn.mode == ClaudeCodeAdapter.plan)

    // A mode further from the end than the search limit is not read.
    let past = ClaudeCodeSessionReader.modeSearchLimit / filler.utf8.count + 1
    try writeTranscript(
        root: root, rows: [try permissionModeRow("plan")] + Array(repeating: filler, count: past))
    let bounded = try #require(reader.details(at: location))
    #expect(bounded.mode == nil)
    #expect(!bounded.recordsNoMode)
}

@Test func claudeReaderReadsTheConfiguredDefaultMode() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = ClaudeCodeSessionReader(root: root)
    let settings = root.appendingPathComponent("settings.json")
    #expect(reader.defaultMode() == nil)

    let cases: [([String: Any], AgentMode?)] = [
        (
            ["permissions": ["defaultMode": "plan", "allow": ["Bash(ls)"]], "model": "x"],
            ClaudeCodeAdapter.plan
        ),
        (["permissions": ["defaultMode": "default"]], ClaudeCodeAdapter.manual),
        (["permissions": ["defaultMode": "acceptEdits"]], ClaudeCodeAdapter.acceptEdits),
        (["permissions": ["defaultMode": "bogus"]], nil),
        (["permissions": "plan"], nil),
        (["defaultMode": "plan"], nil),
    ]
    for (object, expected) in cases {
        try JSONSerialization.data(withJSONObject: object).write(to: settings)
        #expect(reader.defaultMode() == expected)
    }

    // An oversized or linked settings file is not read.
    let padding = String(repeating: " ", count: ClaudeCodeSessionReader.settingsLimit)
    try (#"{"permissions":{"defaultMode":"plan"}"# + padding + "}").write(
        to: settings, atomically: true, encoding: .utf8)
    #expect(reader.defaultMode() == nil)
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let linked = outside.appendingPathComponent("settings.json")
    try #"{"permissions":{"defaultMode":"plan"}}"#.write(
        to: linked, atomically: true, encoding: .utf8)
    try FileManager.default.removeItem(at: settings)
    try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: linked)
    #expect(reader.defaultMode() == nil)
}

@Test func claudeRootHonorsClaudeConfigDirOnlyWhenAbsolute() {
    #expect(
        ClaudeCodeSessionReader.defaultRoot(environment: ["CLAUDE_CONFIG_DIR": "/opt/claude"])
            .path == "/opt/claude")
    #expect(
        ClaudeCodeSessionReader.defaultRoot(environment: ["CLAUDE_CONFIG_DIR": "relative"])
            .lastPathComponent == ".claude")
    #expect(ClaudeCodeSessionReader.defaultRoot(environment: [:]).lastPathComponent == ".claude")
}

@Test func claudeAdapterReadsItsSessionsAndMapsRecordedModes() {
    #expect(ClaudeCodeAdapter().makeSessionReader() is ClaudeCodeSessionReader)
    let recorded: [(String, AgentMode)] = [
        ("default", ClaudeCodeAdapter.manual), ("Default", ClaudeCodeAdapter.manual),
        ("manual", ClaudeCodeAdapter.manual), ("plan", ClaudeCodeAdapter.plan),
        ("acceptEdits", ClaudeCodeAdapter.acceptEdits), ("AUTO", ClaudeCodeAdapter.auto),
        ("dontAsk", ClaudeCodeAdapter.dontAsk),
        ("bypassPermissions", ClaudeCodeAdapter.bypassPermissions),
    ]
    for (value, mode) in recorded {
        #expect(ClaudeCodeAdapter.mode(recorded: value) == mode)
    }
    #expect(ClaudeCodeAdapter.mode(recorded: nil) == nil)
    #expect(ClaudeCodeAdapter.mode(recorded: "normal") == nil)
    // `default` is a recorded value, not one of the launch choices `--help` lists.
    let launched = ClaudeCodeAdapter().launchMode(
        from: ["claude", "--permission-mode", "default"])
    #expect(launched == nil)
}

// MARK: Process facts

// The Codex, Antigravity CLI, and Kiro CLI fixtures follow the record types and key names
// Codex 0.174.0, Antigravity CLI 1.5.25, and Kiro CLI 3.8.2 write; every value is synthetic.

/// Open files and parents the tests choose, since the system inspector cannot see other
/// processes in every environment.
private struct StubInspector: ProcessInspecting {
    var openFiles: [Int32: [String]] = [:]
    var parents: [Int32: Int32] = [:]
    var starts: [Int32: UInt64] = [:]

    func openFilePaths(pid: Int32) -> [String]? { openFiles[pid] }
    func parentPID(of pid: Int32) -> Int32? { parents[pid] }
    func startTime(of pid: Int32) -> UInt64? { starts[pid] }
}

/// The path the system reports for an open file: its folder with links resolved, as in
/// `/private/var` for `/var`, and the file's own name.
private func openPath(_ url: URL) -> String {
    let folder = url.deletingLastPathComponent().path
    guard let resolved = realpath(folder, nil) else { return url.path }
    defer { free(resolved) }
    return String(cString: resolved) + "/" + url.lastPathComponent
}

private func writeLines(_ rows: [String], to file: URL) throws {
    try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (rows.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
}

// MARK: Shared file access

@Test func sessionFilesReadJSONLinesFromTheEndInBoundedChunks() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("log.jsonl")
    let rows = (0..<50).map { #"{"n":\#($0),"pad":"\#(String(repeating: "x", count: $0 % 7))"}"# }
    try writeLines(rows, to: file)
    func numbers(
        _ url: URL = file, chunk: Int = 7, limit: Int = 1_000_000, markers: [String] = [],
        stopAt: Int? = nil
    ) -> [Int] {
        var seen: [Int] = []
        SessionFiles.forEachJSONObjectFromEnd(
            of: url, chunk: chunk, limit: limit, containing: markers
        ) { object in
            let number = object["n"] as? Int ?? -1
            seen.append(number)
            return number != stopAt
        }
        return seen
    }

    // Every line, newest first, whatever the chunk size, including lines across chunks.
    for chunk in [1, 7, 64, 1_000_000] {
        #expect(numbers(chunk: chunk) == Array((0..<50).reversed()), "chunk \(chunk)")
    }
    #expect(numbers(stopAt: 46) == [49, 48, 47, 46])
    #expect(numbers(markers: [#""n":4"#]) == Array((40..<50).reversed()) + [4])

    // Only lines wholly inside the limit are read; one that starts at its edge counts as cut.
    let lastTwo = rows.suffix(2).map { $0.utf8.count + 1 }.reduce(0, +)
    #expect(numbers(limit: lastTwo) == [49])
    #expect(numbers(limit: lastTwo + 1) == [49, 48])
    #expect(numbers(chunk: 0).isEmpty)
    #expect(numbers(limit: 0).isEmpty)

    // A last line still being written is passed over.
    let growing = try FileHandle(forWritingTo: file)
    try growing.seekToEnd()
    try growing.write(contentsOf: Data(#"{"n":50,"pa"#.utf8))
    try growing.close()
    #expect(numbers(stopAt: 48) == [49, 48])

    // Links and named pipes are never opened.
    let link = root.appendingPathComponent("link.jsonl")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    #expect(numbers(link).isEmpty)
    let pipe = root.appendingPathComponent("pipe.jsonl")
    #expect(mkfifo(pipe.path, 0o600) == 0)
    #expect(numbers(pipe).isEmpty)
}

@Test func systemInspectorSeesThisProcessesOwnOpenFilesAndParent() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("open.jsonl")
    try Data("{}\n".utf8).write(to: file)
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }

    let inspector = SystemProcessInspector()
    let paths = try #require(inspector.openFilePaths(pid: getpid()))
    #expect(paths.contains(openPath(file)))
    #expect(inspector.parentPID(of: getpid()) == getppid())
    #expect(inspector.openFilePaths(pid: 0) == nil)
    #expect(inspector.parentPID(of: -1) == nil)
    // This process started before now, and less than a day ago.
    let started = try #require(inspector.startTime(of: getpid()))
    let now = UInt64(Date().timeIntervalSince1970 * 1_000_000)
    #expect(started <= now && started > now - 86_400_000_000)
    #expect(inspector.startTime(of: getpid()) == started)
    #expect(inspector.startTime(of: 0) == nil)
}

// MARK: Codex

private let codexThread = "019a1b2c-3d4e-7f50-8a9b-0c1d2e3f4a5b"

private func codexRollout(root: URL, thread: String = codexThread, day: String = "06") -> URL {
    root.appendingPathComponent(
        "sessions/2026/12/\(day)/rollout-2026-12-\(day)T07-00-00-\(thread).jsonl")
}

private func codexRow(_ type: String, _ payload: [String: Any]) throws -> String {
    try row(["timestamp": "2026-12-06T07:00:00.000Z", "type": type, "payload": payload])
}

private func codexEvent(_ type: String, _ fields: [String: Any] = [:]) throws -> String {
    try codexRow("event_msg", fields.merging(["type": type]) { $1 })
}

private func codexMeta(id: String = codexThread) throws -> String {
    try codexRow(
        "session_meta",
        [
            "id": id, "cwd": "/tmp/fixture", "originator": "codex-tui", "source": "cli",
            "cli_version": "0.174.0", "base_instructions": ["text": "Instructions"],
        ])
}

private func codexTurnContext(
    approval: Any = "on-request", sandbox: String = "workspace-write", reviewer: String = "user",
    collaboration: String? = nil
) throws -> String {
    var payload: [String: Any] = [
        "turn_id": "t", "cwd": "/tmp/fixture", "approval_policy": approval,
        "sandbox_policy": ["type": sandbox], "approvals_reviewer": reviewer, "model": "m",
    ]
    if let collaboration {
        payload["collaboration_mode"] = ["mode": collaboration, "settings": ["model": "m"]]
    }
    return try codexRow("turn_context", payload)
}

private func codexSettings(mode: String) throws -> String {
    try codexEvent(
        "thread_settings_applied",
        [
            "thread_settings": [
                "approval_policy": ["granular": ["rules": true]], "approvals_reviewer": "user",
                "collaboration_mode": ["mode": mode, "settings": ["model": "m"]],
            ]
        ])
}

private func codexUserMessage(_ parts: [[String: Any]]) throws -> String {
    try codexEvent(
        "item_completed",
        ["item": ["type": "UserMessage", "id": "u", "client_id": "c", "content": parts]])
}

private func codexPrompt(_ text: String) throws -> String {
    try codexUserMessage([["type": "text", "text": text, "text_elements": []]])
}

/// The instructions and context Codex sends as user-role response items.
private func codexContextRows() throws -> [String] {
    [
        try codexRow(
            "response_item",
            [
                "type": "message", "role": "user",
                "content": [["type": "input_text", "text": "# AGENTS.md instructions"]],
            ]),
        try codexRow(
            "response_item",
            [
                "type": "message", "role": "user",
                "content": [["type": "input_text", "text": "<environment_context>x"]],
            ]),
    ]
}

private func codexReader(
    root: URL, rows: [String], pid: Int32 = 4242
) throws -> (CodexSessionReader, URL) {
    let file = codexRollout(root: root)
    try writeLines(rows, to: file)
    let reader = CodexSessionReader(
        root: root, inspector: StubInspector(openFiles: [pid: ["/dev/ttys004", openPath(file)]]))
    return (reader, try #require(reader.sessionLocation(forPID: pid)))
}

@Test func codexReaderTiesAPaneToTheOneRolloutItHoldsOpen() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let rollout = codexRollout(root: root)
    let second = codexRollout(root: root, thread: "019a1b2c-3d4e-7f50-8a9b-0c1d2e3f4a5c")
    let foreign = codexRollout(root: outside)
    let notes = root.appendingPathComponent("sessions/2026/12/06/notes.jsonl")
    for file in [rollout, second, foreign, notes] { try writeLines([codexMeta()], to: file) }
    func location(_ paths: [String]?) -> URL? {
        let inspector = StubInspector(openFiles: paths.map { [4242: $0] } ?? [:])
        return CodexSessionReader(root: root, inspector: inspector).sessionLocation(forPID: 4242)
    }

    #expect(location([openPath(rollout), openPath(notes), "/dev/null"])?.path == openPath(rollout))
    #expect(location([openPath(rollout), openPath(rollout)])?.path == openPath(rollout))
    #expect(location(nil) == nil)
    #expect(location([]) == nil)
    #expect(location([openPath(notes)]) == nil)
    #expect(location([openPath(rollout), openPath(second)]) == nil)
    #expect(location([openPath(foreign)]) == nil)
    let reader = CodexSessionReader(
        root: root, inspector: StubInspector(openFiles: [4242: [openPath(rollout)]]))
    #expect(reader.sessionLocation(forPID: 999) == nil)
    #expect(reader.sessionLocation(forPID: 0) == nil)

    // A linked rollout file, or a rollout reached through a linked folder, is not read.
    let linked = codexRollout(root: root, thread: "019a1b2c-3d4e-7f50-8a9b-0c1d2e3f4a5d")
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: foreign)
    #expect(location([openPath(linked)]) == nil)
    let linkedDay = root.appendingPathComponent("sessions/2026/12/07")
    try FileManager.default.createSymbolicLink(
        at: linkedDay, withDestinationURL: foreign.deletingLastPathComponent())
    #expect(location([openPath(linkedDay) + "/" + foreign.lastPathComponent]) == nil)
}

@Test func codexReaderTakesTheFirstPromptFromUserMessageEventsOnly() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    var rows = [try codexMeta()]
    rows += try codexContextRows()
    rows += [
        try codexEvent("task_started", ["turn_id": "t", "collaboration_mode_kind": "default"]),
        try codexTurnContext(),
        try codexUserMessage([["type": "image", "image_url": "x"]]),
        try codexPrompt("<environment_context>cwd</environment_context>"),
        "not json at all",
        try codexUserMessage([
            ["type": "text", "text": "Fix the\u{202E} flaky"], ["type": "image"],
            ["type": "text", "text": "build"],
        ]),
        try codexPrompt("Second prompt"),
    ]
    let (reader, location) = try codexReader(root: root, rows: rows)
    let details = try #require(reader.details(at: location))
    #expect(details.sessionID == codexThread)
    #expect(details.initialPrompt == "Fix the flaky build")

    // Older versions wrote `user_message` events, tagging context with another `kind`.
    try writeLines(
        [
            try codexEvent("user_message", ["message": "Context", "kind": "user_instructions"]),
            try codexEvent("user_message", ["message": "<user_instructions>x"]),
            try codexEvent("user_message", ["message": "Older prompt", "kind": "plain"]),
        ], to: location)
    let older = try #require(reader.details(at: location))
    #expect(older.initialPrompt == "Older prompt")
    // Without a session_meta row, the thread ID comes from the file name.
    #expect(older.sessionID == codexThread)

    try writeLines(try codexContextRows() + [try codexMeta()], to: location)
    #expect(reader.details(at: location)?.initialPrompt == nil)
}

@Test func codexReaderFollowsPlanModeApprovalsAndTurnState() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    var rows = [
        try codexMeta(),
        try codexEvent("task_started", ["collaboration_mode_kind": "default"]),
        try codexTurnContext(), try codexSettings(mode: "default"), try codexPrompt("Go"),
    ]
    let (reader, location) = try codexReader(root: root, rows: rows)
    func latest(after added: [String]) throws -> AgentSessionDetails {
        rows += added
        try writeLines(rows, to: location)
        return try #require(reader.details(at: location))
    }

    var details = try latest(after: [])
    #expect(details.mode == CodexAdapter.onRequestWorkspaceWrite)
    #expect(details.isTurnActive == true)
    details = try latest(after: [try codexEvent("task_complete", ["last_agent_message": "x"])])
    #expect(details.isTurnActive == false)

    // Plan is recorded as soon as it is chosen, even between turns.
    details = try latest(after: [try codexSettings(mode: "plan")])
    #expect(details.mode == CodexAdapter.plan)
    #expect(details.isTurnActive == false)

    // Plan outranks the launch flags in the pane's status, and the turn fills in the state.
    details = try latest(after: [
        try codexEvent("task_started", ["collaboration_mode_kind": "plan"]),
        try codexTurnContext(approval: "never", sandbox: "read-only"),
    ])
    #expect(details.mode == CodexAdapter.plan)
    let status = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "codex", foregroundPID: 4242,
            foregroundArguments: ["codex", "-a", "never", "-s", "read-only"], session: details),
        previous: nil, now: Date(timeIntervalSince1970: 0))
    #expect(status.mode == CodexAdapter.plan)
    #expect(status.agentLabel == "Codex · Plan")
    #expect(status.phase == .working)
    #expect(status.source == .sessionFile)
    #expect(status.detectedIntent == "Go")

    details = try latest(after: [try codexEvent("turn_aborted", ["reason": "interrupted"])])
    #expect(details.isTurnActive == false)
    details = try latest(after: [try codexSettings(mode: "default")])
    #expect(details.mode == CodexAdapter.neverAskReadOnly)

    // A turn context can carry the collaboration mode too.
    details = try latest(after: [try codexTurnContext(collaboration: "plan")])
    #expect(details.mode == CodexAdapter.plan)
    details = try latest(after: [
        try codexTurnContext(sandbox: "read-only", collaboration: "default")
    ])
    #expect(details.mode == CodexAdapter.onRequestReadOnly)

    // Each turn context replaces the last; what cannot be mapped claims nothing.
    let cases: [(approval: Any, sandbox: String, reviewer: String, mode: AgentMode?)] = [
        ("never", "danger-full-access", "user", CodexAdapter.neverAskFullAccess),
        ("never", "workspace-write", "user", CodexAdapter.neverAskWorkspaceWrite),
        ("on-request", "workspace-write", "auto_review", CodexAdapter.approveForMe),
        ("never", "workspace-write", "auto_review", CodexAdapter.neverAskWorkspaceWrite),
        ("on-request", "read-only", "auto_review", nil),
        ("on-request", "workspace-write", "guardian_subagent", nil),
        (["granular": ["sandbox_approval": true, "rules": true]], "workspace-write", "user", nil),
        ("untrusted", "workspace-write", "user", nil),
        ("on-request", "external-sandbox", "user", nil),
    ]
    for item in cases {
        details = try latest(after: [
            try codexTurnContext(
                approval: item.approval, sandbox: item.sandbox, reviewer: item.reviewer)
        ])
        #expect(details.mode == item.mode, "\(item.approval) \(item.sandbox) \(item.reviewer)")
        // A turn context was found, so a mode it cannot map is a claim of none.
        #expect(details.recordsNoMode == (item.mode == nil))
    }
}

@Test func codexReaderBoundsLargeRollouts() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let filler = try codexRow(
        "response_item",
        ["type": "message", "role": "assistant", "content": String(repeating: "x", count: 2000)])
    var rows = [try codexMeta(), try codexPrompt("Initial ask"), try codexSettings(mode: "plan")]
    rows += Array(repeating: filler, count: 700)
    rows.append(try codexTurnContext())
    let (reader, location) = try codexReader(root: root, rows: rows)
    let details = try #require(reader.details(at: location))
    #expect(details.initialPrompt == "Initial ask")
    #expect(details.mode == CodexAdapter.plan)

    // A long turn does not hide the records written when it started, but a prompt past the
    // head is not read.
    let turnStart = [
        try codexEvent("task_started", ["collaboration_mode_kind": "default"]),
        try codexTurnContext(approval: "never", sandbox: "read-only"),
    ]
    rows = Array(repeating: filler, count: 600) + [try codexPrompt("Too late")] + turnStart
    rows += Array(repeating: filler, count: 1_000)
    try writeLines(rows, to: location)
    let longTurn = try #require(reader.details(at: location))
    #expect(longTurn.initialPrompt == nil)
    #expect(longTurn.mode == CodexAdapter.neverAskReadOnly)
    #expect(longTurn.isTurnActive == true)

    // Records further from the end than the search limit are not read.
    let past = CodexSessionReader.stateSearchLimit / filler.utf8.count + 1
    try writeLines(turnStart + Array(repeating: filler, count: past), to: location)
    let bounded = try #require(reader.details(at: location))
    #expect(bounded.mode == nil)
    #expect(!bounded.recordsNoMode)
    #expect(bounded.isTurnActive == nil)
}

@Test func codexReaderReadsTheConfiguredDefaultMode() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = CodexSessionReader(root: root, inspector: StubInspector())
    let config = root.appendingPathComponent("config.toml")
    #expect(reader.defaultMode() == nil)

    let cases: [(String, AgentMode?)] = [
        (
            """
            # Codex settings
            model = "gpt"
            approval_policy = "on-request"   # ask when needed
            sandbox_mode = 'workspace-write'

            [profiles.fast]
            approval_policy = "never"
            """,
            CodexAdapter.onRequestWorkspaceWrite
        ),
        (
            "approval_policy = \"never\"\nsandbox_mode = \"read-only\"",
            CodexAdapter.neverAskReadOnly
        ),
        (
            "approvals_reviewer = \"auto_review\"\napproval_policy = \"on-request\"\n"
                + "sandbox_mode = \"workspace-write\"",
            CodexAdapter.approveForMe
        ),
        ("approval_policy = \"never\"", nil),
        ("[sandbox]\napproval_policy = \"never\"\nsandbox_mode = \"read-only\"", nil),
        ("profile = \"fast\"\napproval_policy = \"never\"\nsandbox_mode = \"read-only\"", nil),
        ("approval_policy = { granular = { rules = true } }\nsandbox_mode = \"read-only\"", nil),
        (
            "notes = \"\"\"\napproval_policy = \"never\"\n\"\"\"\nsandbox_mode = \"read-only\"",
            nil
        ),
    ]
    for (text, expected) in cases {
        try text.write(to: config, atomically: true, encoding: .utf8)
        #expect(reader.defaultMode() == expected, "\(text)")
    }

    // An oversized or linked config file is not read.
    let valid = "approval_policy = \"never\"\nsandbox_mode = \"read-only\"\n"
    try (valid + String(repeating: "#", count: CodexSessionReader.configLimit)).write(
        to: config, atomically: true, encoding: .utf8)
    #expect(reader.defaultMode() == nil)
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let linked = outside.appendingPathComponent("config.toml")
    try valid.write(to: linked, atomically: true, encoding: .utf8)
    try FileManager.default.removeItem(at: config)
    try FileManager.default.createSymbolicLink(at: config, withDestinationURL: linked)
    #expect(reader.defaultMode() == nil)
}

@Test func codexRootHonorsCodexHomeOnlyWhenAbsolute() {
    #expect(
        CodexSessionReader.defaultRoot(environment: ["CODEX_HOME": "/opt/codex"]).path
            == "/opt/codex")
    #expect(
        CodexSessionReader.defaultRoot(environment: ["CODEX_HOME": "relative"])
            .lastPathComponent == ".codex")
    #expect(CodexSessionReader.defaultRoot(environment: [:]).lastPathComponent == ".codex")
}

// MARK: Antigravity CLI

private let conversation = "6f1e2d3c-4b5a-4968-8776-a5b4c3d2e1f0"
private let lockCreated = Date(timeIntervalSince1970: 1_800_000_000)

private func writePresenceLock(
    root: URL, conversation id: String = conversation, created: Date = lockCreated
) throws -> URL {
    let file = root.appendingPathComponent("presence/\(id).lock")
    try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: file)
    try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: file.path)
    return file
}

private func historyRow(
    _ display: String, at offset: TimeInterval, conversation id: String? = nil,
    type: String? = nil
) throws -> String {
    var object: [String: Any] = [
        "display": display, "workspace": "/tmp/fixture",
        "timestamp": Int((lockCreated.timeIntervalSince1970 + offset) * 1000),
    ]
    if let id { object["conversationId"] = id }
    if let type { object["type"] = type }
    return try row(object)
}

private func antigravityReader(
    root: URL, lock: URL, secondsAfterLock: TimeInterval = 60
) -> AntigravitySessionReader {
    let now = lockCreated.addingTimeInterval(secondsAfterLock)
    return AntigravitySessionReader(
        root: root, inspector: StubInspector(openFiles: [4242: [openPath(lock)]]),
        now: { now })
}

@Test func antigravityReaderTiesAPaneToTheOnePresenceLockItHoldsOpen() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let lock = try writePresenceLock(root: root)
    let other = try writePresenceLock(root: root, conversation: UUID().uuidString.lowercased())
    let foreign = try writePresenceLock(root: outside)
    let named = root.appendingPathComponent("presence/not-a-uuid.lock")
    try Data().write(to: named)
    let nested = root.appendingPathComponent("presence/old/\(conversation).lock")
    try writeLines([], to: nested)
    func location(_ paths: [String]?) -> URL? {
        let inspector = StubInspector(openFiles: paths.map { [4242: $0] } ?? [:])
        return AntigravitySessionReader(root: root, inspector: inspector)
            .sessionLocation(forPID: 4242)
    }

    #expect(location([openPath(lock), openPath(named), openPath(nested)])?.path == openPath(lock))
    #expect(location(nil) == nil)
    #expect(location([]) == nil)
    #expect(location([openPath(lock), openPath(other)]) == nil)
    #expect(location([openPath(foreign)]) == nil)
    let linked = root.appendingPathComponent("presence/\(UUID().uuidString.lowercased()).lock")
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: foreign)
    #expect(location([openPath(linked)]) == nil)

    let details = try #require(antigravityReader(root: root, lock: lock).details(at: lock))
    #expect(details == AgentSessionDetails(sessionID: conversation))
    #expect(antigravityReader(root: root, lock: lock).defaultMode() == nil)
}

@Test func antigravityReaderFindsTheFirstPromptOfTheConversation() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let lock = try writePresenceLock(root: root)
    let history = root.appendingPathComponent("history.jsonl")
    let reader = antigravityReader(root: root, lock: lock)
    func prompt(_ rows: [String], secondsAfterLock: TimeInterval = 60) throws -> String? {
        try writeLines(rows, to: history)
        return antigravityReader(root: root, lock: lock, secondsAfterLock: secondsAfterLock)
            .details(at: lock)?.initialPrompt
    }
    let attributed = try historyRow("Second ask", at: 30, conversation: conversation)
    let laterAttributed = try historyRow("Third ask", at: 90, conversation: conversation)

    // The prompt that started the conversation was recorded without it, beside the lock.
    let started = try historyRow("Fix the\u{202E} flaky\nbuild", at: -0.4)
    var rows = [
        try historyRow("Older, unrelated", at: -60),
        try historyRow("/model", at: -0.5, type: "slash_command"),
        started,
        try historyRow("Another conversation", at: 10, conversation: UUID().uuidString),
        try historyRow("/clear", at: 20, conversation: conversation, type: "slash_command"),
        attributed, laterAttributed,
    ]
    #expect(try prompt(rows) == "Fix the flaky build")
    #expect(reader.details(at: lock)?.initialPrompt == "Fix the flaky build")

    // Until the window around the lock has passed, only an attributed prompt counts.
    #expect(try prompt(rows, secondsAfterLock: 1) == "Second ask")

    // Two unattributed prompts in the window cannot be told apart.
    rows.insert(try historyRow("Other pane's ask", at: 1.5), at: 3)
    #expect(try prompt(rows) == "Second ask")

    // Outside the window an unattributed prompt is someone else's.
    #expect(try prompt([try historyRow("Too early", at: -6), attributed]) == "Second ask")
    #expect(try prompt([try historyRow("Too late", at: 3), laterAttributed]) == "Third ask")
    #expect(try prompt([started]) == "Fix the flaky build")
    #expect(try prompt([try historyRow("/help", at: 0, type: "slash_command")]) == nil)
    #expect(try prompt(["not json", try row(["display": 3, "timestamp": 0])]) == nil)

    // A linked history file is not read.
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let linked = outside.appendingPathComponent("history.jsonl")
    try writeLines([attributed], to: linked)
    try FileManager.default.removeItem(at: history)
    try FileManager.default.createSymbolicLink(at: history, withDestinationURL: linked)
    #expect(reader.details(at: lock)?.initialPrompt == nil)
}

// MARK: Kiro CLI

private let kiroSession = "kiro_5c4b3a29-1807-4f6e-9d5c-4b3a29180716"
private let leaseToken = "lease-token-fixture-7f3a"

/// A lease as Kiro CLI writes it: the agent server's pid and its runtime parent's pid.
@discardableResult
private func writeLease(
    root: URL, session: String = kiroSession, pid: Int32 = 300, parentPid: Int32 = 200
) throws -> URL {
    let file = root.appendingPathComponent("session-leases/\(session).lease")
    try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let object: [String: Any] = [
        "v": 1, "pid": Int(pid), "parentPid": Int(parentPid), "instanceId": "i", "hostId": "h",
        "acquiredAt": 1_800_000_000_000, "token": leaseToken, "clientName": "kiro-cli",
    ]
    try JSONSerialization.data(withJSONObject: object).write(to: file)
    return file
}

@discardableResult
private func writeKiroSession(
    root: URL, workspace: String = "a1b2c3", session: String = kiroSession,
    fields: [String: Any] = [:], messages: [String]? = nil
) throws -> URL {
    let folder = root.appendingPathComponent("sessions/\(workspace)/\(session)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var object: [String: Any] = [
        "id": session, "title": "Fix login", "agentMode": "vibe", "autopilot": true,
        "status": "idle", "workspacePaths": ["/tmp/fixture"], "createdAt": "x",
        "_meta": ["kiro": ["executionTarget": ["kind": "local"]]],
    ]
    object.merge(fields) { $1 }
    try JSONSerialization.data(withJSONObject: object)
        .write(to: folder.appendingPathComponent("session.json"))
    if let messages {
        try writeLines(messages, to: folder.appendingPathComponent("messages.jsonl"))
    }
    return folder
}

private func kiroMessage(_ type: String, _ content: Any = "x") throws -> String {
    try row([
        "id": UUID().uuidString, "timestamp": 1_800_000_000_000,
        "payload": ["type": type, "content": content, "_meta": ["kiro": ["userMessageTag": "t"]]],
    ])
}

/// `kiro-cli` (100) runs `bun` (200), which runs the agent server (300), in a shell (50).
private let kiroProcesses = StubInspector(parents: [300: 200, 200: 100, 100: 50, 50: 40, 40: 1])

@Test func kiroReaderTiesAPaneThroughItsSessionLease() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = KiroSessionReader(root: root, inspector: kiroProcesses)
    #expect(reader.sessionLocation(forPID: 100) == nil)

    let lease = try writeLease(root: root)
    #expect(reader.sessionLocation(forPID: 100) == nil)
    let folder = try writeKiroSession(root: root)
    try writeKiroSession(root: root, session: "kiro_other")
    #expect(reader.sessionLocation(forPID: 100) == folder)
    #expect(reader.sessionLocation(forPID: 200) == folder)
    #expect(reader.sessionLocation(forPID: 300) == folder)
    // At most three parents above the runtime.
    #expect(reader.sessionLocation(forPID: 40) == folder)
    #expect(
        KiroSessionReader(
            root: root, inspector: StubInspector(parents: [200: 150, 150: 140, 140: 130, 130: 100])
        )
        .sessionLocation(forPID: 100) == nil)
    #expect(reader.sessionLocation(forPID: 999) == nil)
    #expect(reader.sessionLocation(forPID: 0) == nil)

    // The lease's secret never reaches the details.
    let details = try #require(reader.details(at: folder))
    #expect(!String(describing: details).contains(leaseToken))
    #expect(details.sessionID == kiroSession)

    // Two leases under one `kiro-cli`, which can host several sessions, cannot be told apart.
    try writeLease(root: root, session: "kiro_other", pid: 310, parentPid: 200)
    #expect(reader.sessionLocation(forPID: 100) == nil)
    #expect(reader.sessionLocation(forPID: 300) == folder)
    try FileManager.default.removeItem(at: lease.deletingLastPathComponent())

    // Badly named, oversized, or linked leases are ignored.
    try writeLease(root: root, session: "bad name")
    #expect(reader.sessionLocation(forPID: 100) == nil)
    let big = try writeLease(root: root)
    try (String(repeating: " ", count: KiroSessionReader.leaseLimit) + "{\"pid\":300}").write(
        to: big, atomically: true, encoding: .utf8)
    #expect(reader.sessionLocation(forPID: 300) == nil)
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let foreign = try writeLease(root: outside)
    try FileManager.default.removeItem(at: big)
    try FileManager.default.createSymbolicLink(at: big, withDestinationURL: foreign)
    #expect(reader.sessionLocation(forPID: 100) == nil)

    // The same session in two workspace folders, or behind a link, is not read.
    try FileManager.default.removeItem(at: big)
    try writeLease(root: root)
    try writeKiroSession(root: root, workspace: "d4e5f6")
    #expect(reader.sessionLocation(forPID: 100) == nil)
    try FileManager.default.removeItem(at: root.appendingPathComponent("sessions/d4e5f6"))
    try FileManager.default.createSymbolicLink(
        at: root.appendingPathComponent("sessions/linked"),
        withDestinationURL: root.appendingPathComponent("sessions/a1b2c3"))
    #expect(reader.sessionLocation(forPID: 100) == folder)
    #expect(
        reader.details(at: root.appendingPathComponent("sessions/linked/\(kiroSession)")) == nil)
}

@Test func kiroReaderReadsAgentModeTurnStateNameAndFirstPrompt() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = KiroSessionReader(root: root, inspector: kiroProcesses)
    let messages = [
        try kiroMessage("session_start"), try kiroMessage("session_metadata"),
        try kiroMessage("user", [["type": "text", "text": "Parts"]]),
        try kiroMessage("turn_start"), try kiroMessage("user", "Fix the\u{202E} flaky\nbuild"),
        try kiroMessage("assistant"), try kiroMessage("user", "Second"),
    ]
    var folder = try writeKiroSession(
        root: root, fields: ["agentMode": "plan", "status": "in_progress"], messages: messages)
    var details = try #require(reader.details(at: folder))
    #expect(details.mode == KiroAdapter.plan)
    #expect(details.isTurnActive == true)
    #expect(details.initialPrompt == "Fix the flaky build")
    #expect(details.name == nil)

    let cases: [([String: Any], AgentMode?, Bool?, String?)] = [
        (["agentMode": "spec", "status": "idle"], KiroAdapter.spec, false, nil),
        (["agentMode": "vibe", "status": "waiting_on_user"], nil, false, nil),
        (["agentMode": "autonomous", "status": "paused"], nil, nil, nil),
        (["agentMode": "kirocrew"], nil, false, nil),
        (["agentMode": "reviewer", "titleSetByUser": true], nil, false, "Fix login"),
        (["agentMode": "PLAN", "titleSetByUser": false], KiroAdapter.plan, false, nil),
    ]
    for (fields, mode, active, name) in cases {
        folder = try writeKiroSession(root: root, fields: fields)
        details = try #require(reader.details(at: folder))
        #expect(details.mode == mode, "\(fields)")
        // Every agent mode is a record of the mode, so one that maps to none claims none.
        #expect(details.recordsNoMode == (mode == nil), "\(fields)")
        #expect(details.isTurnActive == active, "\(fields)")
        #expect(details.name == name, "\(fields)")
    }
    // A session without an agent mode says nothing about it.
    folder = try writeKiroSession(root: root, fields: ["agentMode": NSNull()])
    #expect(reader.details(at: folder)?.recordsNoMode == false)

    // A pane launched with `chat -a` keeps Trust all tools while the session says `vibe`, and
    // the session's turn fills in the state when no report exists.
    folder = try writeKiroSession(root: root, fields: ["status": "in_progress"])
    #expect(reader.details(at: folder)?.recordsNoMode == true)
    var signals = PaneSignals(
        foregroundExecutable: "kiro-cli", foregroundPID: 100,
        foregroundArguments: ["kiro-cli", "chat", "-a"], session: reader.details(at: folder))
    var status = PaneStatus.resolve(signals, previous: nil, now: Date(timeIntervalSince1970: 0))
    #expect(status.mode == KiroAdapter.trustAllTools)
    #expect(status.phase == .working)
    #expect(status.detectedIntent == "Fix the flaky build")
    folder = try writeKiroSession(root: root, fields: ["agentMode": "plan"])
    signals.session = reader.details(at: folder)
    status = PaneStatus.resolve(signals, previous: nil, now: Date(timeIntervalSince1970: 0))
    #expect(status.mode == KiroAdapter.plan)
    #expect(status.agentLabel == "Kiro · Plan")

    // Oversized or linked session files are not read.
    let sessionFile = folder.appendingPathComponent("session.json")
    try (#"{"agentMode":"plan"}"# + String(repeating: " ", count: KiroSessionReader.sessionLimit))
        .write(to: sessionFile, atomically: true, encoding: .utf8)
    #expect(reader.details(at: folder) == nil)
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let foreign = try writeKiroSession(
        root: outside, fields: ["agentMode": "plan"], messages: messages)
    try FileManager.default.removeItem(at: sessionFile)
    try FileManager.default.createSymbolicLink(
        at: sessionFile, withDestinationURL: foreign.appendingPathComponent("session.json"))
    #expect(reader.details(at: folder) == nil)
    #expect(reader.defaultMode() == nil)
}

@Test func codexAntigravityAndKiroAdaptersReadTheirSessions() {
    #expect(CodexAdapter().makeSessionReader() is CodexSessionReader)
    #expect(AntigravityAdapter().makeSessionReader() is AntigravitySessionReader)
    #expect(KiroAdapter().makeSessionReader() is KiroSessionReader)
    #expect(GrokAdapter().makeSessionReader() is GrokSessionReader)
    #expect(MuseAdapter().makeSessionReader() is MuseSessionReader)
    // Antigravity CLI's and Grok Build's files record only the first prompt; the others follow
    // later changes.
    for kind in AgentKind.allCases {
        #expect(
            kind.adapter.makeSessionReader()?.followsChanges
                == ![.antigravity, .grok].contains(kind))
    }
    #expect(CodexAdapter().modes.contains(CodexAdapter.plan))
    #expect(KiroAdapter().modes.contains(KiroAdapter.plan))
    #expect(KiroAdapter.mode(agentMode: "spec") == KiroAdapter.spec)
    #expect(KiroAdapter.mode(agentMode: nil) == nil)
    // No launch flag selects Plan.
    #expect(CodexAdapter().launchMode(from: ["codex", "-a", "plan", "-s", "plan"]) == nil)
    #expect(KiroAdapter().launchMode(from: ["kiro-cli", "chat", "--mode", "plan"]) == nil)
}

// MARK: Grok Build

// The Grok Build fixtures follow the key names Grok Build 2.0.21 writes; every value is
// synthetic.

private let grokSession = "0193e9a0-1c2d-7e3f-8a4b-5c6d7e8f9a0b"
private let grokStart: UInt64 = 1_797_218_320_091_062
private let grokFolderName = "%2Ftmp%2Fottno%20fixture%2Fapp.v2"

private func writeActiveSessions(root: URL, _ entries: [[String: Any]]) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: entries)
        .write(to: root.appendingPathComponent("active_sessions.json"))
}

private func activeEntry(
    session: String = grokSession, pid: Int = 4242, start: UInt64? = grokStart,
    cwd: String = workingDirectory
) -> [String: Any] {
    var entry: [String: Any] = [
        "session_id": session, "pid": pid, "cwd": cwd, "opened_at": "2026-12-14T02:47:29Z",
    ]
    if let start { entry["pid_start"] = start }
    return entry
}

private func grokPrompt(
    _ prompt: String, session: String = grokSession, isBash: Bool = false
) throws -> String {
    try row([
        "timestamp": "2026-12-14T02:46:13.201553Z", "session_id": session, "prompt": prompt,
        "is_bash": isBash,
    ])
}

@discardableResult
private func writeGrokHistory(
    root: URL, folder: String = grokFolderName, _ rows: [String]
) throws -> URL {
    let file = root.appendingPathComponent("sessions/\(folder)/prompt_history.jsonl")
    try writeLines(rows, to: file)
    return file.deletingLastPathComponent()
}

@Test func grokReaderTiesAPaneThroughItsActiveSessionEntry() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try writeGrokHistory(root: root, [])
    try writeGrokHistory(root: root, folder: "%2Ftmp%2Fother", [])
    let other = "0193e9a0-1c2d-7e3f-8a4b-000000000002"
    func location(
        _ entries: [[String: Any]], starts: [Int32: UInt64] = [4242: grokStart],
        pid: Int32 = 4242
    ) throws -> URL? {
        try writeActiveSessions(root: root, entries)
        return GrokSessionReader(root: root, inspector: StubInspector(starts: starts))
            .sessionLocation(forPID: pid)
    }
    let own = folder.appendingPathComponent(grokSession)
    let entries = [activeEntry(), activeEntry(session: other, pid: 5151, cwd: "/tmp/other")]
    #expect(try location(entries)?.path == own.path)
    #expect(try location(entries, pid: 5151)?.lastPathComponent == other)
    // A recorded start that differs is an earlier process that had the same ID.
    #expect(try location(entries, starts: [4242: grokStart + 1]) == nil)
    // When either start is unknown, the process ID decides.
    #expect(try location(entries, starts: [:])?.path == own.path)
    #expect(try location([activeEntry(start: nil)])?.path == own.path)
    #expect(try location(entries, pid: 7) == nil)
    #expect(try location(entries, pid: 0) == nil)
    #expect(try location([activeEntry(), activeEntry(session: other)]) == nil)
    // Entries that cannot be used are skipped.
    let unusable: [[String: Any]] = [
        activeEntry(session: "../\(grokSession)"), activeEntry(cwd: "relative/app"),
        ["session_id": grokSession, "pid": "4242", "cwd": workingDirectory], ["pid": 4242],
    ]
    #expect(try location(unusable) == nil)
    #expect(try location(unusable + [activeEntry()])?.path == own.path)
    // A working folder with no history folder has no session to read.
    #expect(try location([activeEntry(cwd: "/tmp/elsewhere")]) == nil)
    try Data("not json".utf8).write(to: root.appendingPathComponent("active_sessions.json"))
    #expect(GrokSessionReader(root: root).sessionLocation(forPID: 4242) == nil)
}

@Test func grokReaderFindsShortenedFoldersByTheirCwdFile() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let long = "/tmp/" + String(repeating: "deep/", count: 60) + "app"
    let slug = try writeGrokHistory(root: root, folder: "deep-deep-deep-3f9a1c2b", [])
    try (long + "\n").write(
        to: slug.appendingPathComponent(".cwd"), atomically: true, encoding: .utf8)
    try writeActiveSessions(root: root, [activeEntry(cwd: long)])
    let reader = GrokSessionReader(root: root, inspector: StubInspector())
    #expect(
        reader.sessionLocation(forPID: 4242)?.path == slug.appendingPathComponent(grokSession).path)

    // A folder whose `.cwd` names another path is not the session's, whatever its name says.
    try writeActiveSessions(root: root, [activeEntry()])
    let encoded = try writeGrokHistory(root: root, [])
    try "/tmp/unrelated".write(
        to: encoded.appendingPathComponent(".cwd"), atomically: true, encoding: .utf8)
    #expect(reader.sessionLocation(forPID: 4242) == nil)
    // Two folders for one working folder tie the pane to neither.
    try FileManager.default.removeItem(at: encoded.appendingPathComponent(".cwd"))
    try workingDirectory.write(
        to: slug.appendingPathComponent(".cwd"), atomically: true, encoding: .utf8)
    #expect(reader.sessionLocation(forPID: 4242) == nil)
}

@Test func grokReaderTakesTheFirstPromptOfItsSessionOnly() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = try writeGrokHistory(
        root: root,
        [
            try grokPrompt("Another session's prompt", session: "0193e9a0-0000-7000-8000-0002"),
            try grokPrompt("/resume-claude 2e22df6f"), try grokPrompt("  /rename Release"),
            try grokPrompt("ls -la", isBash: true), "{not json", "",
            try grokPrompt("Fix the\u{202E} login\n\ntest"), try grokPrompt("A later prompt"),
        ])
    let reader = GrokSessionReader(root: root, inspector: StubInspector())
    let location = folder.appendingPathComponent(grokSession)
    let details = try #require(reader.details(at: location))
    #expect(details.sessionID == grokSession)
    #expect(details.initialPrompt == "Fix the login test")
    #expect(details.mode == nil)
    #expect(details.recordsNoMode == false)
    #expect(details.isTurnActive == nil)
    #expect(details.name == nil)
    #expect(reader.defaultMode() == nil)
    #expect(reader.followsChanges == false)

    // A session with no prompt yet has details without one.
    let fresh = folder.appendingPathComponent("0193e9a0-0000-7000-8000-000000000009")
    #expect(try #require(reader.details(at: fresh)).initialPrompt == nil)
    // Locations outside `sessions/`, or with a session ID that could name another file, give
    // nothing.
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    try writeLines(
        [try grokPrompt("Elsewhere")], to: outside.appendingPathComponent("x/prompt_history.jsonl"))
    #expect(reader.details(at: outside.appendingPathComponent("x/\(grokSession)")) == nil)
    #expect(reader.details(at: folder.appendingPathComponent("prompt_history.jsonl")) == nil)
    #expect(reader.details(at: root.appendingPathComponent("sessions/\(grokSession)")) == nil)
}

@Test func grokReaderNeverFollowsLinksAndBoundsItsReads() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let reader = GrokSessionReader(root: root, inspector: StubInspector())

    // A linked `active_sessions.json` is not opened.
    try writeActiveSessions(root: outside, [activeEntry()])
    try writeGrokHistory(root: root, [try grokPrompt("Fix the login test")])
    try FileManager.default.createSymbolicLink(
        at: root.appendingPathComponent("active_sessions.json"),
        withDestinationURL: outside.appendingPathComponent("active_sessions.json"))
    #expect(reader.sessionLocation(forPID: 4242) == nil)
    try FileManager.default.removeItem(at: root.appendingPathComponent("active_sessions.json"))

    // Neither is one larger than the limit.
    let padding = String(repeating: "x", count: GrokSessionReader.activeSessionsLimit)
    try writeActiveSessions(root: root, [activeEntry(), ["padding": padding]])
    #expect(reader.sessionLocation(forPID: 4242) == nil)
    try writeActiveSessions(root: root, [activeEntry()])
    #expect(reader.sessionLocation(forPID: 4242) != nil)

    // A linked history folder or history file is not read.
    let linkedFolder = try writeGrokHistory(
        root: outside, folder: "%2Ftmp%2Flinked", [try grokPrompt("Linked")])
    try FileManager.default.createSymbolicLink(
        at: root.appendingPathComponent("sessions/%2Ftmp%2Flinked"),
        withDestinationURL: linkedFolder)
    try writeActiveSessions(root: root, [activeEntry(cwd: "/tmp/linked")])
    #expect(reader.sessionLocation(forPID: 4242) == nil)
    let history = root.appendingPathComponent("sessions/\(grokFolderName)/prompt_history.jsonl")
    try FileManager.default.removeItem(at: history)
    try FileManager.default.createSymbolicLink(
        at: history, withDestinationURL: linkedFolder.appendingPathComponent("prompt_history.jsonl")
    )
    let location = root.appendingPathComponent("sessions/\(grokFolderName)/\(grokSession)")
    #expect(try #require(reader.details(at: location)).initialPrompt == nil)

    // Only the end of a long history is read.
    try FileManager.default.removeItem(at: history)
    let filler = try grokPrompt(
        String(repeating: "y", count: 1_000), session: "0193e9a0-0000-7000-8000-0002")
    let count = GrokSessionReader.historyLimit / filler.utf8.count + 1
    try writeLines(
        [try grokPrompt("Too early")] + Array(repeating: filler, count: count), to: history)
    #expect(try #require(reader.details(at: location)).initialPrompt == nil)
}

@Test func grokRootHonorsGrokHomeOnlyWhenAbsolute() {
    #expect(
        GrokSessionReader.defaultRoot(environment: ["GROK_HOME": "/opt/grok"]).path == "/opt/grok")
    #expect(
        GrokSessionReader.defaultRoot(environment: ["GROK_HOME": "relative"]).lastPathComponent
            == ".grok")
    #expect(GrokSessionReader.defaultRoot(environment: [:]).lastPathComponent == ".grok")
}

// MARK: Muse Code

// The Muse Code fixtures follow the record types and key names Muse Code 1.5.0 writes; every
// value is synthetic.

private let museSession = "01a28210-0000-7000-8000-00000000a001"

private func museLog(root: URL, session: String = museSession, day: String = "16") -> URL {
    root.appendingPathComponent("sessions/2026/12/\(day)/\(session)/session.jsonl")
}

private func museRecord(
    _ type: String, _ payload: [String: Any], session: String = museSession
) -> [String: Any] {
    [
        "schema_version": 1, "id": UUID().uuidString.lowercased(),
        "stream": ["kind": "session", "id": session], "sequence": 1,
        "recorded_at": 1_797_478_436_567_600, "record_type": "event", "durability": "durable",
        "causation_id": NSNull(), "payload_type": type, "payload_schema_version": 1,
        "payload": payload,
    ]
}

/// A profile change as Muse writes it: a transaction frame whose children are records written
/// as JSON text. `id` nil is a profile made of launch overrides.
private func museProfile(
    _ id: String?, cause: String = "launch_cli", session: String = museSession
) throws -> String {
    let source: [String: Any] =
        id.map { ["kind": "built_in", "id": $0, "display_name": $0] }
        ?? ["kind": "launch_overrides", "id": NSNull(), "display_name": "Launch overrides"]
    let children = [
        museRecord(
            "runtime.session.permission_format_declared", ["format": "profile_v1"],
            session: session),
        museRecord(
            "runtime.session.permission_profile_committed",
            [
                "cause": cause, "source": source, "permission_epoch": 1,
                "resolved_snapshot": ["approval": "on_request", "reviewer": "auto_review"],
            ], session: session),
    ]
    return try row([
        "retained_frame": "session_permission_transaction", "frame_schema_version": 1,
        "outer_log_ordinal": 1, "transaction_id": "t",
        "children": try children.enumerated().map { index, child in
            ["child_index": index, "record_json": try row(child)]
        },
        "content_sha256": "sha256:0",
    ])
}

private func museRun(
    _ event: [String: Any], run: String = "run-1", session: String = museSession
) throws -> String {
    try row(
        museRecord(
            "runtime.session", ["kind": "run", "run_id": run, "event": event], session: session))
}

private func musePrompt(
    _ prompt: String, run: String = "run-1", session: String = museSession
) throws -> String {
    try museRun(["kind": "started", "prompt": prompt], run: run, session: session)
}

private func museName(_ name: String, source: String) throws -> String {
    try row(
        museRecord(
            "session.name.changed",
            [
                "new_name": name, "previous_name": NSNull(), "session_id": museSession,
                "source": source,
            ]))
}

/// Rows a session starts with: the launch profile, its process facts, and the name Muse picks.
private func museStartRows(profile: String? = ":auto-review") throws -> [String] {
    [
        try museProfile(profile, cause: "new_session_default"),
        try row(
            museRecord(
                "runtime.session.route_facts",
                ["kind": "route_facts", "record": ["cwd": "/tmp/fixture", "pid": 4242]])),
        try museName("red-canes", source: "automatic"),
    ]
}

private func museReader(root: URL, log: URL) -> MuseSessionReader {
    MuseSessionReader(
        root: root, inspector: StubInspector(openFiles: [4242: ["/dev/ttys004", openPath(log)]]))
}

@Test func museReaderTiesAPaneToTheOneSessionLogItHoldsOpen() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let log = museLog(root: root)
    let second = museLog(root: root, session: "01a28210-0000-7000-8000-00000000a002")
    let foreign = museLog(root: outside)
    let registry = root.appendingPathComponent("runtime/muse/sessions/\(museSession).json")
    let lock = log.deletingLastPathComponent().appendingPathComponent(".session.lock")
    let shallow = root.appendingPathComponent("sessions/2026/12/session.jsonl")
    let undated = root.appendingPathComponent("sessions/2026/12/xx/\(museSession)/session.jsonl")
    let unsafe = root.appendingPathComponent("sessions/2026/12/16/a.b/session.jsonl")
    for file in [log, second, foreign, registry, lock, shallow, undated, unsafe] {
        try writeLines(try museStartRows(), to: file)
    }
    func location(_ paths: [String]?) -> URL? {
        let inspector = StubInspector(openFiles: paths.map { [4242: $0] } ?? [:])
        return MuseSessionReader(root: root, inspector: inspector).sessionLocation(forPID: 4242)
    }

    #expect(
        location([openPath(registry), openPath(log), openPath(lock), "/dev/null"])?.path
            == openPath(log))
    #expect(location([openPath(log), openPath(log)])?.path == openPath(log))
    #expect(location(nil) == nil)
    #expect(location([]) == nil)
    // The registry of running sessions can outlive its process, so it never ties a pane.
    #expect(location([openPath(registry), openPath(lock)]) == nil)
    #expect(location([openPath(log), openPath(second)]) == nil)
    #expect(location([openPath(foreign)]) == nil)
    #expect(location([openPath(shallow)]) == nil)
    #expect(location([openPath(undated)]) == nil)
    #expect(location([openPath(unsafe)]) == nil)
    let reader = museReader(root: root, log: log)
    #expect(reader.sessionLocation(forPID: 999) == nil)
    #expect(reader.sessionLocation(forPID: 0) == nil)

    // A linked log, or a log reached through a linked folder, is not read.
    let linked = museLog(root: root, session: "01a28210-0000-7000-8000-00000000a003")
    try FileManager.default.createDirectory(
        at: linked.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: foreign)
    #expect(location([openPath(linked)]) == nil)
    let linkedSession = root.appendingPathComponent(
        "sessions/2026/12/16/01a28210-0000-7000-8000-00000000a004")
    try FileManager.default.createSymbolicLink(
        at: linkedSession, withDestinationURL: foreign.deletingLastPathComponent())
    #expect(location([openPath(linkedSession) + "/session.jsonl"]) == nil)
    #expect(reader.details(at: foreign) == nil)
    #expect(reader.details(at: registry) == nil)
}

@Test func museReaderTakesTheFirstPromptOfARunItKept() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let log = museLog(root: root)
    var rows = try museStartRows()
    rows += [
        try musePrompt("Another session's prompt", session: "01a28210-0000-7000-8000-0000000b"),
        // Stopped before any output, so Muse put the prompt back in the composer.
        try musePrompt("Too soon", run: "run-1"),
        try museRun(["kind": "run_retracted", "reason": "no_output_interrupt_restore"]),
        try row(
            museRecord(
                "user_shell.command",
                ["kind": "user_shell_command", "record": ["command_text": "ls -la"]])),
        try row(
            museRecord(
                "command.invoked", ["kind": "command_invoked", "record": ["command": "/name"]])),
        try musePrompt("  /review", run: "run-2"),
        try museRun(["kind": "started", "task_id": "task-1"], run: "run-3"),
        "{not json", "",
        try musePrompt("Fix the\u{202E} login\n\ntest", run: "run-3"),
        try musePrompt("A later prompt", run: "run-4"),
    ]
    try writeLines(rows, to: log)
    let reader = museReader(root: root, log: log)
    let location = try #require(reader.sessionLocation(forPID: 4242))
    let details = try #require(reader.details(at: location))
    #expect(details.sessionID == museSession)
    #expect(details.initialPrompt == "Fix the login test")
    #expect(details.isTurnActive == nil)
    #expect(reader.defaultMode() == nil)
    #expect(reader.followsChanges)

    // A session with no prompt yet has details without one.
    try writeLines(try museStartRows(), to: log)
    let fresh = try #require(reader.details(at: location))
    #expect(fresh.initialPrompt == nil)
    #expect(fresh.mode == MuseAdapter.autoReview)
}

@Test func museReaderFollowsTheLatestProfileAndANameTheOperatorGave() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let log = museLog(root: root)
    var rows = try museStartRows() + [try musePrompt("Fix the login test")]
    try writeLines(rows, to: log)
    let reader = museReader(root: root, log: log)
    func details() throws -> AgentSessionDetails { try #require(reader.details(at: log)) }

    // Muse names every session itself; that name is not shown.
    #expect(try details().mode == MuseAdapter.autoReview)
    #expect(try details().recordsNoMode == false)
    #expect(try details().name == nil)

    for (id, mode) in [
        (":unrestricted", MuseAdapter.yolo), (":read-only", MuseAdapter.readOnly),
        (":ask-me", MuseAdapter.askMe),
    ] {
        rows.append(try museProfile(id, cause: "live_picker"))
        try writeLines(rows, to: log)
        #expect(try details().mode == mode)
    }

    // `/rename` records the operator as the source.
    rows.append(try museName("release\u{202E} prep", source: "user"))
    try writeLines(rows, to: log)
    #expect(try details().name == "release prep")
    #expect(try details().mode == MuseAdapter.askMe)

    // A profile of launch overrides, or one an administrator defines, claims no mode.
    rows.append(try museProfile(nil, cause: "launch_overrides"))
    try writeLines(rows, to: log)
    #expect(try details().mode == nil)
    #expect(try details().recordsNoMode)
    rows.append(try museProfile(":team-policy"))
    try writeLines(rows, to: log)
    #expect(try details().recordsNoMode)

    // Another stream's records, and frames without the session's own records, are ignored.
    rows.append(try museProfile(":unrestricted", session: "01a28210-0000-7000-8000-0000000b"))
    rows.append(
        try row([
            "retained_frame": "session_permission_transaction",
            "children": [["child_index": 0, "record_json": "{not json"]],
        ]))
    rows.append(
        try row(
            museRecord(
                "session.name.changed", ["new_name": "Elsewhere", "source": "user"],
                session: "01a28210-0000-7000-8000-0000000b")))
    try writeLines(rows, to: log)
    #expect(try details().recordsNoMode)
    #expect(try details().name == "release prep")

    // A record outside a frame counts too, and a later automatic name hides the operator's.
    rows.append(
        try row(
            museRecord(
                "runtime.session.permission_profile_committed",
                ["source": ["kind": "built_in", "id": ":auto-review"]])))
    rows.append(try museName("red-canes", source: "automatic"))
    try writeLines(rows, to: log)
    #expect(try details().mode == MuseAdapter.autoReview)
    #expect(try details().name == nil)
}

@Test func museReaderBoundsItsReadsOfLongLogs() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let log = museLog(root: root)
    let reader = museReader(root: root, log: log)
    let filler = try row(
        museRecord(
            "runtime.session",
            [
                "kind": "run",
                "event": ["kind": "output", "chunk": String(repeating: "y", count: 4_000)],
            ]
        ))
    func write(fillerBytes: Int, after start: [String]) throws {
        let count = fillerBytes / (filler.utf8.count + 1) + 1
        try writeLines(start + Array(repeating: filler, count: count), to: log)
    }
    let start =
        try museStartRows(profile: ":ask-me") + [
            try museName("release-prep", source: "user"), try musePrompt("Fix the login test"),
        ]

    // When the end and the head together cover the log, the head's records are the latest.
    try write(fillerBytes: MuseSessionReader.searchLimit, after: start)
    let covered = try #require(reader.details(at: log))
    #expect(covered.initialPrompt == "Fix the login test")
    #expect(covered.mode == MuseAdapter.askMe)
    #expect(covered.name == "release-prep")

    // Past that, a record could have come between them, so nothing is claimed.
    try write(
        fillerBytes: MuseSessionReader.searchLimit + MuseSessionReader.headLimit, after: start)
    let long = try #require(reader.details(at: log))
    #expect(long.initialPrompt == "Fix the login test")
    #expect(long.mode == nil)
    #expect(long.recordsNoMode == false)
    #expect(long.name == nil)

    // A prompt past the head is not found.
    try write(fillerBytes: MuseSessionReader.headLimit, after: try museStartRows())
    try (try musePrompt("Too late") + "\n").appendLine(to: log)
    #expect(try #require(reader.details(at: log)).initialPrompt == nil)
}

@Test func museRootHonorsXDGDataHomeOnlyWhenAbsolute() {
    #expect(
        MuseSessionReader.defaultRoot(environment: ["XDG_DATA_HOME": "/opt/data"]).path
            == "/opt/data/muse")
    let relative = MuseSessionReader.defaultRoot(environment: ["XDG_DATA_HOME": "data"])
    #expect(relative.path.hasSuffix("/.local/share/muse"))
    #expect(MuseSessionReader.defaultRoot(environment: [:]).path.hasSuffix("/.local/share/muse"))
}

extension String {
    fileprivate func appendLine(to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(utf8))
    }
}

// MARK: OpenCode

@Test func openCodeReaderReadsOnlyTheAutoAcceptSetting() throws {
    let root = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: root) }
    let reader = OpenCodeSettingsReader(configFolder: root)
    let settings = root.appendingPathComponent("cli.json")
    #expect(reader.defaultMode() == nil)

    let auto = OpenCodeAdapter.autoAccept
    let cases: [(String, AgentMode?)] = [
        (#"{"session":{"permissions":"autoaccept"},"tabs":{"mode":"auto"}}"#, auto),
        // OpenCode writes the file with two-space indents and accepts comments and trailing
        // commas in it.
        (
            "{\n  // edited by hand\n  \"session\": { \"permissions\": \"autoaccept\", },\n}\n",
            auto
        ),
        (#"{"session":{"permissions":"prompt"}}"#, nil),
        (#"{"session":{"permissions":"AutoAccept"}}"#, nil),
        (#"{"session":{"permissions":true}}"#, nil),
        (#"{"session":"autoaccept"}"#, nil),
        (#"{"permissions":"autoaccept"}"#, nil),
        ("not json", nil),
    ]
    for (text, expected) in cases {
        try text.write(to: settings, atomically: true, encoding: .utf8)
        #expect(reader.defaultMode() == expected, "\(text)")
    }

    // An oversized or linked settings file is not read.
    let padding = String(repeating: " ", count: OpenCodeSettingsReader.settingsLimit)
    try (#"{"session":{"permissions":"autoaccept"}"# + padding + "}").write(
        to: settings, atomically: true, encoding: .utf8)
    #expect(reader.defaultMode() == nil)
    let outside = try temporaryRoot()
    defer { try? FileManager.default.removeItem(at: outside) }
    let linked = outside.appendingPathComponent("cli.json")
    try #"{"session":{"permissions":"autoaccept"}}"#.write(
        to: linked, atomically: true, encoding: .utf8)
    try FileManager.default.removeItem(at: settings)
    try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: linked)
    #expect(reader.defaultMode() == nil)

    // Nothing ties an OpenCode session to a pane's process.
    #expect(reader.sessionLocation(forPID: getpid()) == nil)
    #expect(reader.details(at: settings) == nil)
    #expect(OpenCodeAdapter().makeSessionReader() is OpenCodeSettingsReader)
}

@Test func openCodeConfigFolderFollowsOpenCodesVariablesWhenAbsolute() {
    func folder(_ environment: [String: String]) -> String {
        OpenCodeSettingsReader.defaultConfigFolder(environment: environment).path
    }
    let standard = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/opencode").path
    #expect(folder([:]) == standard)
    #expect(folder(["XDG_CONFIG_HOME": "/opt/config"]) == "/opt/config/opencode")
    #expect(folder(["XDG_CONFIG_HOME": "relative"]) == standard)
    #expect(
        folder(["OPENCODE_CONFIG_DIR": "/opt/opencode", "XDG_CONFIG_HOME": "/opt/config"])
            == "/opt/opencode")
    #expect(
        folder(["OPENCODE_CONFIG_DIR": "relative", "XDG_CONFIG_HOME": "/opt/config"])
            == "/opt/config/opencode")
}
