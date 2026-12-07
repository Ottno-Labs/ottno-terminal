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

    public let modes = [interactive, plan, autopilot]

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

/// Mode requested by Copilot's command-line flags (`--plan`, `--autopilot`, `--mode <mode>`).
public enum CopilotLaunchArguments {
    public static func mode(from arguments: [String]) -> AgentMode? {
        var explicit: AgentMode?
        var wantsPlan = false
        var wantsAutopilot = false
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            if argument == "--plan" {
                wantsPlan = true
            } else if argument == "--autopilot" {
                wantsAutopilot = true
            } else if argument == "--mode", index + 1 < arguments.count {
                explicit = CopilotAdapter.mode(reported: arguments[index + 1])
                index += 1
            } else if argument.hasPrefix("--mode=") {
                explicit = CopilotAdapter.mode(
                    reported: String(argument.dropFirst("--mode=".count)))
            }
            index += 1
        }
        if wantsPlan { return CopilotAdapter.plan }
        if let explicit { return explicit }
        return wantsAutopilot ? CopilotAdapter.autopilot : nil
    }
}
