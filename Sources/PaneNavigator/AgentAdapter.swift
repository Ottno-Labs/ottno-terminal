import Foundation

/// How an agent CLI is recognized from a pane's foreground process or its own status report.
/// Every value is lowercased.
public struct AgentRecognition: Equatable, Sendable {
    /// Names of the agent's own executable.
    public var executables: Set<String>
    /// Base names of an executable whose file name carries its version, as in
    /// `agent-host-2.0.21-macos-aarch64` for `agent-host`. A name matches when it is the base,
    /// a hyphen, and then a digit; the base alone does not match. A package manager that links
    /// a short command to such a file leaves the pane's process with the file's name.
    public var versionedExecutables: Set<String>
    /// Script file names a JavaScript runtime runs for this agent.
    public var hostedScripts: Set<String>
    /// Path fragments that identify the agent's package when a runtime hosts it.
    public var hostedPathMarkers: [String]
    /// `app` values the agent reports over OSC 7501.
    public var reportedApps: Set<String>

    public init(
        executables: Set<String>, versionedExecutables: Set<String> = [],
        hostedScripts: Set<String> = [], hostedPathMarkers: [String] = [],
        reportedApps: Set<String> = []
    ) {
        self.executables = executables
        self.versionedExecutables = versionedExecutables
        self.hostedScripts = hostedScripts
        self.hostedPathMarkers = hostedPathMarkers
        self.reportedApps = reportedApps
    }

    /// Runtimes that can host an agent, so their arguments are worth inspecting.
    static let runtimeHosts: Set<String> = ["node", "bun", "bunx", "deno", "npx"]

    /// Runtime flags whose next word is a value rather than the hosted script path.
    private static let runtimeValueFlags: Set<String> = [
        "-r", "--require", "--import", "--loader", "--conditions", "-c", "--config", "-p",
        "--package", "--max-old-space-size",
    ]

    /// Whether the lowercased executable name is one of the agent's own.
    func claims(executable name: String) -> Bool {
        executables.contains(name)
            || versionedExecutables.contains { Self.isVersioned(name, base: $0) }
    }

    private static func isVersioned(_ name: String, base: String) -> Bool {
        let prefix = base + "-"
        guard name.hasPrefix(prefix), let next = name.dropFirst(prefix.count).first else {
            return false
        }
        return next.isASCII && next.isNumber
    }

    func matches(executable: String, arguments: [String]) -> Bool {
        let name = executable.lowercased()
        if claims(executable: name) { return true }
        guard Self.runtimeHosts.contains(name),
            let script = Self.hostedScriptArgument(in: arguments)
        else { return false }
        let normalized = script.lowercased()
        if hostedScripts.contains((normalized as NSString).lastPathComponent) { return true }
        return hostedPathMarkers.contains { normalized.contains($0) }
    }

    private static func hostedScriptArgument(in arguments: [String]) -> String? {
        let remainder = Array(arguments.dropFirst().prefix { $0 != "--" })
        var index = 0
        while index < remainder.count {
            let token = remainder[index]
            if runtimeValueFlags.contains(token.lowercased()) {
                index += 2
                continue
            }
            if !token.hasPrefix("-") {
                return token
            }
            index += 1
        }
        return nil
    }
}

/// Where an agent's state comes from while it runs in a pane.
public enum AgentStateSource: Equatable, Sendable {
    /// The agent reports its state over OSC 7501.
    case programStatus
    /// The agent shows its state in the terminal title. A title cannot say why the agent is
    /// waiting or that it has finished.
    case terminalTitle
}

/// A state read from a terminal title.
public enum AgentTitleState: Equatable, Sendable {
    case ready
    case working
    case needsAttention
}

/// Everything the navigator needs to know about one agent CLI. The status resolver, the
/// navigator model, and the terminal reach agents only through this contract, so supporting
/// another agent means adding one adapter and registering it in `AgentKind`.
public protocol AgentAdapter: Sendable {
    var kind: AgentKind { get }
    var displayName: String { get }
    var recognition: AgentRecognition { get }

    var stateSource: AgentStateSource { get }

    /// Whether the agent reports `done` over OSC 7501 when a turn ends. An agent that reports
    /// `idle` instead has the end of a turn shown as Done until its next turn, as a title is.
    var reportsDone: Bool { get }

