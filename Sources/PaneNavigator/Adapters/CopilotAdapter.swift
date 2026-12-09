import Foundation

/// GitHub Copilot CLI. It reports its state over OSC 7501, sets the terminal title to the
/// prompt, and keeps per-session files that name the owning process.
public struct CopilotAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.copilot
    public let displayName = "Copilot"
    public let recognition = AgentRecognition(
        executables: ["copilot"], hostedScripts: ["copilot", "copilot.js"],
        hostedPathMarkers: ["/@github/copilot/"], reportedApps: ["copilot"])
    public let titleCarriesPrompt = true

    public static let interactive = AgentMode(level: .askFirst, nativeName: "Interactive")
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    public static let autopilot = AgentMode(level: .autonomous, nativeName: "Autopilot")
    public static let allPermissions = AgentMode(
        level: .unrestricted, nativeName: "All permissions")

    public let modes = [interactive, plan, autopilot, allPermissions]

    /// The mode for a name Copilot writes in its flags, settings, and session events.
    public static func mode(reported: String?) -> AgentMode? {
        switch reported?.lowercased() {
        case "interactive": interactive
        case "plan": plan
        case "autopilot": autopilot
        default: nil
        }
    }

    static let titleSuffixes = [" - GitHub Copilot", " – GitHub Copilot"]

    public func activity(fromTitle title: String) -> String? {
        var text = title
        for suffix in Self.titleSuffixes where text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
        }
        text = text.trimmingCharacters(in: .whitespaces)
        if text.isEmpty || text.caseInsensitiveCompare("GitHub Copilot") == .orderedSame {
            return nil
        }
        return text
    }

    public func launchMode(from arguments: [String]) -> AgentMode? {
        CopilotLaunchArguments.mode(from: arguments)
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        CopilotSessionReader()
    }
}

/// Mode requested by Copilot's command-line flags (`--plan`, `--autopilot`, `--mode <mode>`,
/// `--allow-all`, `--yolo`).
public enum CopilotLaunchArguments {
    private static let nonSessionSubcommands: Set<String> = [
        "app", "completion", "config", "help", "init", "instruction", "login", "lsp", "mcp",
        "memories", "plugin", "sandbox", "sessions", "skill", "update", "version",
    ]

    public static func mode(from arguments: [String]) -> AgentMode? {
        let flags = LaunchFlags(arguments)
        guard !flags.has("-h", "--help", "-v", "--version", "--acp") else { return nil }
        if let first = arguments.dropFirst().first, !first.hasPrefix("-"),
            nonSessionSubcommands.contains(first.lowercased())
        {
            return nil
        }

        var explicit: AgentMode?
        var invalidExplicit = false
        var wantsPlan = false
        var wantsAutopilot = false
        var wantsAllPermissions = false
        var hasPermissionRestrictions = false
        let words = Array(arguments.dropFirst().prefix { $0 != "--" })
        var index = 0
        while index < words.count {
            let argument = words[index]
            if argument == "--plan" {
                wantsPlan = true
            } else if argument == "--autopilot" {
                wantsAutopilot = true
            } else if argument == "--allow-all" || argument == "--yolo" {
                wantsAllPermissions = true
            } else if argument == "--assisted-approval" || argument == "--deny-tool"
                || argument.hasPrefix("--deny-tool=") || argument == "--deny-url"
                || argument.hasPrefix("--deny-url=")
            {
                hasPermissionRestrictions = true
            } else if argument == "--mode" {
                guard index + 1 < words.count,
                    let parsed = CopilotAdapter.mode(reported: words[index + 1])
                else {
                    invalidExplicit = true
                    index += 1
                    continue
                }
                if let explicit, explicit != parsed { invalidExplicit = true }
                explicit = parsed
                index += 1
            } else if argument.hasPrefix("--mode=") {
                guard
                    let parsed = CopilotAdapter.mode(
                        reported: String(argument.dropFirst("--mode=".count)))
                else {
                    invalidExplicit = true
                    index += 1
                    continue
                }
                if let explicit, explicit != parsed { invalidExplicit = true }
                explicit = parsed
            }
            index += 1
        }
        if invalidExplicit { return nil }
        if wantsPlan { return CopilotAdapter.plan }
        if wantsAllPermissions {
            if hasPermissionRestrictions || explicit != nil || wantsAutopilot { return nil }
            return CopilotAdapter.allPermissions
        }
        if let explicit { return explicit }
        return wantsAutopilot ? CopilotAdapter.autopilot : nil
    }
}
