import Foundation

/// Facts about an agent session recovered from its local files.
public struct AgentSessionDetails: Equatable, Sendable {
    public var sessionID: String
    public var name: String?
    public var initialPrompt: String?
    public var mode: AgentMode?
    /// Whether the read found the latest record of the mode and that record claims none (as a
    /// Kiro CLI `vibe` session does). A nil `mode` without it means the read did not reach such
    /// a record, so the mode read earlier for the same session still holds.
    public var recordsNoMode: Bool
    public var isTurnActive: Bool?

    public init(
        sessionID: String, name: String? = nil, initialPrompt: String? = nil,
        mode: AgentMode? = nil, recordsNoMode: Bool = false, isTurnActive: Bool? = nil
    ) {
        self.sessionID = sessionID
        self.name = name
        self.initialPrompt = initialPrompt
        self.mode = mode
        self.recordsNoMode = recordsNoMode
        self.isTurnActive = isTurnActive
    }
}

/// Read-only access to one agent's local session files. Implementations open regular files
/// only, never follow symbolic links, bound every read, and tolerate formats they do not know.
public protocol AgentSessionReader: Sendable {
    /// The session owned by the process, or nil when it cannot be tied to exactly one session.
    func sessionLocation(forPID pid: Int32) -> URL?

    func details(at location: URL) -> AgentSessionDetails?

    /// The mode the agent starts in when its command line does not say.
    func defaultMode() -> AgentMode?

    /// Whether a session's files record anything that changes after its first prompt (mode,
    /// turn state, or name). A reader that supplies only the first prompt returns false, and
    /// the session is not read again once that prompt is known.
    var followsChanges: Bool { get }
}

extension AgentSessionReader {
    public var followsChanges: Bool { true }
}
