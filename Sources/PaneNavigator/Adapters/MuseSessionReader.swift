import Foundation

/// Read-only, best-effort access to Muse Code's session logs. The format is not documented, so
/// every field is optional and malformed input is ignored. A running interface holds its own
/// `sessions/<year>/<month>/<day>/<session>/session.jsonl` open, so a pane's process is tied to
/// the one session log it holds open; only that file is ever read. The log supplies the first
/// prompt, a name the operator gave the session, and the latest permission profile. Muse's
/// SQLite session index, its registry of running sessions, sockets, locks, settings, and
/// credentials are never opened.
public struct MuseSessionReader: Sendable {
    public static let headLimit = 1_048_576
    /// The log is searched for the latest profile and name from its end, this many bytes at a
    /// time and at most `searchLimit` bytes in all, so a long turn does not hide them.
    public static let tailLimit = 262_144
    public static let searchLimit = 4_194_304

    /// Text that appears only on the lines that record a profile or a name.
    static let latestMarkers = ["permission_profile_committed", "session.name.changed"]
    /// Text that appears only on the lines that start or retract a run.
    static let promptMarkers = ["\"prompt\":", "\"run_retracted\""]

    public let root: URL
    let inspector: any ProcessInspecting

    public init(
        root: URL = MuseSessionReader.defaultRoot(),
        inspector: any ProcessInspecting = SystemProcessInspector()
    ) {
        self.root = root
        self.inspector = inspector
    }

    /// `$XDG_DATA_HOME/muse` when `XDG_DATA_HOME` is an absolute path, otherwise
    /// `~/.local/share/muse`.
    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let data = environment["XDG_DATA_HOME"], data.hasPrefix("/") {
            return URL(fileURLWithPath: data, isDirectory: true)
                .appendingPathComponent("muse", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/share/muse", isDirectory: true)
    }

    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }

    /// The one session log under `sessions/` that the process holds open. None, or more than
    /// one, gives nil.
    public func sessionLocation(forPID pid: Int32) -> URL? {
        guard pid > 0, let paths = inspector.openFilePaths(pid: pid) else { return nil }
        var found: Set<URL> = []
        for path in paths {
            guard let file = sessionLog(at: URL(fileURLWithPath: path)) else { continue }
            found.insert(file)
            if found.count > 1 { return nil }
        }
        return found.first
    }

    /// The file, by the path the system reports for it, when it is a regular file named
    /// `session.jsonl` in a session's folder: `sessions/<year>/<month>/<day>/<session>/`.
    func sessionLog(at file: URL) -> URL? {
        guard file.lastPathComponent == "session.jsonl", SessionFiles.isDirectory(sessions)
        else { return nil }
        // Resolving the folder's links places the file where it really is.
        let folder = SessionFiles.resolvedPath(file.deletingLastPathComponent())
        guard
            let parts = SessionFiles.components(
                of: folder + "/session.jsonl", below: SessionFiles.resolvedPath(sessions)),
            parts.count == 5,
            parts[0..<3].allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
            SessionFiles.isIdentifier(parts[3])
        else { return nil }
        let resolved = URL(fileURLWithPath: folder, isDirectory: true)
            .appendingPathComponent("session.jsonl")
        return SessionFiles.isRegularFile(resolved) ? resolved : nil
    }

    public func details(atLog location: URL) -> AgentSessionDetails? {
        guard let file = sessionLog(at: location) else { return nil }
        let sessionID = file.deletingLastPathComponent().lastPathComponent
        var details = AgentSessionDetails(sessionID: sessionID)
        let head = SessionFiles.readHead(file, limit: Self.headLimit) ?? Data()
        details.initialPrompt = Self.firstPrompt(inHead: head, sessionID: sessionID)
        let latest = Self.latestRecords(inLog: file, head: head, sessionID: sessionID)
        details.mode = latest.mode
        details.recordsNoMode = latest.modeFound && latest.mode == nil
        details.name = latest.name
        return details
    }

    // MARK: Parsing