    /// Whether an `idle` report from the same process ends the turn `previous` describes, so
    /// the pane shows Done until the agent's next turn. By default only an agent that never
    /// reports `done` ends a turn this way; one that reports it only some of the time says
    /// which states and messages come before an idle that ends a turn.
    func idleEndsTurn(after previous: PaneStatus) -> Bool

    /// The state a sanitized terminal title shows, for agents whose state source is the title.
    func titleState(fromTitle title: String) -> AgentTitleState?

    /// Every mode the agent has, each mapped to a shared level.
    var modes: [AgentMode] { get }

    /// Whether the title the agent sets when it starts working is the operator's prompt.
    var titleCarriesPrompt: Bool { get }

    /// The part of a sanitized terminal title that says what the agent is doing.
    func activity(fromTitle title: String) -> String?

    /// The session's name, for an agent that titles the terminal with it. Nil when the title
    /// names no session. A name read from a session file outranks it.
    func sessionName(fromTitle title: String) -> String?

    /// The mode the command line asks for. Nil when it does not say, or says so ambiguously.
    func launchMode(from arguments: [String]) -> AgentMode?

    /// A reader for the agent's local session files, or nil when the agent has none.
    func makeSessionReader() -> (any AgentSessionReader)?
}

extension AgentAdapter {
    public var stateSource: AgentStateSource { .programStatus }
    public var reportsDone: Bool { true }
    public func idleEndsTurn(after previous: PaneStatus) -> Bool { !reportsDone }
    public func titleState(fromTitle title: String) -> AgentTitleState? { nil }
    public var titleCarriesPrompt: Bool { false }
    public func activity(fromTitle title: String) -> String? { title }
    public func sessionName(fromTitle title: String) -> String? { nil }
    public func launchMode(from arguments: [String]) -> AgentMode? { nil }
    public func makeSessionReader() -> (any AgentSessionReader)? { nil }
}

/// Lookups across every registered adapter.
public enum AgentRegistry {
    public static let adapters: [any AgentAdapter] = AgentKind.allCases.map(\.adapter)

    public static func kind(executable: String?, arguments: [String]) -> AgentKind? {
        guard let executable else { return nil }
        return adapters.first {
            $0.recognition.matches(executable: executable, arguments: arguments)
        }?.kind
    }

    public static func kind(reportedApp: String?) -> AgentKind? {
        guard let app = reportedApp?.lowercased() else { return nil }
        return adapters.first { $0.recognition.reportedApps.contains(app) }?.kind
    }

    /// Whether the executable is an agent or a runtime that can host one.
    public static func mayLaunch(executable: String?) -> Bool {
        guard let name = executable?.lowercased() else { return false }
        return AgentRecognition.runtimeHosts.contains(name)
            || adapters.contains { $0.recognition.claims(executable: name) }
    }
}

/// Flags on an agent's command line. Reading stops at `--`, and a flag given two different
/// values is treated as saying nothing, so a mode is never guessed.
struct LaunchFlags {
    private let arguments: [String]

    init(_ arguments: [String]) {
        self.arguments = Array(arguments.dropFirst().prefix { $0 != "--" })
    }

    func has(_ names: String...) -> Bool {
        arguments.contains { names.contains($0) }
    }

    enum Value: Equatable {
        case absent
        case one(String)
        case conflicting
    }

    /// The value given as `--flag value` or `--flag=value`, lowercased unless `lowercased` is
    /// false, for agents that reject a value spelled with other capitals.
    func value(_ names: String..., lowercased: Bool = true) -> Value {
        var seen = Set<String>()
        for (index, argument) in arguments.enumerated() {
            if names.contains(argument) {
                guard index + 1 < arguments.count else { return .conflicting }
                let next = arguments[index + 1]
                seen.insert(lowercased ? next.lowercased() : next)
            } else if let name = names.first(where: { argument.hasPrefix($0 + "=") }) {
                let given = String(argument.dropFirst(name.count + 1))
                seen.insert(lowercased ? given.lowercased() : given)
            }
        }
        if seen.isEmpty { return .absent }
        return seen.count == 1 ? .one(seen.first!) : .conflicting
    }
}
