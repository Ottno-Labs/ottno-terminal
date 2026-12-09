import Foundation
import TileLayout

/// Grouping of terminal audio cues for operator preferences and loudness hierarchy.
public enum SoundCategory: String, CaseIterable, Equatable, Sendable {
    case urgent
    case completion
    case activity
    case bell

    public var title: String {
        switch self {
        case .urgent: "Urgent attention"
        case .completion: "Completions"
        case .activity: "Arrival, activity & lifecycle"
        case .bell: "Terminal bell"
        }
    }

    public var summary: String {
        switch self {
        case .urgent:
            "Permission requests, questions, sign-in prompts, and stopped tasks."
        case .completion:
            "Finished agent turns and long-running background shell commands."
        case .activity:
            "Subtle cues when an agent becomes ready, starts a turn, or a pane exits."
        case .bell:
            "Soft glass-and-wood micro-ping when a program sends BEL or hits a boundary."
        }
    }
}

/// Every mastered notification sound bundled with Ottno Terminal, ordered for display in Settings.
public enum SoundCue: String, CaseIterable, Equatable, Sendable {
    case agentReady = "01-agent-ready"
    case workStarted = "02-work-started"
    case workDone = "03-work-done"
    case needsPermission = "04-needs-permission"
    case hasQuestion = "05-has-question"
    case needsSignIn = "06-needs-signin"
    case needsYou = "07-needs-you"
    case errorStopped = "08-error-stopped"
    case commandCompleted = "09-command-completed"
    case paneExited = "10-pane-exited"
    case terminalBell = "11-terminal-bell"

    public var fileName: String { "\(rawValue).wav" }

    public var title: String {
        switch self {
        case .agentReady: "Agent ready"
        case .workStarted: "Work started"
        case .workDone: "Work done"
        case .needsPermission: "Needs permission"
        case .hasQuestion: "Has a question"
        case .needsSignIn: "Needs sign-in"
        case .needsYou: "Needs you"
        case .errorStopped: "Error stopped"
        case .commandCompleted: "Command completed"
        case .paneExited: "Pane exited"
        case .terminalBell: "Terminal bell"
        }
    }

    public var triggerSummary: String {
        switch self {
        case .agentReady: "Agent enters Ready state in a pane"
        case .workStarted: "Agent begins an active turn"
        case .workDone: "Agent finishes a turn and awaits review"
        case .needsPermission: "Agent pauses for tool or command approval"
        case .hasQuestion: "Agent pauses with a question for you"
        case .needsSignIn: "Agent requires authentication"
        case .needsYou: "Agent awaits input without a specific reason"
        case .errorStopped: "Agent stops with an error"
        case .commandCompleted: "Background command (10s+) finishes"
        case .paneExited: "Shell or command process exits with output left open"
        case .terminalBell: "Terminal BEL character or boundary nudge"
        }
    }

    public var category: SoundCategory {
        switch self {
        case .needsPermission, .hasQuestion, .needsSignIn, .needsYou, .errorStopped:
            .urgent
        case .workDone, .commandCompleted:
            .completion
        case .agentReady, .workStarted, .paneExited:
            .activity
        case .terminalBell:
            .bell
        }
    }

    /// Subtle cues that can be muted while typing in the focused pane of the active window.
    public var isSubtleFocusCue: Bool {
        switch self {
        case .agentReady, .workStarted: true
        default: false
        }
    }

    /// Priority when several panes change state on the same tick; highest wins.
    public var priority: Int {
        switch self {
        case .needsPermission: 80
        case .needsSignIn: 79
        case .hasQuestion: 78
        case .needsYou: 77
        case .errorStopped: 70
        case .workDone: 60
        case .commandCompleted: 50
        case .workStarted: 40
        case .agentReady: 30
        case .paneExited: 20
        case .terminalBell: 10
        }
    }

    /// Maps a live pane state change to its sound cue. Initial discovery (`previous == nil`)
    /// produces nil so launching or hydrating panes stays silent.
    public static func transition(from previous: PaneStatus?, to next: PaneStatus) -> SoundCue? {
        guard let previous else { return nil }
        if next.kind == .exited {
            return previous.kind == .exited ? nil : .paneExited
        }
        guard next.agent != nil else { return nil }
        if previous.agent == nil, next.phase == .idle {
            return .agentReady
        }
        guard
            previous.agent != next.agent || previous.phase != next.phase
                || previous.attention != next.attention
        else { return nil }

        switch next.phase {
        case .idle:
            return nil
        case .working:
            return .workStarted
        case .done:
            return .workDone
        case .error:
            return .errorStopped
        case .needsInput:
            switch next.attention ?? .unspecified {
            case .permission: return .needsPermission
            case .question: return .hasQuestion
            case .auth: return .needsSignIn
            case .unspecified: return .needsYou
            }
        }
    }

    /// Returns the single highest-priority cue from a same-tick burst.
    public static func highestPriority<S: Sequence>(in cues: S) -> SoundCue?
    where S.Element == SoundCue {
        cues.max { $0.priority < $1.priority }
    }
}

/// One pane's resolved sound transition during a navigator refresh.
public struct PaneSoundTransition: Equatable, Sendable {
    public var paneID: PaneID
    public var cue: SoundCue
    public var status: PaneStatus
    public var isFocusedInActiveWindow: Bool

    public init(
        paneID: PaneID, cue: SoundCue, status: PaneStatus, isFocusedInActiveWindow: Bool
    ) {
        self.paneID = paneID
        self.cue = cue
        self.status = status
        self.isFocusedInActiveWindow = isFocusedInActiveWindow
    }
}
