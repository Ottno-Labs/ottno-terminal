import Foundation

/// Read-only, best-effort access to Grok Build's plain-text session files. The format is not
/// documented, so every field is optional and malformed input is ignored. `active_sessions.json`
/// lists each running interface's process ID and start time, its session, and its working
/// folder; a pane's process is tied to the one entry with its ID and start time. Prompts come
/// from `sessions/<folder>/prompt_history.jsonl`, where the folder is the working folder,
/// percent-encoded. The sessions themselves are SQLite databases and are never opened, and
/// neither is anything else in the folder: no credentials, sockets, locks, or settings.
public struct GrokSessionReader: Sendable {
    public static let activeSessionsLimit = 262_144
    public static let historyLimit = 1_048_576
    public static let cwdFileLimit = 4_096
    public static let maximumFolders = 1_000

    public let root: URL
    let inspector: any ProcessInspecting

    public init(
        root: URL = GrokSessionReader.defaultRoot(),
        inspector: any ProcessInspecting = SystemProcessInspector()
    ) {
        self.root = root
        self.inspector = inspector
    }

    /// `GROK_HOME` when it is an absolute path, otherwise `~/.grok`.
    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let home = environment["GROK_HOME"], home.hasPrefix("/") {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".grok", isDirectory: true)
    }

    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }

    /// What an entry of `active_sessions.json` says, keeping only what ties it to a process.
    struct ActiveSession: Equatable {
        var sessionID: String
        var pid: Int32
        var start: UInt64?
        var workingDirectory: String
    }

    /// The location of the one session the process runs: its history folder followed by the
    /// session ID. No entry, or more than one, or no history folder, gives nil.
    public func sessionLocation(forPID pid: Int32) -> URL? {
        guard pid > 0,
            let data = SessionFiles.readWhole(
                root.appendingPathComponent("active_sessions.json"),
                limit: Self.activeSessionsLimit)
        else { return nil }
        let started = inspector.startTime(of: pid)
        let matches = Self.activeSessions(in: data).filter { entry in
            guard entry.pid == pid else { return false }
            // A recorded start that differs belongs to an earlier process with the same ID.
            if let recorded = entry.start, let started { return recorded == started }
            return true
        }
        guard matches.count == 1, let entry = matches.first,
            let folder = historyFolder(forWorkingDirectory: entry.workingDirectory)
        else { return nil }
        return folder.appendingPathComponent(entry.sessionID)
    }

    /// The folder under `sessions/` for the working folder: the one whose name percent-decodes
    /// to it, or, for a name Grok shortened, whose `.cwd` file holds it. Exactly one must match.
    func historyFolder(forWorkingDirectory directory: String) -> URL? {
        var match: URL?
        for name in SessionFiles.names(in: sessions, limit: Self.maximumFolders) {
            let folder = sessions.appendingPathComponent(name, isDirectory: true)
            guard SessionFiles.isDirectory(folder) else { continue }
            let recorded: String?
            if let data = SessionFiles.readWhole(
                folder.appendingPathComponent(".cwd"), limit: Self.cwdFileLimit)
            {
                recorded = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .newlines)
            } else {
                recorded = name.removingPercentEncoding
            }
            guard recorded == directory else { continue }
            if match != nil { return nil }
            match = folder
        }
        return match
    }

    public func details(atLocation location: URL) -> AgentSessionDetails? {
        let sessionID = location.lastPathComponent
        let folder = location.deletingLastPathComponent()
        guard SessionFiles.isIdentifier(sessionID), SessionFiles.isDirectory(folder),
            SessionFiles.resolvedPath(folder.deletingLastPathComponent())
                == SessionFiles.resolvedPath(sessions)
        else { return nil }
        var details = AgentSessionDetails(sessionID: sessionID)
        if let tail = SessionFiles.readTail(
            folder.appendingPathComponent("prompt_history.jsonl"), limit: Self.historyLimit)
        {
            details.initialPrompt = Self.firstPrompt(inTail: tail, sessionID: sessionID)
        }
        return details
    }

    // MARK: Parsing

    /// Entries with a usable session ID, process ID, and absolute working folder. Only those
    /// fields and the start time are taken.
    static func activeSessions(in data: Data) -> [ActiveSession] {
        guard let entries = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
            return []
        }
        return entries.compactMap { value in
            guard let entry = value as? [String: Any],
                let sessionID = entry["session_id"] as? String,
                SessionFiles.isIdentifier(sessionID),
                let pidNumber = entry["pid"] as? NSNumber,
                let pid = Int32(exactly: pidNumber.int64Value), pid > 0,
                pidNumber.doubleValue == Double(pid),
                let directory = entry["cwd"] as? String, directory.hasPrefix("/")
            else { return nil }
            let start = (entry["pid_start"] as? NSNumber).flatMap { number -> UInt64? in
                let value = number.int64Value
                return value > 0 && number.doubleValue == Double(value) ? UInt64(value) : nil
            }
            return ActiveSession(
                sessionID: sessionID, pid: pid, start: start, workingDirectory: directory)
        }
    }

    /// The first prompt recorded for the session. Shell commands typed after `!` and slash
    /// commands are not prompts.
    static func firstPrompt(inTail data: Data, sessionID: String) -> String? {
        for object in SessionFiles.jsonObjects(
            in: data, dropFirstPartialLine: true, containing: [sessionID])
        {
            guard object["session_id"] as? String == sessionID,
                object["is_bash"] as? Bool != true,
                let prompt = object["prompt"] as? String,
                !prompt.trimmingCharacters(in: .whitespaces).hasPrefix("/")
            else { continue }
            if let text = UntrustedText.sanitize(prompt, limit: UntrustedText.promptLimit) {
                return text
            }
        }
        return nil
    }
}

extension GrokSessionReader: AgentSessionReader {
    public func details(at location: URL) -> AgentSessionDetails? {
        details(atLocation: location)
    }

    /// Grok's starting mode comes from several settings files, an administrator's
    /// requirements, and its servers, so no default mode is claimed.
    public func defaultMode() -> AgentMode? { nil }

    /// Only the first prompt is read, so once it is known the history is not read again.
    public var followsChanges: Bool { false }
}
