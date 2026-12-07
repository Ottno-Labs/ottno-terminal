import Foundation

/// Google's Antigravity CLI, a native binary that the `agy` wrapper starts. It asks the terminal
/// whether it understands OSC 7501 and then reports its state as `app=antigravity`. It sets no
/// window title by default. Its local files supply the first prompt; none of them records the
/// mode in plain text.
public struct AntigravityAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.antigravity
    public let displayName = "Antigravity"
    public let recognition = AgentRecognition(
        executables: ["antigravity", "agy"], reportedApps: ["antigravity"])

    public static let standard = AgentMode(level: .askFirst, nativeName: "Default")
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    public static let acceptEdits = AgentMode(level: .autoEdit, nativeName: "Accept Edits")
    public static let auto = AgentMode(level: .autonomous, nativeName: "Auto")
    public static let alwaysProceed = AgentMode(level: .unrestricted, nativeName: "Always Proceed")

    public let modes = [standard, plan, acceptEdits, auto, alwaysProceed]

    /// `--mode <mode>` or `--dangerously-skip-permissions`. Without `--mode` the mode comes from
    /// settings or the account, so none is claimed. Skipping permissions applies on top of any
    /// mode, so given with `--mode` the level is ambiguous and no mode is claimed.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let flags = LaunchFlags(arguments)
        let skipsPermissions = flags.has("--dangerously-skip-permissions")
        switch flags.value("--mode") {
        case .absent:
            return skipsPermissions ? Self.alwaysProceed : nil
        case .conflicting:
            return nil
        case .one(let name):
            if skipsPermissions { return nil }
            switch name {
            case "plan": return Self.plan
            case "accept-edits": return Self.acceptEdits
            case "auto": return Self.auto
            default: return nil
            }
        }
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        AntigravitySessionReader()
    }
}
