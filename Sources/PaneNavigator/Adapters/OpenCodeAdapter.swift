import Foundation

/// Anomaly's OpenCode. The native `opencode` binary runs its interface in the pane and keeps
/// its sessions in a SQLite database that a background service owns. The interface asks the
/// terminal whether it understands OSC 7501 and then reports `app=opencode`: `idle`, `working`,
/// and `blocked` with `kind=permission` or `kind=question`, but never `done`, so the end of a
/// turn reads as Done until the next one. It titles the terminal `OC | <session title>` once a
/// session has a title, and `OpenCode` otherwise. Its settings file supplies the configured
/// permission mode; nothing about a session is read.
public struct OpenCodeAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.opencode
    public let displayName = "OpenCode"
    /// The npm package `opencode-ai` installs the same native binary as `bin/opencode.exe`.
    public let recognition = AgentRecognition(
        executables: ["opencode", "opencode.exe"], reportedApps: ["opencode"])
    public let reportsDone = false

    /// Every permission request that a rule does not deny is accepted without asking, from
    /// `--auto` (or its aliases `--yolo` and `--dangerously-skip-permissions`) or the
    /// interface's `session.permissions` setting. OpenCode has no sandbox.
    public static let autoAccept = AgentMode(level: .unrestricted, nativeName: "Auto Accept")

    /// OpenCode's default, `prompt`, asks only where its permission rules say to ask, and
    /// those rules allow almost everything by default. They are not read, so `prompt` is not
    /// a mode here.
    public let modes = [autoAccept]

    /// The title carries the session's title, which is its name, not what it is doing.
    public func activity(fromTitle title: String) -> String? { nil }

    static let titlePrefix = "OC | "

    /// `OC | <session title>`, with titles over 40 characters cut to 37 and an ellipsis.
    /// `OpenCode`, shown at the home screen and before a session has a title, names none.
    public func sessionName(fromTitle title: String) -> String? {
        guard title.hasPrefix(Self.titlePrefix) else { return nil }
        let name = title.dropFirst(Self.titlePrefix.count).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Subcommands `opencode --help` lists, other than `run`. Any other first word is the
    /// folder the interface starts in.
    static let otherSubcommands: Set<String> = [
        "upgrade", "update", "uninstall", "acp", "api", "debug", "auth", "mcp", "plugin",
        "models", "stats", "mini", "session", "service", "reload", "machine", "pair", "serve",
    ]

    /// Top-level flags whose value is the next word, so that word is not a subcommand.
    static let valueFlags: Set<String> = [
        "--server", "--session", "-s", "--prompt", "-p", "--log-level", "--completions",
    ]

    /// `--auto`, `--yolo`, or `--dangerously-skip-permissions`, for the interface or `run`.
    /// Other subcommands (such as `mini`, `serve`, or `acp`), help, version, shell completions,
    /// and the wizard claim nothing.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let flags = LaunchFlags(arguments)
        guard !flags.has("-h", "--help", "-v", "--version", "--wizard", "--completions")
        else { return nil }
        let words = Array(arguments.dropFirst().prefix { $0 != "--" })
        var index = 0
        while index < words.count {
            let word = words[index]
            if Self.valueFlags.contains(word) {
                index += 2
            } else if word.hasPrefix("-") {
                index += 1
            } else {
                if Self.otherSubcommands.contains(word) { return nil }
                break
            }
        }
        return flags.has("--auto", "--yolo", "--dangerously-skip-permissions")
            ? Self.autoAccept : nil
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        OpenCodeSettingsReader()
    }
}
