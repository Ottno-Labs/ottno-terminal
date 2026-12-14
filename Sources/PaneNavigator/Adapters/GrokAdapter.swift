import Foundation

/// SpaceXSI's Grok Build. Its Homebrew cask links `grok` to one native file named for its
/// version (`agent-host-<version>-macos-<arch>`), so the pane's process carries that name. The
/// interface asks the terminal whether it understands OSC 7501 and then reports `app=grok`:
/// `idle`, `working`, `blocked` with `kind=permission`, and `done` when its pane is out of focus,
/// with child records for subagents. It titles the terminal
/// `<spinner> - <activity> - <session title> - grok` while it works. Its plain-text files supply
/// the first prompt; the mode comes only from launch flags.
public struct GrokAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.grok
    public let displayName = "Grok"
    public let recognition = AgentRecognition(
        executables: ["grok"], versionedExecutables: ["agent-host"], reportedApps: ["grok"])

    /// `--permission-mode default`: read-only tools run, edits and commands ask.
    public static let ask = AgentMode(level: .askFirst, nativeName: "Ask")
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    /// `--permission-mode auto`: a safety check approves what it allows and asks about the rest.
    public static let autoReview = AgentMode(level: .autonomous, nativeName: "Auto-review")
    /// `--always-approve`, its alias `--yolo`, or `--permission-mode bypassPermissions`. Deny
    /// rules and hooks still apply.
    public static let alwaysApprove = AgentMode(
        level: .unrestricted, nativeName: "Always-approve")

    public let modes = [ask, plan, autoReview, alwaysApprove]

    /// Grok reports `done` only while the terminal's focus reports say its pane is out of
    /// focus. A turn that ends while the operator watches the pane reports `idle` straight
    /// after `working`, so that idle ends the turn too, and the Done stays until the next turn.
    /// A turn the operator stops last reports `Cancelling`, and a `!` shell command `Working`;
    /// idle after either is Ready, as is idle after a request such as trusting a new folder.
    public func idleEndsTurn(after previous: PaneStatus) -> Bool {
        switch previous.phase {
        case .done: true
        case .working: !Self.workingMessagesEndingNoTurn.contains(previous.message ?? "")
        case .idle, .needsInput, .error: false
        }
    }

    /// The last `working` messages, seen in Grok Build 2.0.21, before an idle that ends no turn.
    static let workingMessagesEndingNoTurn: Set<String> = ["Cancelling", "Working"]

    /// Subcommands `grok --help` lists, with their aliases. Any other first word starts the
    /// prompt.
    static let subcommands: Set<String> = [
        "about", "agent", "agent-host", "ah", "automations", "bedrock", "clone", "cloud",
        "completions", "dashboard", "doctor", "du", "disk-usage", "env", "export",
        "generate-rule", "rule", "help", "inspect", "leader", "login", "logout", "mcp", "memory",
        "models", "persist", "plugin", "sessions", "setup", "team", "trace", "update", "usage",
        "version", "v", "whoami", "worker", "worktree", "wrap",
    ]

    /// Flags whose value is the next word, so that word is not a subcommand.
    static let valueFlags: Set<String> = [
        "--add-dir", "--agent", "--agents", "--allow", "--allowedTools", "--allowed-tools",
        "--cwd", "--debug-file", "--deny", "--disallowedTools", "--disallowed-tools",
        "--json-schema", "--leader-socket", "-m", "--model", "--max-turns", "--output-format",
        "--permission-mode", "--prompt-file", "--prompt-json", "--reasoning-effort", "--effort",
        "--rules", "-s", "--session-id", "--sandbox", "--system-prompt", "--system-prompt-file",
        "--system-prompt-override", "--tools", "--worktree-ref", "--ref",
    ]

    /// Flags that take the next word as their value when it is not another flag.
    static let optionalValueFlags: Set<String> = [
        "-p", "--single", "-r", "--resume", "-w", "--worktree",
    ]

    /// `--permission-mode default`, `plan`, `auto`, or `bypassPermissions`, and
    /// `--always-approve` or `--yolo`. The interface still asked before an edit under
    /// `acceptEdits` and `dontAsk`, so they claim nothing, and Grok rejects other spellings.
    /// Without a flag the mode comes from settings Ottno does not read. Nothing is claimed for
    /// a subcommand, help or version, a resumed, continued, or forked session (which keeps its
    /// saved mode), `--always-approve` beside another `--permission-mode`, or Plan beside
    /// `--no-plan`.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let words = Array(arguments.dropFirst().prefix { $0 != "--" })
        var index = 0
        while index < words.count {
            let word = words[index]
            if Self.valueFlags.contains(word) {
                index += 2
            } else if Self.optionalValueFlags.contains(word) {
                let next = index + 1
                index += next < words.count && !words[next].hasPrefix("-") ? 2 : 1
            } else if word.hasPrefix("-") {
                index += 1
            } else {
                if Self.subcommands.contains(word) { return nil }
                break
            }
        }

        let flags = LaunchFlags(arguments)
        if flags.has("-h", "--help", "-v", "--version", "-c", "--continue", "--fork-session")
            || flags.value("-r", "--resume") != .absent
        {
            return nil
        }
        let approvesAll = flags.has("--always-approve", "--yolo")
        switch flags.value("--permission-mode", lowercased: false) {
        case .absent:
            return approvesAll ? Self.alwaysApprove : nil
        case .conflicting:
            return nil
        case .one("bypassPermissions"):
            return Self.alwaysApprove
        case .one(_) where approvesAll:
            return nil
        case .one("default"):
            return Self.ask
        case .one("plan"):
            return flags.has("--no-plan") ? nil : Self.plan
        case .one("auto"):
            return Self.autoReview
        case .one(_):
            return nil
        }
    }

    static let actionRequiredPrefix = "⚠ Action required - "
    static let titleSuffix = " - grok"

    /// The activity in `[⚠ Action required - ]<spinner> - <activity>[ - <session title>] - grok`.
    /// The session title follows the activity, so the activity ends at the first separator. A
    /// title without the spinner, as when Grok is ready, says what the session is, not what it
    /// is doing.
    public func activity(fromTitle title: String) -> String? {
        var rest = Substring(title)
        if rest.hasPrefix(Self.actionRequiredPrefix) {
            rest = rest.dropFirst(Self.actionRequiredPrefix.count)
        }
        guard let spinner = rest.unicodeScalars.first, (0x2801...0x28FF).contains(spinner.value)
        else { return nil }
        rest = rest.dropFirst()
        guard rest.hasPrefix(" - ") else { return nil }
        rest = rest.dropFirst(3)
        if rest.hasSuffix(Self.titleSuffix) { rest = rest.dropLast(Self.titleSuffix.count) }
        if let separator = rest.range(of: " - ") { rest = rest[..<separator.lowerBound] }
        let activity = rest.trimmingCharacters(in: .whitespaces)
        return activity.isEmpty ? nil : activity
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        GrokSessionReader()
    }
}
