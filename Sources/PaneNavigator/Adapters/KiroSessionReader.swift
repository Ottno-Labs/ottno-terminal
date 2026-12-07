import Foundation

/// Read-only, best-effort access to Kiro CLI's local session files. The format is not
/// documented, so every field is optional and malformed input is ignored. Kiro CLI stamps each
/// live session's lease with the process IDs of its agent server and that server's parent, the
/// bundled runtime that `kiro-cli` runs; a pane's `kiro-cli` is tied to the one lease whose
/// process is the pane's own or descends from it. Only `pid` and `parentPid` are taken from a
/// lease. Its `token` is a secret and is never kept or shown.
public struct KiroSessionReader: Sendable {
    public static let leaseLimit = 16_384
    public static let sessionLimit = 262_144
    public static let headLimit = 1_048_576
    public static let maximumLeases = 1_000
    public static let maximumWorkspaces = 1_000
    /// How many parents above a lease's `parentPid` may lead to the pane's process.
    public static let maximumAncestorHops = 3

    public let root: URL
    let inspector: any ProcessInspecting

    public init(
        root: URL = KiroSessionReader.defaultRoot(),
        inspector: any ProcessInspecting = SystemProcessInspector()
    ) {
        self.root = root
        self.inspector = inspector
    }

    /// `~/.kiro`. Neither `kiro-cli --help` nor the documentation names a variable that moves
    /// it.
    public static func defaultRoot() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".kiro", isDirectory: true)
    }

    private var leases: URL { root.appendingPathComponent("session-leases", isDirectory: true) }
    private var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }

    /// The folder of the one session whose lease belongs to the process. No lease, or more
    /// than one (one Kiro CLI process can host several sessions), gives nil.
    public func sessionFolder(forPID pid: Int32) -> URL? {
        guard pid > 0 else { return nil }
        var match: String?
        for name in SessionFiles.names(in: leases, limit: Self.maximumLeases) {
            guard name.hasSuffix(".lease") else { continue }
            let sessionID = String(name.dropLast(".lease".count))
            guard SessionFiles.isIdentifier(sessionID, allowingUnderscore: true),
                let lease = readLease(leases.appendingPathComponent(name)),
                belongs(lease, to: pid)
            else { continue }
            if match != nil { return nil }
            match = sessionID
        }
        return match.flatMap(sessionFolder(sessionID:))
    }

    struct Lease: Decodable, Equatable {
        var pid: Int32?
        var parentPid: Int32?
    }

    /// Decodes only the two process IDs, so the lease's other fields are never kept.
    private func readLease(_ file: URL) -> Lease? {
        guard let data = SessionFiles.readWhole(file, limit: Self.leaseLimit) else { return nil }
        return try? JSONDecoder().decode(Lease.self, from: data)
    }

    func belongs(_ lease: Lease, to pid: Int32) -> Bool {
        if lease.pid == pid { return true }
        guard var ancestor = lease.parentPid, ancestor > 1 else { return false }
        var hops = 0
        while ancestor != pid {
            guard hops < Self.maximumAncestorHops, let parent = inspector.parentPID(of: ancestor),
                parent > 1
            else { return false }
            ancestor = parent
            hops += 1
        }
        return true
    }

    /// `sessions/<workspace>/<session>/`, found in exactly one workspace folder.
    func sessionFolder(sessionID: String) -> URL? {
        var match: URL?
        for workspace in SessionFiles.names(in: sessions, limit: Self.maximumWorkspaces) {
            let workspaceFolder = sessions.appendingPathComponent(workspace, isDirectory: true)
            let folder = workspaceFolder.appendingPathComponent(sessionID, isDirectory: true)
            guard SessionFiles.isDirectory(workspaceFolder), SessionFiles.isDirectory(folder),
                SessionFiles.isRegularFile(folder.appendingPathComponent("session.json"))
            else { continue }
            if match != nil { return nil }
            match = folder
        }
        return match
    }

    public func details(inSessionFolder folder: URL) -> AgentSessionDetails? {
        let sessionID = folder.lastPathComponent
        guard SessionFiles.isIdentifier(sessionID, allowingUnderscore: true),
            SessionFiles.isDirectory(folder),
            SessionFiles.isDirectory(folder.deletingLastPathComponent()),
            let data = SessionFiles.readWhole(
                folder.appendingPathComponent("session.json"), limit: Self.sessionLimit),
            let session = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        var details = Self.details(sessionID: sessionID, session: session)
        if let head = SessionFiles.readHead(
            folder.appendingPathComponent("messages.jsonl"), limit: Self.headLimit)
        {
            details.initialPrompt = Self.firstUserMessage(inHead: head)
        }
        return details
    }

    // MARK: Parsing

    /// Plan and Spec are the only agent modes taken from a session. Others, such as `vibe` or a
    /// custom agent, say nothing about approvals and would hide what the launch flags claim.
    static func details(sessionID: String, session: [String: Any]) -> AgentSessionDetails {
        var details = AgentSessionDetails(sessionID: sessionID)
        if session["titleSetByUser"] as? Bool == true, let title = session["title"] as? String {
            details.name = UntrustedText.sanitize(title, limit: UntrustedText.titleLimit)
        }
        let agentMode = session["agentMode"] as? String
        details.mode = KiroAdapter.mode(agentMode: agentMode)
        details.recordsNoMode = agentMode != nil && details.mode == nil
        switch session["status"] as? String {
        case "in_progress": details.isTurnActive = true
        case "idle", "waiting_on_user": details.isTurnActive = false
        default: break
        }
        return details
    }

    static func firstUserMessage(inHead data: Data) -> String? {
        for object in SessionFiles.jsonObjects(
            in: data, dropFirstPartialLine: false, containing: ["\"user\""])
        {
            guard let payload = object["payload"] as? [String: Any],
                payload["type"] as? String == "user",
                let content = payload["content"] as? String
            else { continue }
            if let prompt = UntrustedText.sanitize(content, limit: UntrustedText.promptLimit) {
                return prompt
            }
        }
        return nil
    }
}

extension KiroSessionReader: AgentSessionReader {
    public func sessionLocation(forPID pid: Int32) -> URL? {
        sessionFolder(forPID: pid)
    }

    public func details(at location: URL) -> AgentSessionDetails? {
        details(inSessionFolder: location)
    }

    /// The default agent can come from `kiro-cli agent set-default` or `chat.defaultAgent`,
    /// which are not read, so no default mode is claimed.
    public func defaultMode() -> AgentMode? { nil }
}
