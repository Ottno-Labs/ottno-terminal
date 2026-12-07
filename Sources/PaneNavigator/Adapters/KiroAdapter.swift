import Foundation

/// Kiro CLI. Since 3.0 it is a single native `kiro-cli` binary; `kiro-cli-chat` is the legacy
/// chat binary it replaced. `kiro-cli` stays in the foreground while its V3 harness runs `tui.js`
/// under a bundled `bun` runtime and an `@kiro/agent` server under a bundled `node` runtime in
/// `~/Library/Application Support/kiro-cli/`. Once a chat session is active, the TUI reports its
/// state over OSC 7501 as `app=kiro-cli`. Its session files supply the first prompt, turn
/// state, and the Plan or Spec agent mode.
public struct KiroAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.kiro
    public let displayName = "Kiro"
    public let recognition = AgentRecognition(
        executables: ["kiro-cli", "kiro-cli-chat"],
        hostedPathMarkers: ["/@kiro/agent/", "/application support/kiro-cli/"],
        reportedApps: ["kiro-cli"])

    public static let standard = AgentMode(level: .askFirst, nativeName: "Default")
    /// The plan agent, which a session records as its `agentMode`. No launch flag selects it.
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    public static let spec = AgentMode(level: .plan, nativeName: "Spec")
    public static let cloudSandbox = AgentMode(level: .autonomous, nativeName: "Cloud sandbox")
    public static let trustAllTools = AgentMode(level: .unrestricted, nativeName: "Trust all tools")

    public let modes = [standard, plan, spec, cloudSandbox, trustAllTools]

    /// The mode for a session's recorded `agentMode`. Only `plan` and `spec` say how the agent
    /// works; `vibe`, `autonomous`, `kirocrew`, and custom agents say nothing about approvals,
    /// so they claim nothing and leave what the launch flags claimed in place.
    public static func mode(agentMode value: String?) -> AgentMode? {
        switch value?.lowercased() {
        case "plan": plan
        case "spec": spec
        default: nil
        }
    }

    private static let topLevelValueFlags: Set<String> = ["--agent", "--resume-id", "--repo"]

    /// `--cloud` or `chat -a`/`--trust-all-tools`. Non-chat subcommands (such as `crew`, `mcp`,
    /// or `login`) and `chat` flags that do not enter a chat (`--sessions`, `-l`/`--list-sessions`,
    /// `--list-models`, `-d`/`--delete-session`, help, or version) claim nothing. `--mode default`
    /// and `--mode spec` alone claim nothing, because `--agent` or a default agent set with
    /// `kiro-cli agent set-default` selects the mode instead, and the command line does not show
    /// the latter. A `--mode` given twice or with an unknown value claims nothing. `--cloud` runs
    /// tools without approval prompts with or without trust flags, so it is the cloud sandbox
    /// unless `--mode spec` is also given, whose workflow still stops for review. Trusting all
    /// tools claims nothing next to `--mode spec` or next to `--trust-tools` in any form,
    /// including `--trust-tools=`, and requires `chat` on `kiro-cli`. Nothing is claimed next to
    /// `--agent`, which may select Spec, or next to `-r`/`--resume`, `--resume-id`, or
    /// `--resume-picker` (top-level alias `--list`), which reopen a session that keeps its saved
    /// mode.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        guard let first = arguments.first else { return nil }
        let executable = (first as NSString).lastPathComponent.lowercased()
        var remainder = Array(arguments.dropFirst().prefix { $0 != "--" })
        if AgentRecognition.runtimeHosts.contains(executable) {
            guard let scriptIndex = remainder.firstIndex(where: { !$0.hasPrefix("-") }) else {
                return nil
            }
            remainder = Array(remainder.dropFirst(scriptIndex + 1))
        }

        let isChatCommand: Bool
        if executable == "kiro-cli-chat" {
            isChatCommand = true
        } else {
            var subcommand: String?
            var index = 0
            while index < remainder.count {
                let token = remainder[index]
                if Self.topLevelValueFlags.contains(token) {
                    guard index + 1 < remainder.count else { return nil }
                    index += 2
                    continue
                }
                if !token.hasPrefix("-") {
                    subcommand = token
                    break
                }
                index += 1
            }
            if let subcommand, subcommand != "chat" { return nil }
            isChatCommand = subcommand == "chat"
        }

        let flags = LaunchFlags(["kiro-cli"] + remainder)
        if flags.has(
            "-r", "--resume", "--resume-picker", "--list", "--sessions", "-l", "--list-sessions",
            "--list-models", "-h", "--help", "-V", "--version"
        ) || flags.value("--agent", "--resume-id", "-d", "--delete-session") != .absent {
            return nil
        }

        if !isChatCommand {
            if flags.has("-a", "--trust-all-tools")
                || flags.value("--mode", "--trust-tools") != .absent
            {
                return nil
            }
            return flags.has("--cloud") ? Self.cloudSandbox : nil
        }

        let isSpec: Bool
        switch flags.value("--mode") {
        case .absent:
            isSpec = false
        case .conflicting:
            return nil
        case .one(let name):
            guard name == "default" || name == "spec" else { return nil }
            isSpec = name == "spec"
        }
        if flags.has("--cloud") {
            return isSpec ? nil : Self.cloudSandbox
        }
        if flags.has("-a", "--trust-all-tools") {
            if isSpec || flags.value("--trust-tools") != .absent { return nil }
            return Self.trustAllTools
        }
        return nil
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        KiroSessionReader()
    }
}
