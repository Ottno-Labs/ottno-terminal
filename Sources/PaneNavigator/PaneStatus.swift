import Foundation

/// Raw observations about one pane. A pure reducer turns these into a `PaneStatus`.
public struct PaneSignals: Equatable, Sendable {
    public var foregroundExecutable: String?
    public var foregroundPID: Int32?
    public var foregroundArguments: [String]
    public var terminalTitle: String?
    public var reportedStatus: ReportedProgramStatus?
    public var session: AgentSessionDetails?
    public var defaultMode: AgentMode?
    public var hasExited: Bool

    public init(
        foregroundExecutable: String? = nil, foregroundPID: Int32? = nil,
        foregroundArguments: [String] = [], terminalTitle: String? = nil,
        reportedStatus: ReportedProgramStatus? = nil, session: AgentSessionDetails? = nil,
        defaultMode: AgentMode? = nil, hasExited: Bool = false
    ) {
        self.foregroundExecutable = foregroundExecutable
        self.foregroundPID = foregroundPID
        self.foregroundArguments = foregroundArguments
        self.terminalTitle = terminalTitle
        self.reportedStatus = reportedStatus
        self.session = session
        self.defaultMode = defaultMode
        self.hasExited = hasExited
    }
}

public enum PaneProcessClassifier {
    private static let shells: Set<String> = [
        "zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu", "pwsh", "elvish",
        "xonsh",
    ]

    /// Login shells are launched with a leading dash in their process name.
    public static func isShell(_ executable: String?) -> Bool {
        guard var name = executable?.lowercased() else { return false }
        if name.hasPrefix("-") { name.removeFirst() }
        return shells.contains(name)
    }
}

public enum AttentionLevel: Int, Comparable, Sendable {
    case none = 0
    case review = 1
    case urgent = 2

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What the operator should know about a pane right now.
public struct PaneStatus: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case shell
        case command(String)
        case agent(AgentKind)
        case exited
    }

    public var kind: Kind
    public var phase: AgentPhase
    public var attention: AttentionReason?
    public var mode: AgentMode?
    public var activity: String?
    public var promptHint: String?
    public var initialPrompt: String?
    public var sessionName: String?
    public var message: String?
    public var progress: Int?
    public var source: StatusSource
    public var since: Date
    public var acknowledged: Bool
    public var agentPID: Int32?

    public init(
        kind: Kind = .shell, phase: AgentPhase = .idle, attention: AttentionReason? = nil,
        mode: AgentMode? = nil, activity: String? = nil, promptHint: String? = nil,
        initialPrompt: String? = nil, sessionName: String? = nil, message: String? = nil,
        progress: Int? = nil, source: StatusSource = .process, since: Date = Date(),
        acknowledged: Bool = true, agentPID: Int32? = nil
    ) {
        self.kind = kind
        self.phase = phase
        self.attention = attention
        self.mode = mode
        self.activity = activity
        self.promptHint = promptHint
        self.initialPrompt = initialPrompt
        self.sessionName = sessionName
        self.message = message
        self.progress = progress
        self.source = source
        self.since = since
        self.acknowledged = acknowledged
        self.agentPID = agentPID
    }

    public var agent: AgentKind? {
        if case .agent(let agent) = kind { return agent }
        return nil
    }

    public var attentionLevel: AttentionLevel {
        guard agent != nil else { return .none }
        switch phase {
        case .needsInput: return .urgent
        case .error: return acknowledged ? .none : .urgent
        case .done: return acknowledged ? .none : .review
        case .idle, .working: return .none
        }
    }

    /// What the agent was asked to do: its first prompt, from the session file or title.
    public var detectedIntent: String? { initialPrompt ?? promptHint }

    /// The agent and its mode, as the pane header and card show them: "Copilot · Autopilot",
    /// with the agent's own short name for the mode, or only "Claude Code" while the mode is
    /// unknown. Nil for shells, other commands, and exited panes.
    public var agentLabel: String? {
        guard let agent else { return nil }
        guard let mode else { return agent.displayName }
        return "\(agent.displayName) · \(mode.shortName)"
    }

    /// The same in words, with the shared level and the agent's own name for the mode when it
    /// differs, for tooltips and VoiceOver: "Copilot autonomous mode (Autopilot)".
    public var agentDetail: String? {
        guard let agent else { return nil }
        guard let mode else { return agent.displayName }
        var text = "\(agent.displayName) \(mode.displayName.lowercased()) mode"
        if let detail = mode.nativeDetail { text += " (\(detail))" }
        return text
    }

    public var label: String {
        switch kind {
        case .exited: return "Exited"
        case .shell: return "Shell"
        case .command(let name): return "Running \(name)"
        case .agent:
            switch phase {
            case .idle: return "Ready"
            case .working: return "Working"
            case .done: return "Done"
            case .error: return "Error"
            case .needsInput:
                switch attention ?? .question {
                case .permission: return "Needs permission"
                case .question: return "Has a question"
                case .auth: return "Needs sign-in"
                case .unspecified: return "Needs you"
                }
            }
        }
    }

    public func marked(acknowledged value: Bool) -> PaneStatus {
        var copy = self
        copy.acknowledged = value
        return copy
    }
}

extension PaneStatus {
    /// Resolves the best status from raw signals. A status the program reported outranks one
    /// read from its title, then session files, then process inspection.
    public static func resolve(
        _ signals: PaneSignals, previous: PaneStatus?, now: Date
    ) -> PaneStatus {
        resolve(
            signals, matchedAdapter: detectAgent(signals)?.adapter, previous: previous, now: now)
    }

