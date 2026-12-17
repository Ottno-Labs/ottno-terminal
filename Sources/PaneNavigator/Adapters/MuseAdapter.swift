import Foundation

/// Meta's Muse Code. Its `muse` launcher is a script that runs one native file named for its
/// version (`muse-bin-<version>`), so the pane's process carries that name. The interface asks
/// the terminal whether it understands OSC 7501 and then reports `app=muse`: `idle`, `working`,
/// `blocked` with `kind=question` or `kind=auth`, `done` when a turn ends, in focus or not, and
/// `error` when a turn stops on an error. It titles the terminal with the working folder's name,
/// or the session's name once the operator renames it, with a braille spinner in front while it
/// works; the title names no activity. Its session log supplies the first prompt, a name the
/// operator gave the session, and the permission profile in force.
public struct MuseAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.muse
    public let displayName = "Muse"
    public let recognition = AgentRecognition(
        executables: ["muse"], versionedExecutables: ["muse-bin"], reportedApps: ["muse"])

    /// The `:read-only` profile: reads files only, and a write is refused rather than asked.
    public static let readOnly = AgentMode(level: .askFirst, nativeName: "Read only")
    /// The `:ask-me` profile: edits the workspace, and asks before protected writes, new network
    /// targets, and other restricted actions.
    public static let askMe = AgentMode(level: .askFirst, nativeName: "Ask me")
    /// The `:auto-review` profile, the one Muse starts in unless a setting says otherwise: Ask
    /// me's access, with an AI reviewer that decides the requests it can.
    public static let autoReview = AgentMode(level: .autonomous, nativeName: "Auto-review")
    /// The `:unrestricted` profile, also chosen by `--yolo`: no sandbox and no approval prompts.
    /// Muse's footer calls it YOLO.
    public static let yolo = AgentMode(level: .unrestricted, nativeName: "YOLO")

    public let modes = [readOnly, askMe, autoReview, yolo]

    /// The mode of a built-in permission profile, by the ID Muse gives it. Muse rejects other
    /// spellings, and profiles an administrator or launch overrides define claim no mode.
    public static func mode(profile id: String) -> AgentMode? {
        switch id {
        case ":read-only": readOnly
        case ":ask-me": askMe
        case ":auto-review": autoReview
        case ":unrestricted": yolo
        default: nil
        }
    }

    /// Subcommands `muse --help` lists. Any other first word starts the prompt.
    static let subcommands: Set<String> = [
        "acp", "attach", "auth", "config", "exec", "export", "help", "init", "login", "logout",
        "mcp", "model-profile", "plugins", "resume", "sandbox", "schema", "serve",
        "session-message", "sessions", "skills", "trace", "usage", "voice",
    ]

    /// Flags whose value is the next word, so that word is not a subcommand.
    static let valueFlags: Set<String> = [
        "--agents", "--approval-judge", "--approval-mode", "--base-url", "-c", "--config",
        "--contributor-mode", "--echo-delay-ms", "--effort", "--image", "--model",
        "--permission-profile", "--preset", "--provider", "--reasoning-effort",
        "--sandbox-network", "--workspace", "--worktree-base", "--worktree-existing",
    ]

    /// `-w` and `--worktree` take the next word only when it names a worktree mode.
    static let worktreeModes: Set<String> = ["off", "create", "existing"]

    /// Flags that change approval without choosing a profile. Muse's footer then shows Launch
    /// overrides rather than a profile, so nothing is claimed beside them.
    static let approvalOverrides = ["--approval-mode", "--approval-judge", "--disable-approval"]

    /// `--permission-profile` with a built-in profile's ID, or `--yolo`. Without either, Muse
    /// starts in the profile its settings or an administrator's policy choose, which its session
    /// log records. Nothing is claimed for a subcommand, help or version, two profiles, or a
    /// profile beside `--yolo` (Muse refuses to start with either), or beside a flag that
    /// overrides approval.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let words = Array(arguments.dropFirst().prefix { $0 != "--" })
        var index = 0
        while index < words.count {
            let word = words[index]
            if Self.valueFlags.contains(word) {
                index += 2
            } else if word == "-w" || word == "--worktree" {
                let next = index + 1
                index += next < words.count && Self.worktreeModes.contains(words[next]) ? 2 : 1
            } else if word.hasPrefix("-") {
                index += 1
            } else {
                if Self.subcommands.contains(word) { return nil }
                break
            }
        }

        let flags = LaunchFlags(arguments)
        guard !flags.has("-h", "--help", "-V", "--version") else { return nil }
        if Self.approvalOverrides.contains(where: { flags.has($0) || flags.value($0) != .absent }) {
            return nil
        }
        let yolo = flags.has("--yolo")
        switch flags.value("--permission-profile", lowercased: false) {
        case .absent: return yolo ? Self.yolo : nil
        case .conflicting: return nil
        case .one(let id): return yolo ? nil : Self.mode(profile: id)
        }
    }

    /// The title is the working folder's or the session's name, not what Muse is doing.
    public func activity(fromTitle title: String) -> String? { nil }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        MuseSessionReader()
    }
}
