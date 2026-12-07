import Foundation

/// OpenAI's Codex CLI. It reports its state over OSC 7501 and sets the terminal title to the
/// project folder. Its session files supply the first prompt, turn state, Plan mode, and the
/// approval policy and sandbox each turn ran with.
public struct CodexAdapter: AgentAdapter {
    public init() {}

    public let kind = AgentKind.codex
    public let displayName = "Codex"
    public let recognition = AgentRecognition(
        executables: ["codex"], hostedScripts: ["codex", "codex.js"],
        hostedPathMarkers: ["/@openai/codex/"], reportedApps: ["codex"])

    public static let onRequestReadOnly = AgentMode(
        level: .askFirst, nativeName: "On request, read-only")
    /// The Plan collaboration mode, which a session records. No launch flag selects it.
    public static let plan = AgentMode(level: .plan, nativeName: "Plan")
    public static let onRequestWorkspaceWrite = AgentMode(
        level: .autoEdit, nativeName: "On request, workspace-write")
    public static let neverAskReadOnly = AgentMode(
        level: .autonomous, nativeName: "Never ask, read-only")
    public static let neverAskWorkspaceWrite = AgentMode(
        level: .autonomous, nativeName: "Never ask, workspace-write")
    public static let neverAskFullAccess = AgentMode(
        level: .unrestricted, nativeName: "Never ask, full access")
    public static let approveForMe = AgentMode(level: .autonomous, nativeName: "Approve for me")
    public static let bypass = AgentMode(
        level: .unrestricted, nativeName: "Bypass approvals and sandbox")

    public let modes = [
        onRequestReadOnly, plan, onRequestWorkspaceWrite, neverAskReadOnly,
        neverAskWorkspaceWrite, neverAskFullAccess, approveForMe, bypass,
    ]

    /// The title is the project folder, which the card already shows.
    public func activity(fromTitle title: String) -> String? { nil }

    /// The mode for an approval policy and a sandbox, as given on the command line, recorded
    /// in a session, or set in `config.toml`. A reviewer of `auto_review` sends approval
    /// requests to automatic review instead of the operator, which is Approve for me with the
    /// workspace-write sandbox. Unknown values, or a reviewer other than `user` and
    /// `auto_review`, claim nothing.
    public static func mode(
        approvalPolicy: String?, sandbox: String?, reviewer: String? = nil
    ) -> AgentMode? {
        guard let approvalPolicy = approvalPolicy?.lowercased(),
            let sandbox = sandbox?.lowercased()
        else { return nil }
        switch reviewer?.lowercased() {
        case nil, "user":
            break
        case "auto_review":
            if approvalPolicy != "never" {
                return sandbox == "workspace-write" ? approveForMe : nil
            }
        default:
            return nil
        }
        switch (approvalPolicy, sandbox) {
        case ("on-request", "read-only"): return onRequestReadOnly
        case ("on-request", "workspace-write"): return onRequestWorkspaceWrite
        case ("never", "read-only"): return neverAskReadOnly
        case ("never", "workspace-write"): return neverAskWorkspaceWrite
        case ("never", "danger-full-access"): return neverAskFullAccess
        default: return nil
        }
    }

    /// Codex's level depends on both its approval policy and its sandbox. A mode is claimed
    /// only when the command line settles both; otherwise the rest comes from configuration
    /// the command line does not show.
    public func launchMode(from arguments: [String]) -> AgentMode? {
        let flags = LaunchFlags(arguments)
        if flags.has("--dangerously-bypass-approvals-and-sandbox") { return Self.bypass }
        let approval = flags.value("-a", "--ask-for-approval")
        let sandbox = flags.value("-s", "--sandbox")
        if flags.has("--approve-for-me") {
            return approval == .absent && sandbox == .absent ? Self.approveForMe : nil
        }
        guard case .one(let approvalPolicy) = approval, case .one(let sandboxMode) = sandbox
        else { return nil }
        return Self.mode(approvalPolicy: approvalPolicy, sandbox: sandboxMode)
    }

    public func makeSessionReader() -> (any AgentSessionReader)? {
        CodexSessionReader()
    }
}