    static func resolve(
        _ signals: PaneSignals, matchedAdapter: (any AgentAdapter)?, previous: PaneStatus?,
        now: Date
    ) -> PaneStatus {
        var status = PaneStatus(since: now)

        if signals.hasExited {
            status.kind = .exited
        } else if let matchedAdapter {
            status.kind = .agent(matchedAdapter.kind)
            resolveAgent(
                into: &status, adapter: matchedAdapter, signals: signals, previous: previous)
        } else if let executable = signals.foregroundExecutable,
            !PaneProcessClassifier.isShell(executable)
        {
            status.kind = .command(
                UntrustedText.sanitize(executable, limit: 40) ?? "command")
        }

        let changed =
            previous == nil || previous?.kind != status.kind || previous?.phase != status.phase
            || previous?.attention != status.attention
        if let previous, !changed {
            status.since = previous.since
            status.acknowledged = previous.acknowledged
        } else {
            status.since = now
            status.acknowledged = previous == nil || status.agent == nil
        }
        return status
    }

    private static func detectAgent(_ signals: PaneSignals) -> AgentKind? {
        if let kind = AgentKind(
            executable: signals.foregroundExecutable, arguments: signals.foregroundArguments)
        {
            return kind
        }
        // Reports from a remote or wrapped process count only when a shell is not in the
        // foreground, so a stale record cannot make an idle shell look like an agent.
        if !PaneProcessClassifier.isShell(signals.foregroundExecutable),
            let kind = AgentKind(reportedApp: signals.reportedStatus?.app)
        {
            return kind
        }
        return nil
    }

    private static func resolveAgent(
        into status: inout PaneStatus, adapter: any AgentAdapter, signals: PaneSignals,
        previous: PaneStatus?
    ) {
        status.agentPID = signals.foregroundPID
        let sameInstance =
            previous?.kind == status.kind && previous?.agentPID == signals.foregroundPID
        // A turn ended when the same agent process goes from anything else back to ready.
        let endedTurn = sameInstance && previous.map { $0.phase != .idle } == true
        let title = UntrustedText.sanitize(signals.terminalTitle, limit: UntrustedText.titleLimit)

        if let reported = signals.reportedStatus {
            status.source = .terminalProtocol
            switch reported.state {
            case .idle:
                // An agent that does not always report done goes back to idle when a turn ends.
                // Its adapter says when that idle ends a turn; keep it as done until the agent
                // starts another turn, as a title does.
                status.phase =
                    endedTurn && previous.map(adapter.idleEndsTurn(after:)) == true
                    ? .done : .idle
            case .working: status.phase = .working
            case .done: status.phase = .done
            case .error: status.phase = .error
            case .blocked:
                status.phase = .needsInput
                status.attention =
                    reported.kind.flatMap { AttentionReason(rawValue: $0.rawValue) }
                    ?? .question
            }
            status.message = UntrustedText.sanitize(reported.message, limit: 160)
            if status.phase == .working || status.phase == .needsInput,
                let progress = reported.progress, (0...100).contains(progress)
            {
                status.progress = progress
            }
        } else if let titled = title.flatMap(adapter.titleState(fromTitle:)) {
            status.source = .terminalTitle
            switch titled {
            case .working:
                status.phase = .working
            case .needsAttention:
                status.phase = .needsInput
                status.attention = .unspecified
            case .ready:
                // A title has no "done"; a turn that ends shows as ready again. Keep it as
                // done until the agent starts another turn.
                status.phase = endedTurn ? .done : .idle
            }
        } else if signals.session?.isTurnActive == true {
            status.phase = .working
            status.source = .sessionFile
        }

        status.mode =
            signals.session?.mode ?? adapter.launchMode(from: signals.foregroundArguments)
            ?? signals.defaultMode
        status.activity = title.flatMap(adapter.activity(fromTitle:))
        status.initialPrompt = UntrustedText.sanitize(
            signals.session?.initialPrompt, limit: UntrustedText.promptLimit)
        status.sessionName = UntrustedText.sanitize(
            signals.session?.name ?? title.flatMap(adapter.sessionName(fromTitle:)),
            limit: UntrustedText.titleLimit)

        // Some agents set the terminal title to the prompt right after they start working; keep
        // the first one as a fallback for when session files are unavailable (for example over
        // SSH).
        status.promptHint = sameInstance ? previous?.promptHint : nil
        if status.promptHint == nil, adapter.titleCarriesPrompt, status.phase == .working,
            let activity = status.activity
        {
            status.promptHint = activity
        }
    }
}

extension PaneStatus {
    /// How long the agent has been in its current state, worded for that state:
    /// "7m", "waiting 3m", "2m ago". Plain shells and idle agents have none.
    public func elapsedDescription(now: Date) -> String? {
        guard agent != nil, phase != .idle else { return nil }
        let elapsed = ElapsedFormat.short(now.timeIntervalSince(since))
        let isJustNow = elapsed == "now"
        switch phase {
        case .working: return isJustNow ? "just started" : elapsed
        case .needsInput: return isJustNow ? "just now" : "waiting \(elapsed)"
        case .done, .error: return isJustNow ? "just now" : "\(elapsed) ago"
        case .idle: return nil
        }
    }
}

public enum ElapsedFormat {
    /// "now", "42s", "7m", "2h 5m", "3d".
    public static func short(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval.rounded(.down)))
        if seconds < 5 { return "now" }
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 {
            let rest = minutes % 60
            return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
        }
        return "\(hours / 24)d"
    }
}
