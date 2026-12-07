import Foundation

/// Read-only, best-effort access to Copilot CLI's local session files. The format is not
/// documented, so every field is optional and malformed input is ignored. Only the files of the
/// session owned by a pane's own Copilot process are ever opened.
public struct CopilotSessionReader: Sendable {
    public static let headLimit = 1_048_576
    public static let tailLimit = 262_144
    public static let maximumDirectories = 20_000

    public let root: URL

    public init(root: URL = CopilotSessionReader.defaultRoot()) {
        self.root = root
    }

    public static func defaultRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let home = environment["COPILOT_HOME"], home.hasPrefix("/") {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".copilot", isDirectory: true)
    }

    private var sessionState: URL {
        root.appendingPathComponent("session-state", isDirectory: true)
    }

    /// Copilot keeps `inuse.<pid>.lock` in a session directory for as long as its process owns
    /// that session, which ties a pane's foreground PID to one session.
    public func sessionDirectory(forPID pid: Int32) -> URL? {
        let lockName = "inuse.\(pid).lock"
        guard
            let names = try? FileManager.default.contentsOfDirectory(atPath: sessionState.path)
        else { return nil }
        var newest: (url: URL, date: Date)?
        for name in names.prefix(Self.maximumDirectories) {
            let directory = sessionState.appendingPathComponent(name, isDirectory: true)
            let lock = directory.appendingPathComponent(lockName)
            guard
                let values = try? lock.resourceValues(forKeys: [
                    .isRegularFileKey, .contentModificationDateKey,
                ]), values.isRegularFile == true
            else { continue }
            let date = values.contentModificationDate ?? .distantPast
            if newest == nil || date > newest!.date { newest = (directory, date) }
        }
        return newest?.url
    }

    public func details(in directory: URL) -> AgentSessionDetails? {
        let sessionID = directory.lastPathComponent
        guard !sessionID.isEmpty, sessionID.count <= 128 else { return nil }
        var details = AgentSessionDetails(sessionID: sessionID)

        if let workspace = readRegularFile(
            directory.appendingPathComponent("workspace.yaml"), head: 16_384)
        {
            let fields = Self.parseWorkspaceYAML(workspace)
            let userNamed = fields["user_named"]?.lowercased() == "true"
            if let name = fields["name"], userNamed {
                details.name = UntrustedText.sanitize(name, limit: UntrustedText.titleLimit)
            }
        }

        let events = directory.appendingPathComponent("events.jsonl")
        if let head = readRegularFile(events, head: Self.headLimit) {
            details.initialPrompt = Self.firstUserMessage(inHead: head)
        }
        if let tail = readRegularFile(events, tail: Self.tailLimit) {
            let state = Self.latestState(inTail: tail)
            details.mode = state.mode
            details.isTurnActive = state.isTurnActive
        }
        return details
    }

    /// Mode Copilot starts in when no flag is given (`defaultMode` in `settings.json`).
    public func defaultMode() -> AgentMode? {
        let file = root.appendingPathComponent("settings.json")
        guard let data = readRegularFile(file, head: 262_144),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let value = object["defaultMode"] as? String
        else { return nil }
        return CopilotAdapter.mode(reported: value)
    }

    // MARK: Parsing

    static func parseWorkspaceYAML(_ data: Data) -> [String: String] {
        guard let text = String(data: data, encoding: .utf8) else { return [:] }
        var fields: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" "), !line.hasPrefix("-")
            else { continue }
            let key = String(line[..<colon])
            var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, first == "\"" || first == "'",
                value.last == first
            {
                value = String(value.dropFirst().dropLast())
            }
            fields[key] = value
        }
        return fields
    }

    static func firstUserMessage(inHead data: Data) -> String? {
        for object in jsonLines(in: data, dropFirstPartialLine: false) {
            guard object["type"] as? String == "user.message",
                let payload = object["data"] as? [String: Any],
                let content = payload["content"] as? String
            else { continue }
            if let prompt = UntrustedText.sanitize(content, limit: UntrustedText.promptLimit) {
                return prompt
            }
        }
        return nil
    }

    static func latestState(inTail data: Data) -> (mode: AgentMode?, isTurnActive: Bool?) {
        var mode: AgentMode?
        var isTurnActive: Bool?
        for object in jsonLines(in: data, dropFirstPartialLine: true) {
            guard let type = object["type"] as? String else { continue }
            let payload = object["data"] as? [String: Any]
            switch type {
            case "assistant.turn_start":
                isTurnActive = true
                if let reported = CopilotAdapter.mode(reported: payload?["agentMode"] as? String) {
                    mode = reported
                }
            case "assistant.turn_end", "abort", "session.shutdown":
                isTurnActive = false
            case "session.mode_changed":
                if let reported = CopilotAdapter.mode(reported: payload?["newMode"] as? String) {
                    mode = reported
                }
            default:
                break
            }
        }
        return (mode, isTurnActive)
    }

    private static func jsonLines(
        in data: Data, dropFirstPartialLine: Bool
    ) -> [[String: Any]] {
        var lines = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true)
        if dropFirstPartialLine, !lines.isEmpty { lines.removeFirst() }
        return lines.compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any]
        }
    }

    // MARK: Bounded reads

    private func readRegularFile(_ url: URL, head limit: Int) -> Data? {
        guard isRegularFile(url), let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }

    private func readRegularFile(_ url: URL, tail limit: Int) -> Data? {
        guard isRegularFile(url), let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(limit) ? size - UInt64(limit) : 0
        guard (try? handle.seek(toOffset: start)) != nil else { return nil }
        guard let data = try? handle.readToEnd() else { return nil }
        // A tail that starts mid-file begins with a partial line, which the parser drops.
        return start == 0 ? Data("\n".utf8) + data : data
    }

    private func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }
}

extension CopilotSessionReader: AgentSessionReader {
    public func sessionLocation(forPID pid: Int32) -> URL? {
        sessionDirectory(forPID: pid)
    }

    public func details(at location: URL) -> AgentSessionDetails? {
        details(in: location)
    }
}
