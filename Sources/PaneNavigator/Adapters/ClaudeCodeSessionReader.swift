import Foundation

/// Read-only, best-effort access to Claude Code's local session files. The format is not
/// documented, so every field is optional and malformed input is ignored. Claude Code writes
/// `sessions/<pid>.json` when it starts, which ties a pane's own Claude process to one session;
/// only that session's files are ever opened, and the secret `.key` file beside it never is.
public struct ClaudeCodeSessionReader: Sendable {
    public static let pidFileLimit = 65_536
    public static let headLimit = 1_048_576
    /// The transcript is searched for the latest mode from its end, this many bytes at a time
    /// and at most `modeSearchLimit` bytes in all, so a long turn does not hide the mode it
    /// started in.
    public static let tailLimit = 262_144
    public static let modeSearchLimit = 4_194_304
    public static let settingsLimit = 262_144
    public static let maximumProjects = 2_000

    /// Text that starts the rows Claude Code writes for local commands before a prompt.
    static let harnessPrefixes = [
        "<local-command-caveat", "<command-name", "<local-command-stdout",
    ]

    public let root: URL

    public init(root: URL = ClaudeCodeSessionReader.defaultRoot()) {
        self.root = root
    }

    /// `CLAUDE_CONFIG_DIR` when it is an absolute path, otherwise `~/.claude`.
    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let directory = environment["CLAUDE_CONFIG_DIR"], directory.hasPrefix("/") {
            return URL(fileURLWithPath: directory, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
    }

    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    private var projects: URL { root.appendingPathComponent("projects", isDirectory: true) }

    /// The process's `sessions/<pid>.json`, when the `pid` it records is that process.
    public func pidFile(forPID pid: Int32) -> URL? {
        guard pid > 0, SessionFiles.isDirectory(sessions) else { return nil }
        let file = sessions.appendingPathComponent("\(pid).json")
        guard let record = readPIDFile(file), record.pid == pid else { return nil }
        return file
    }

    /// The pid file is read again every time, because the transcript it points to appears only
    /// once the session has something to record.
    public func details(atPIDFile file: URL) -> AgentSessionDetails? {
        guard let record = readPIDFile(file), file.lastPathComponent == "\(record.pid).json"
        else { return nil }
        var details = AgentSessionDetails(sessionID: record.sessionID)
        guard
            let transcript = transcript(
                sessionID: record.sessionID, workingDirectory: record.workingDirectory)
        else { return details }
        if let head = SessionFiles.readHead(transcript, limit: Self.headLimit) {
            details.initialPrompt = Self.firstTypedPrompt(inHead: head)
        }
        details.mode = Self.latestMode(inTranscript: transcript)
        return details
    }

    /// Mode Claude Code starts in when no flag is given (`permissions.defaultMode` in
    /// `settings.json`).
    public func defaultMode() -> AgentMode? {
        let file = root.appendingPathComponent("settings.json")
        guard let data = SessionFiles.readWhole(file, limit: Self.settingsLimit),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let permissions = object["permissions"] as? [String: Any]
        else { return nil }
        return ClaudeCodeAdapter.mode(recorded: permissions["defaultMode"] as? String)
    }

    // MARK: Locating files

    struct PIDRecord: Equatable {
        var pid: Int32
        var sessionID: String
        var workingDirectory: String?
    }

    private func readPIDFile(_ file: URL) -> PIDRecord? {
        guard let data = SessionFiles.readWhole(file, limit: Self.pidFileLimit),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return Self.parsePIDRecord(object)
    }

    static func parsePIDRecord(_ object: [String: Any]) -> PIDRecord? {
        guard let number = object["pid"] as? Int, let pid = Int32(exactly: number), pid > 0,
            let sessionID = object["sessionId"] as? String, isSessionID(sessionID)
        else { return nil }
        let directory = (object["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return PIDRecord(pid: pid, sessionID: sessionID, workingDirectory: directory)
    }

    /// Session IDs become file names, so only ASCII letters, digits, and `-` are accepted.
    static func isSessionID(_ value: String) -> Bool {
        !value.isEmpty && value.utf16.count <= 128
            && value.utf16.allSatisfy { isASCIIAlphanumeric($0) || $0 == 0x2D }
    }

    /// Claude Code names a project's folder after its working directory, with every character
    /// other than an ASCII letter or digit replaced by `-`.
    static func projectFolderName(forWorkingDirectory path: String) -> String {
        String(decoding: path.utf16.map { isASCIIAlphanumeric($0) ? $0 : 0x2D }, as: UTF16.self)
    }

    private static func isASCIIAlphanumeric(_ unit: UTF16.CodeUnit) -> Bool {
        (0x30...0x39).contains(unit) || (0x41...0x5A).contains(unit)
            || (0x61...0x7A).contains(unit)
    }

    /// `projects/<folder>/<session>.jsonl`, in the folder named after the working directory or,
    /// when that has no such file (a long or differently encoded path), the only folder that has
    /// it. A session found in two folders cannot be told apart, so neither is read.
    func transcript(sessionID: String, workingDirectory: String?) -> URL? {
        guard SessionFiles.isDirectory(projects) else { return nil }
        let fileName = "\(sessionID).jsonl"
        if let workingDirectory {
            let folder = Self.projectFolderName(forWorkingDirectory: workingDirectory)
            if folder.utf8.count <= 255, let found = transcript(named: fileName, in: folder) {
                return found
            }
        }
        var match: URL?
        for folder in SessionFiles.names(in: projects, limit: Self.maximumProjects) {
            guard let found = transcript(named: fileName, in: folder) else { continue }
            if match != nil { return nil }
            match = found
        }
        return match
    }

    private func transcript(named fileName: String, in folder: String) -> URL? {
        let directory = projects.appendingPathComponent(folder, isDirectory: true)
        let file = directory.appendingPathComponent(fileName)
        guard SessionFiles.isRegularFile(file), SessionFiles.isDirectory(directory) else {
            return nil
        }
        return file
    }

    // MARK: Parsing

    static func firstTypedPrompt(inHead data: Data) -> String? {
        for object in SessionFiles.jsonObjects(in: data, dropFirstPartialLine: false) {
            guard let text = typedPrompt(in: object) else { continue }
            if let prompt = UntrustedText.sanitize(text, limit: UntrustedText.promptLimit) {
                return prompt
            }
        }
        return nil
    }

    /// The text of a `user` row the operator typed. Rows for local commands, tool results,
    /// meta rows, and a subagent's (sidechain) rows give nil.
    static func typedPrompt(in object: [String: Any]) -> String? {
        guard object["type"] as? String == "user", object["isMeta"] as? Bool != true,
            object["isSidechain"] as? Bool != true,
            let message = object["message"] as? [String: Any]
        else { return nil }
        let text: String
        let isPlainString: Bool
        switch message["content"] {
        case let string as String:
            text = string
            isPlainString = true
        case let parts as [Any]:
            var texts: [String] = []
            for case let part as [String: Any] in parts {
                switch part["type"] as? String {
                case "tool_result": return nil
                case "text": if let value = part["text"] as? String { texts.append(value) }
                default: break
                }
            }
            guard !texts.isEmpty else { return nil }
            text = texts.joined(separator: "\n")
            isPlainString = false
        default:
            return nil
        }
        let start = text.drop(while: \.isWhitespace)
        if harnessPrefixes.contains(where: { start.hasPrefix($0) }) { return nil }

        let origin = (object["origin"] as? [String: Any])?["kind"] as? String
        let turnOrigin = object["turnOrigin"] as? String
        if origin != nil || turnOrigin != nil {
            return origin == "human" || turnOrigin == "human" ? text : nil
        }
        // Rows without either field are typed only when they do not start with a tag.
        return isPlainString && start.hasPrefix("<") ? nil : text
    }

    /// The latest known `permissionMode`, from `permission-mode` rows (written when the session
    /// starts and after each turn) and the operator's own rows, searched from the end of the
    /// transcript. Unknown values are passed over.
    static func latestMode(inTranscript file: URL) -> AgentMode? {
        var mode: AgentMode?
        SessionFiles.forEachJSONObjectFromEnd(
            of: file, chunk: tailLimit, limit: modeSearchLimit, containing: ["permissionMode"]
        ) { object in
            mode = recordedMode(in: object)
            return mode == nil
        }
        return mode
    }

    static func recordedMode(in object: [String: Any]) -> AgentMode? {
        let recorded: String?
        switch object["type"] as? String {
        case "permission-mode":
            recorded = object["permissionMode"] as? String
        case "user":
            recorded = typedPrompt(in: object) == nil ? nil : object["permissionMode"] as? String
        default:
            recorded = nil
        }
        return ClaudeCodeAdapter.mode(recorded: recorded)
    }
}

extension ClaudeCodeSessionReader: AgentSessionReader {
    public func sessionLocation(forPID pid: Int32) -> URL? {
        pidFile(forPID: pid)
    }

    public func details(at location: URL) -> AgentSessionDetails? {
        details(atPIDFile: location)
    }
}
