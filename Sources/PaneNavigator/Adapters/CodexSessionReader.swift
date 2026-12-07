import Foundation

/// Read-only, best-effort access to Codex's local session files. The format is not documented,
/// so every field is optional and malformed input is ignored. Codex writes no process ID into
/// its rollout files, so a pane's Codex process is tied to the one rollout file it holds open;
/// only that file is ever read. Codex's SQLite databases are never opened.
public struct CodexSessionReader: Sendable {
    public static let headLimit = 1_048_576
    /// The rollout is searched for the latest turn state and mode from its end, this many bytes
    /// at a time and at most `stateSearchLimit` bytes in all, so a long turn does not hide the
    /// records written when it started.
    public static let tailLimit = 262_144
    public static let stateSearchLimit = 4_194_304
    public static let configLimit = 262_144

    /// Text that starts context blocks Codex adds as user messages, which are not prompts.
    static let contextPrefixes = ["<environment_context", "<user_instructions"]

    public let root: URL
    let inspector: any ProcessInspecting

    public init(
        root: URL = CodexSessionReader.defaultRoot(),
        inspector: any ProcessInspecting = SystemProcessInspector()
    ) {
        self.root = root
        self.inspector = inspector
    }

    /// `CODEX_HOME` when it is an absolute path, otherwise `~/.codex`.
    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let home = environment["CODEX_HOME"], home.hasPrefix("/") {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
    }

    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }

    /// The one rollout file under `sessions/` that the process holds open. None, or more than
    /// one, gives nil.
    public func rolloutFile(forPID pid: Int32) -> URL? {
        guard pid > 0, let paths = inspector.openFilePaths(pid: pid) else { return nil }
        var found: Set<URL> = []
        for path in paths {
            guard let file = rollout(at: URL(fileURLWithPath: path)) else { continue }
            found.insert(file)
            if found.count > 1 { return nil }
        }
        return found.first
    }

    /// The file, by the path the system reports for it, when it is a regular file named
    /// `rollout-*.jsonl` inside a real `sessions/` folder.
    func rollout(at file: URL) -> URL? {
        let name = file.lastPathComponent
        guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl"),
            SessionFiles.isDirectory(sessions)
        else { return nil }
        // Resolving the folder's links places the file where it really is.
        let folder = SessionFiles.resolvedPath(file.deletingLastPathComponent())
        let sessionsPath = SessionFiles.resolvedPath(sessions)
        guard SessionFiles.components(of: folder + "/" + name, below: sessionsPath) != nil
        else { return nil }
        let resolved = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(name)
        return SessionFiles.isRegularFile(resolved) ? resolved : nil
    }

    public func details(atRollout location: URL) -> AgentSessionDetails? {
        guard let file = rollout(at: location) else { return nil }
        let head = SessionFiles.readHead(file, limit: Self.headLimit) ?? Data()
        guard let sessionID = Self.sessionID(inHead: head) ?? Self.sessionID(fileName: file)
        else { return nil }
        var details = AgentSessionDetails(sessionID: sessionID)
        details.initialPrompt = Self.firstUserMessage(inHead: head)
        let state = Self.latestState(inRollout: file)
        details.mode = state.mode
        details.recordsNoMode = state.recordsNoMode
        details.isTurnActive = state.isTurnActive
        return details
    }

    /// Mode Codex starts in when no flag is given: the top-level `approval_policy`,
    /// `sandbox_mode`, and `approvals_reviewer` in `config.toml`. A top-level `profile` may
    /// replace them, so none is claimed while one is set.
    public func defaultMode() -> AgentMode? {
        let file = root.appendingPathComponent("config.toml")
        guard let data = SessionFiles.readWhole(file, limit: Self.configLimit),
            let text = String(data: data, encoding: .utf8)
        else { return nil }
        let keys = Self.topLevelStrings(inTOML: text)
        guard keys["profile"] == nil else { return nil }
        return CodexAdapter.mode(
            approvalPolicy: keys["approval_policy"], sandbox: keys["sandbox_mode"],
            reviewer: keys["approvals_reviewer"])
    }

    // MARK: Parsing

    static func sessionID(inHead data: Data) -> String? {
        for object in SessionFiles.jsonObjects(
            in: data, dropFirstPartialLine: false, containing: ["session_meta"])
        where object["type"] as? String == "session_meta" {
            let payload = object["payload"] as? [String: Any]
            if let id = payload?["id"] as? String, SessionFiles.isIdentifier(id) { return id }
        }
        return nil
    }

    /// The thread ID that ends a rollout file's name: `rollout-<time>-<uuid>.jsonl`.
    static func sessionID(fileName file: URL) -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        guard name.utf16.count >= 36 else { return nil }
        let candidate = String(name.suffix(36))
        return UUID(uuidString: candidate) == nil ? nil : candidate
    }

    /// The first prompt from an `event_msg`: an `item_completed` `UserMessage` item (current
    /// format) or a `user_message` (older format). `response_item` rows with the user role also
    /// carry instructions and environment context, so they are never used.
    static func firstUserMessage(inHead data: Data) -> String? {
        for object in SessionFiles.jsonObjects(
            in: data, dropFirstPartialLine: false, containing: ["UserMessage", "user_message"])
        {
            guard object["type"] as? String == "event_msg",
                let payload = object["payload"] as? [String: Any],
                let text = userText(inEvent: payload)
            else { continue }
            let start = text.drop(while: \.isWhitespace)
            if contextPrefixes.contains(where: { start.hasPrefix($0) }) { continue }
            if let prompt = UntrustedText.sanitize(text, limit: UntrustedText.promptLimit) {
                return prompt
            }
        }
        return nil
    }

    private static func userText(inEvent payload: [String: Any]) -> String? {
        switch payload["type"] as? String {
        case "item_completed":
            guard let item = payload["item"] as? [String: Any],
                item["type"] as? String == "UserMessage",
                let content = item["content"] as? [Any]
            else { return nil }
            var texts: [String] = []
            for case let part as [String: Any] in content where part["type"] as? String == "text" {
                if let text = part["text"] as? String { texts.append(text) }
            }
            return texts.isEmpty ? nil : texts.joined(separator: "\n")
        case "user_message":
            // Older versions tag context they send as a user message with another `kind`.
            if let kind = payload["kind"] as? String, kind != "plain" { return nil }
            return payload["message"] as? String
        default:
            return nil
        }
    }

    /// Turn state and mode from the latest records, searched from the end of the rollout. Plan
    /// comes from the latest collaboration mode; otherwise the latest `turn_context` approval
    /// policy, sandbox, and reviewer give the mode.
    static func latestState(inRollout file: URL) -> LatestState {
        var state = LatestState()
        SessionFiles.forEachJSONObjectFromEnd(
            of: file, chunk: tailLimit, limit: stateSearchLimit, containing: LatestState.markers
        ) { state.take($0) }
        return state
    }

    /// The latest turn state and mode, gathered from records taken newest first.
    struct LatestState {
        static let markers = ["task_", "turn_", "collaboration_mode", "thread_settings_applied"]

        private(set) var isTurnActive: Bool?
        private var collaborationMode: String?
        private var approvalMode: AgentMode?
        private var foundTurnContext = false
        private var foundTurnStart = false

        private var isPlan: Bool { collaborationMode?.lowercased() == "plan" }
        var mode: AgentMode? { isPlan ? CodexAdapter.plan : approvalMode }
        /// A collaboration mode or a turn context was found, so a nil mode is a claim of none.
        var recordsNoMode: Bool {
            mode == nil && (collaborationMode != nil || foundTurnContext)
        }

        /// Older records can still change the result until the turn state, the approvals, and
        /// the collaboration mode are known. A turn's `task_started` records the collaboration
        /// mode the turn started in when the format has one, so the search also ends there.
        private var isSettled: Bool {
            isTurnActive != nil && (isPlan || foundTurnContext)
                && (collaborationMode != nil || foundTurnStart)
        }

        /// Takes the next older record and returns whether still older ones are needed.
        mutating func take(_ object: [String: Any]) -> Bool {
            guard let payload = object["payload"] as? [String: Any] else { return !isSettled }
            switch object["type"] as? String {
            case "turn_context":
                if collaborationMode == nil {
                    collaborationMode = Self.collaborationModeName(payload["collaboration_mode"])
                }
                if !foundTurnContext {
                    foundTurnContext = true
                    approvalMode = CodexAdapter.mode(
                        approvalPolicy: payload["approval_policy"] as? String,
                        sandbox: (payload["sandbox_policy"] as? [String: Any])?["type"]
                            as? String,
                        reviewer: payload["approvals_reviewer"] as? String)
                }
            case "event_msg":
                switch payload["type"] as? String {
                case "task_started":
                    if isTurnActive == nil { isTurnActive = true }
                    if collaborationMode == nil {
                        collaborationMode = payload["collaboration_mode_kind"] as? String
                    }
                    foundTurnStart = true
                case "task_complete", "turn_aborted":
                    if isTurnActive == nil { isTurnActive = false }
                case "thread_settings_applied":
                    if collaborationMode == nil {
                        let settings = payload["thread_settings"] as? [String: Any]
                        collaborationMode = Self.collaborationModeName(
                            settings?["collaboration_mode"])
                    }
                default:
                    break
                }
            default:
                break
            }
            return !isSettled
        }

        private static func collaborationModeName(_ value: Any?) -> String? {
            (value as? [String: Any])?["mode"] as? String
        }
    }

    /// Values of bare top-level keys: lines before the first table header. A plain string,
    /// `key = "value"` or `key = 'value'` with an optional trailing comment, gives its text;
    /// any other value gives an empty string, so the key still counts as set.
    static func topLevelStrings(inTOML text: String) -> [String: String] {
        var values: [String: String] = [:]
        var openMultilineQuote: String?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            // Lines inside a multi-line string are its text, not keys.
            if let quote = openMultilineQuote {
                if line.contains(quote) { openMultilineQuote = nil }
                continue
            }
            if line.hasPrefix("[") { break }
            guard !line.hasPrefix("#"), let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            guard SessionFiles.isIdentifier(key, allowingUnderscore: true) else { continue }
            let rest = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let quote = ["\"\"\"", "'''"].first(where: { rest.hasPrefix($0) }) {
                if !rest.dropFirst(3).contains(quote) { openMultilineQuote = quote }
                values[key] = ""
                continue
            }
            values[key] = plainString(rest) ?? ""
        }
        return values
    }

    private static func plainString(_ text: String) -> String? {
        guard let quote = text.first, quote == "\"" || quote == "'" else { return nil }
        let body = text.dropFirst()
        guard let end = body.firstIndex(of: quote) else { return nil }
        let value = body[..<end]
        let after = body[body.index(after: end)...].trimmingCharacters(in: .whitespaces)
        guard !value.contains("\\"), after.isEmpty || after.hasPrefix("#") else { return nil }
        return String(value)
    }
}

extension CodexSessionReader: AgentSessionReader {
    public func sessionLocation(forPID pid: Int32) -> URL? {
        rolloutFile(forPID: pid)
    }

    public func details(at location: URL) -> AgentSessionDetails? {
        details(atRollout: location)
    }
}
