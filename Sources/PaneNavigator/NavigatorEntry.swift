import Foundation
import TileLayout

public enum NavigatorFilter: String, CaseIterable, Equatable, Sendable {
    case all
    case needsYou
    case working

    public var title: String {
        switch self {
        case .all: "All"
        case .needsYou: "Needs you"
        case .working: "Working"
        }
    }
}

public enum NavigatorDensity: String, CaseIterable, Equatable, Sendable {
    case compact
    case rich

    public var title: String {
        switch self {
        case .compact: "Compact"
        case .rich: "Detailed"
        }
    }
}

/// Everything the sidebar shows for one pane.
public struct NavigatorEntry: Identifiable, Equatable, Sendable {
    public var id: PaneID
    public var number: Int
    public var operatorName: String?
    public var operatorNote: String?
    public var workingDirectory: String
    public var gitBranch: String?
    public var status: PaneStatus
    public var isFocused: Bool

    public init(
        id: PaneID, number: Int, operatorName: String? = nil, operatorNote: String? = nil,
        workingDirectory: String, gitBranch: String? = nil, status: PaneStatus = PaneStatus(),
        isFocused: Bool = false
    ) {
        self.id = id
        self.number = number
        self.operatorName = operatorName
        self.operatorNote = operatorNote
        self.workingDirectory = workingDirectory
        self.gitBranch = gitBranch
        self.status = status
        self.isFocused = isFocused
    }

    public var folderName: String {
        let name = (workingDirectory as NSString).lastPathComponent
        return name.isEmpty ? workingDirectory : name
    }

    public var projectTitle: String {
        gitBranch.map { "\(folderName) · \($0)" } ?? folderName
    }

    public var displayTitle: String {
        if let operatorName, !operatorName.isEmpty { return operatorName }
        if let operatorNote, !operatorNote.isEmpty { return operatorNote }
        if let sessionName = status.sessionName, !sessionName.isEmpty { return sessionName }
        switch status.kind {
        case .agent: return projectTitle
        case .command(let name): return name
        case .shell, .exited: return folderName
        }
    }

    /// The operator's own note wins; otherwise what the agent was first asked to do.
    public var intent: String? {
        if let operatorNote, !operatorNote.isEmpty { return operatorNote }
        return status.detectedIntent
    }

    public var intentIsOperatorAuthored: Bool {
        if let operatorNote, !operatorNote.isEmpty { return true }
        return false
    }

    public var attentionLevel: AttentionLevel { status.attentionLevel }

    public var accessibilityLabel: String {
        var parts = ["Pane \(number)", displayTitle]
        switch status.kind {
        case .agent(let agent):
            parts.append(status.agentDetail ?? agent.displayName)
            parts.append(status.label.lowercased())
        case .command(let name):
            parts.append("running \(name)")
        case .exited:
            parts.append("exited")
        case .shell:
            break
        }
        if let intent, intent != displayTitle { parts.append("Intent: \(intent)") }
        parts.append("in \(folderName)")
        if let gitBranch { parts.append("branch \(gitBranch)") }
        if isFocused { parts.append("focused") }
        return parts.joined(separator: ", ")
    }
}

public struct NavigatorSummary: Equatable, Sendable {
    public var needYou: Int
    public var toReview: Int
    public var working: Int
    public var agents: Int

    public init(needYou: Int = 0, toReview: Int = 0, working: Int = 0, agents: Int = 0) {
        self.needYou = needYou
        self.toReview = toReview
        self.working = working
        self.agents = agents
    }

    public init(entries: [NavigatorEntry]) {
        self.init()
        for entry in entries where entry.status.agent != nil {
            agents += 1
            switch entry.attentionLevel {
            case .urgent: needYou += 1
            case .review: toReview += 1
            case .none: break
            }
            if entry.status.phase == .working { working += 1 }
        }
    }

    /// Panes that need a decision, for the Dock badge.
    public var badgeCount: Int { needYou }

    public var text: String {
        var parts: [String] = []
        if needYou > 0 { parts.append("\(needYou) \(needYou == 1 ? "needs" : "need") you") }
        if toReview > 0 { parts.append("\(toReview) done") }
        if working > 0 { parts.append("\(working) working") }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        return agents == 0 ? "No agents running" : "All quiet"
    }
}

public struct NavigatorArrangement: Equatable, Sendable {
    public var attention: [NavigatorEntry]
    public var panes: [NavigatorEntry]

    public var isEmpty: Bool { attention.isEmpty && panes.isEmpty }

    /// Entries needing the operator come first (urgent before review, longest waiting first),
    /// followed by the rest in grid order so pane numbers read like the tile badges.
    public static func make(
        entries: [NavigatorEntry], filter: NavigatorFilter
    ) -> NavigatorArrangement {
        let ordered = entries.sorted { $0.number < $1.number }
        let attention =
            ordered
            .filter { $0.attentionLevel != .none }
            .sorted {
                if $0.attentionLevel != $1.attentionLevel {
                    return $0.attentionLevel > $1.attentionLevel
                }
                if $0.status.since != $1.status.since { return $0.status.since < $1.status.since }
                return $0.number < $1.number
            }
        let attentionIDs = Set(attention.map(\.id))
        let rest = ordered.filter { !attentionIDs.contains($0.id) }
        switch filter {
        case .all:
            return NavigatorArrangement(attention: attention, panes: rest)
        case .needsYou:
            return NavigatorArrangement(attention: attention, panes: [])
        case .working:
            return NavigatorArrangement(
                attention: [], panes: ordered.filter { $0.status.phase == .working })
        }
    }

    /// The pane to jump to next: urgent first, then unseen results. Cycles after `current`.
    public static func nextNeedingAttention(
        in entries: [NavigatorEntry], after current: PaneID?
    ) -> PaneID? {
        let queue = make(entries: entries, filter: .needsYou).attention
        guard !queue.isEmpty else { return nil }
        if let current, let index = queue.firstIndex(where: { $0.id == current }) {
            return queue[(index + 1) % queue.count].id
        }
        return queue[0].id
    }
}