    /// The prompt of the session's first run. A run Muse retracted, as when the operator stops
    /// it before any output and the prompt returns to the composer, does not count, and neither
    /// does text that starts with `/`. A `!` shell command starts no run.
    static func firstPrompt(inHead data: Data, sessionID: String) -> String? {
        var prompts: [(run: String, text: String)] = []
        var retracted: Set<String> = []
        for object in SessionFiles.jsonObjects(
            in: data, dropFirstPartialLine: false, containing: promptMarkers)
        {
            guard isOwnRecord(object, sessionID: sessionID),
                object["payload_type"] as? String == "runtime.session",
                let payload = object["payload"] as? [String: Any],
                payload["kind"] as? String == "run",
                let run = payload["run_id"] as? String,
                let event = payload["event"] as? [String: Any]
            else { continue }
            switch event["kind"] as? String {
            case "started":
                if let text = event["prompt"] as? String { prompts.append((run, text)) }
            case "run_retracted":
                retracted.insert(run)
            default:
                break
            }
        }
        for prompt in prompts where !retracted.contains(prompt.run) {
            guard !prompt.text.drop(while: \.isWhitespace).hasPrefix("/") else { continue }
            if let text = UntrustedText.sanitize(prompt.text, limit: UntrustedText.promptLimit) {
                return text
            }
        }
        return nil
    }

    /// The latest permission profile and session name the log records.
    struct LatestRecords: Equatable {
        var mode: AgentMode?
        var modeFound = false
        var name: String?
        var nameFound = false

        var isComplete: Bool { modeFound && nameFound }

        /// Takes what the record says about a field not found yet. Records come newest first.
        mutating func take(_ record: [String: Any]) {
            let payload = record["payload"] as? [String: Any]
            switch record["payload_type"] as? String {
            case "runtime.session.permission_profile_committed" where !modeFound:
                modeFound = true
                mode = MuseSessionReader.mode(committed: payload)
            case "session.name.changed" where !nameFound:
                nameFound = true
                // Muse names every session itself; only a name the operator gave is shown.
                name =
                    payload?["source"] as? String == "user"
                    ? UntrustedText.sanitize(
                        payload?["new_name"] as? String, limit: UntrustedText.titleLimit)
                    : nil
            default:
                break
            }
        }
    }

    /// Searches back from the end of the log. When that search ends before the start of the
    /// log, the head is searched too, but only when the two together cover the whole log, so
    /// a record found there is the latest.
    static func latestRecords(inLog file: URL, head: Data, sessionID: String) -> LatestRecords {
        var latest = LatestRecords()
        SessionFiles.forEachJSONObjectFromEnd(
            of: file, chunk: tailLimit, limit: searchLimit, containing: latestMarkers
        ) { object in
            for record in records(in: object, sessionID: sessionID).reversed() {
                latest.take(record)
            }
            return !latest.isComplete
        }
        guard !latest.isComplete,
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
            size <= headLimit + searchLimit
        else { return latest }
        let lines = Array(
            SessionFiles.jsonObjects(
                in: head, dropFirstPartialLine: false, containing: latestMarkers))
        for object in lines.reversed() {
            for record in records(in: object, sessionID: sessionID).reversed() {
                latest.take(record)
            }
            if latest.isComplete { break }
        }
        return latest
    }

    /// The session's own records on one line. Muse writes a profile change as a transaction
    /// frame whose children carry each record as JSON text, so a frame is unwrapped one level.
    static func records(in object: [String: Any], sessionID: String) -> [[String: Any]] {
        guard let children = object["children"] as? [Any] else {
            return isOwnRecord(object, sessionID: sessionID) ? [object] : []
        }
        return children.compactMap { value in
            guard let child = value as? [String: Any],
                let text = child["record_json"] as? String,
                let record = (try? JSONSerialization.jsonObject(with: Data(text.utf8)))
                    as? [String: Any],
                isOwnRecord(record, sessionID: sessionID)
            else { return nil }
            return record
        }
    }

    /// Whether the record belongs to the session's own stream.
    static func isOwnRecord(_ record: [String: Any], sessionID: String) -> Bool {
        guard let stream = record["stream"] as? [String: Any] else { return false }
        return stream["kind"] as? String == "session" && stream["id"] as? String == sessionID
    }

    /// The mode of a committed profile: one of Muse's four built-in profiles, by its ID. Launch
    /// overrides and profiles an administrator defines claim no mode.
    static func mode(committed payload: [String: Any]?) -> AgentMode? {
        guard let source = payload?["source"] as? [String: Any],
            source["kind"] as? String == "built_in",
            let id = source["id"] as? String
        else { return nil }
        return MuseAdapter.mode(profile: id)
    }
}

extension MuseSessionReader: AgentSessionReader {
    public func details(at location: URL) -> AgentSessionDetails? {
        details(atLog: location)
    }

    /// Muse's starting profile comes from its settings or an administrator's policy, and the
    /// session log records the one in force from the start, so no default is claimed.
    public func defaultMode() -> AgentMode? { nil }
}
