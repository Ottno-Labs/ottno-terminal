import Foundation

/// Anthropic's Claude Code. It asks the terminal whether it understands OSC 7501 and then
/// reports its state that way. Its session files supply the first prompt and the permission
/// mode it records after each turn.
public struct ClaudeCodeAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.claude
    public let displayName = "Claude Code"
    public let recognition = AgentRecognition(
        executables: ["claude"], hostedScripts: ["claude"],
        hostedPathMarkers: ["/@anthropic-ai/claude-code/"], reportedApps: ["claude-code"])

    public static let manual = AgentMode(level: .askFirst, nativeName: "Manual")
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    public static let acceptEdits = AgentMode(level: .autoEdit, nativeName: "Accept Edits")
    public static let auto = AgentMode(level: .autonomous, nativeName: "Auto")
    public static let dontAsk = AgentMode(level: .autonomous, nativeName: "Don't Ask")
    public static let bypassPermissions = AgentMode(
        level: .unrestricted, nativeName: "Bypass Permissions")

    public let modes = [manual, plan, acceptEdits, auto, dontAsk, bypassPermissions]

    /// The mode for a value of `--permission-mode`.
    public static func mode(named name: String) -> AgentMode? {
        switch name.lowercased() {
        case "manual": manual
        case "plan": plan
        case "acceptedits": acceptEdits
        case "auto": auto
        case "dontask": dontAsk
        case "bypasspermissions": bypassPermissions
        default: nil
        }
    }

    /// The mode for a value Claude Code records in its transcript (`permissionMode`) or its
    /// settings (`permissions.defaultMode`), which may call the ask-first mode `default`.
    public static func mode(recorded value: String?) -> AgentMode? {
        guard let value else { return nil }
        return value.lowercased() == "default" ? manual : mode(named: value)
    }

    private static let nonSessionSubcommands: Set<String> = [
        "agents", "auth", "auto-mode", "doctor", "gateway", "import", "install", "kill", "logs",
        "mcp", "plugin", "plugins", "purge", "respawn", "rm", "setup-token", "stop", "ultrareview",
        "update", "upgrade",
    ]

    /// `--permission-mode <mode>` or `--dangerously-skip-permissions`. Given both and
    /// disagreeing, or given a non-chat subcommand or help/version flag, no mode is claimed.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let flags = LaunchFlags(arguments)
        guard !flags.has("-h", "--help", "-v", "--version") else { return nil }
        if let first = arguments.dropFirst().first, !first.hasPrefix("-"),
            Self.nonSessionSubcommands.contains(first.lowercased())
        {
            return nil
        }
        let skipsPermissions = flags.has("--dangerously-skip-permissions")
        switch flags.value("--permission-mode") {
        case .absent:
            return skipsPermissions ? Self.bypassPermissions : nil
        case .conflicting:
            return nil
        case .one(let name):
            guard let mode = Self.mode(named: name) else { return nil }
            return skipsPermissions && mode != Self.bypassPermissions ? nil : mode
        }
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        ClaudeCodeSessionReader()
    }
}
