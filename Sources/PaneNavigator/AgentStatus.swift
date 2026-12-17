import Foundation

/// The agent CLIs the navigator understands. Each one is described by an adapter; this is the
/// only place that lists them.
public enum AgentKind: String, Equatable, Sendable, CaseIterable {
    case copilot
    case claude
    case codex
    case antigravity
    case kiro
    case opencode
    case grok
    case muse

    public var adapter: any AgentAdapter {
        switch self {
        case .copilot: CopilotAdapter()
        case .claude: ClaudeCodeAdapter()
        case .codex: CodexAdapter()
        case .antigravity: AntigravityAdapter()
        case .kiro: KiroAdapter()
        case .opencode: OpenCodeAdapter()
        case .grok: GrokAdapter()
        case .muse: MuseAdapter()
        }
    }

    public var displayName: String { adapter.displayName }

    public init?(reportedApp: String?) {
        guard let kind = AgentRegistry.kind(reportedApp: reportedApp) else { return nil }
        self = kind
    }

    /// Whether the executable is an agent or a runtime that can host one, so its arguments
    /// are worth inspecting.
    public static func mayLaunch(executable: String?) -> Bool {
        AgentRegistry.mayLaunch(executable: executable)
    }

    /// Recognizes the agent from the foreground executable, including when a JavaScript runtime
    /// hosts it (for example an npm install of the Copilot CLI).
    public init?(executable: String?, arguments: [String] = []) {
        guard let kind = AgentRegistry.kind(executable: executable, arguments: arguments) else {
            return nil
        }
        self = kind
    }
}

public enum AgentPhase: String, Equatable, Sendable {
    case idle
    case working
    case needsInput
    case done
    case error
}

public enum AttentionReason: String, Equatable, Sendable {
    case permission
    case question
    case auth
    /// The agent is waiting, and its signal does not say for what.
    case unspecified
}

/// How much an agent may do before it asks. Every agent's own modes map onto these levels, so
/// a card reads the same whichever agent runs in the pane.
public enum AgentModeLevel: String, Equatable, Sendable, CaseIterable {
    case askFirst
    case plan
    case autoEdit
    case autonomous
    case unrestricted

    public var displayName: String {
        switch self {
        case .askFirst: "Ask first"
        case .plan: "Plan"
        case .autoEdit: "Auto-edit"
        case .autonomous: "Autonomous"
        case .unrestricted: "Unrestricted"
        }
    }
}

/// One of an agent's modes: the shared level it maps to and what the agent itself calls it.
public struct AgentMode: Equatable, Sendable {
    public var level: AgentModeLevel
    public var nativeName: String

    public init(level: AgentModeLevel, nativeName: String) {
        self.level = level
        self.nativeName = nativeName
    }

    /// The shared level's name.
    public var displayName: String { level.displayName }

    /// The longest of an agent's own mode names that the pane header and card show. Longer
    /// names, such as Codex's approval and sandbox pairs, describe a mode rather than name it.
    public static let shortNameLimit = 16

    /// The words the pane header and card show: the agent's own name for the mode when it has
    /// at most `shortNameLimit` characters, as in "Autopilot", and the shared level otherwise.
    /// The level's symbol beside it shows the level either way.
    public var shortName: String {
        nativeName.count <= Self.shortNameLimit ? nativeName : displayName
    }

    /// The agent's own name for the mode, when it says more than the shared label.
    public var nativeDetail: String? {
        nativeName.caseInsensitiveCompare(displayName) == .orderedSame ? nil : nativeName
    }

    /// The shared label followed by the agent's own name, as in "Autonomous (Autopilot)".
    public var detailedName: String {
        nativeDetail.map { "\(displayName) (\($0))" } ?? displayName
    }
}

/// Where a status came from, so the interface never overstates certainty.
public enum StatusSource: String, Equatable, Sendable {
    case terminalProtocol
    case terminalTitle
    case sessionFile
    case process
}

/// A status record the program itself reported over the terminal (OSC 7501).
public struct ReportedProgramStatus: Equatable, Sendable {
    public enum State: String, Equatable, Sendable {
        case idle, working, done, blocked, error
    }

    public enum Kind: String, Equatable, Sendable {
        case permission, question, auth
    }

    public var app: String?
    public var state: State
    public var kind: Kind?
    public var title: String?
    public var message: String?
    public var progress: Int?

    public init(
        app: String?, state: State, kind: Kind? = nil, title: String? = nil,
        message: String? = nil, progress: Int? = nil
    ) {
        self.app = app
        self.state = state
        self.kind = kind
        self.title = title
        self.message = message
        self.progress = progress
    }

    /// When several records exist, the one the operator most needs to see wins.
    public var priority: Int {
        switch state {
        case .blocked: 4
        case .error: 3
        case .working: 2
        case .done: 1
        case .idle: 0
        }
    }
}
