import Foundation
import Testing

@testable import PaneNavigator

// The checks every agent adapter must pass. Supporting another agent means registering its
// adapter in `AgentKind` and adding its rows to the fixtures below, not writing new checks.

private let now = Date(timeIntervalSince1970: 1_500_000)

/// Command lines and the mode each one asks for, by the agent's own name for that mode.
private let launchFixtures: [AgentKind: [(arguments: [String], mode: String?)]] = [
    .copilot: [
        (["--autopilot"], "Autopilot"), (["--plan"], "Plan"), (["--mode", "plan"], "Plan"),
        (["--mode=interactive"], "Interactive"), (["--mode", "bogus"], nil),
        (["--plan", "--autopilot"], "Plan"), (["--mode"], nil),
    ],
    .claude: [
        (["--permission-mode", "manual"], "Manual"), (["--permission-mode=plan"], "Plan"),
        (["--permission-mode", "acceptEdits"], "Accept Edits"),
        (["--permission-mode", "auto"], "Auto"), (["--permission-mode", "dontAsk"], "Don't Ask"),
        (["--permission-mode", "bypassPermissions"], "Bypass Permissions"),
        (["--dangerously-skip-permissions"], "Bypass Permissions"),
        (
            ["--dangerously-skip-permissions", "--permission-mode", "bypassPermissions"],
            "Bypass Permissions"
        ),
        (["--dangerously-skip-permissions", "--permission-mode", "plan"], nil),
        (["--permission-mode", "plan", "--permission-mode", "auto"], nil),
        (["--allow-dangerously-skip-permissions"], nil), (["--permission-mode", "bogus"], nil),
        (["--permission-mode"], nil), (["--", "--permission-mode", "plan"], nil),
    ],
    .codex: [
        (["-a", "on-request", "-s", "read-only"], "On request, read-only"),
        (
            ["--ask-for-approval=on-request", "--sandbox", "workspace-write"],
            "On request, workspace-write"
        ),
        (["-a", "never", "-s", "read-only"], "Never ask, read-only"),
        (["-s", "workspace-write", "-a", "never"], "Never ask, workspace-write"),
        (["-a", "never", "--sandbox=danger-full-access"], "Never ask, full access"),
        (["--approve-for-me"], "Approve for me"),
        (["--dangerously-bypass-approvals-and-sandbox"], "Bypass approvals and sandbox"),
        (["-a", "never"], nil), (["-s", "workspace-write"], nil),
        (["-a", "on-request", "-s", "danger-full-access"], nil),
        (["--approve-for-me", "-a", "never"], nil),
        (["-a", "never", "-a", "on-request", "-s", "read-only"], nil),
        (["-a", "sometimes", "-s", "read-only"], nil),
    ],
    .antigravity: [
        (["--mode", "plan"], "Plan"), (["--mode=accept-edits"], "Accept Edits"),
        (["--mode", "auto"], "Auto"), (["--mode=AUTO"], "Auto"),
        (["--dangerously-skip-permissions"], "Always Proceed"),
        (["--sandbox", "--mode", "auto"], "Auto"), (["--sandbox"], nil),
        (["--dangerously-skip-permissions", "--mode", "plan"], nil),
        (["--mode", "plan", "--mode", "auto"], nil), (["--mode", "default"], nil),
        (["--mode", "bogus"], nil), (["--mode"], nil), (["--", "--mode", "plan"], nil),
    ],
    .kiro: [
        (["chat", "-a"], "Trust all tools"), (["chat", "--trust-all-tools"], "Trust all tools"),
        (["-v", "chat", "-a", "fix login"], "Trust all tools"),
        (["chat", "-a", "--mode", "default"], "Trust all tools"),
        (["chat", "--mode=default", "-a"], "Trust all tools"), (["--cloud"], "Cloud sandbox"),
        (["--repo", "owner/repo", "--cloud"], "Cloud sandbox"),
        (["chat", "--cloud", "-a"], "Cloud sandbox"),
        (["chat", "--cloud", "--trust-tools=fs_read"], "Cloud sandbox"),
        (["-a"], nil), (["--mode", "default", "--cloud"], nil),
        (["crew", "-a"], nil), (["crew", "--cloud"], nil), (["mcp", "list"], nil),
        (["chat", "--sessions", "-a"], nil), (["chat", "--sessions", "--cloud"], nil),
        (["chat", "--list-models", "-a"], nil), (["chat", "-l", "--cloud"], nil),
        (["chat", "--list-sessions", "--cloud"], nil), (["chat", "-d", "abc", "-a"], nil),
        (["--version", "--cloud"], nil), (["chat", "-h", "-a"], nil),
        (["chat", "--mode", "spec"], nil), (["chat", "--mode", "default"], nil),
        (["chat", "-a", "--mode", "spec"], nil), (["chat", "--cloud", "--mode=spec"], nil),
        (["chat", "-a", "--trust-tools=fs_read"], nil), (["chat", "-a", "--trust-tools="], nil),
        (["chat", "--trust-tools", "fs_read,fs_write"], nil),
        (["chat", "-a", "--mode", "bogus"], nil),
        (["chat", "-a", "--mode", "default", "--mode", "spec"], nil),
        (["chat", "-a", "--mode"], nil), (["--agent", "reviewer"], nil),
        (["chat", "--agent", "reviewer", "-a"], nil), (["chat", "--agent=reviewer", "-a"], nil),
        (["--agent", "reviewer", "--cloud"], nil), (["chat", "-r", "-a"], nil),
        (["chat", "--resume", "--cloud"], nil), (["chat", "--resume-id", "abc", "-a"], nil),
        (["chat", "--resume-picker", "-a"], nil), (["--resume-picker", "--cloud"], nil),
        (["--list", "--cloud"], nil), (["chat", "--", "-a"], nil),
    ],
]

/// Titles and the state each one shows, for agents whose state source is the title.
private let titleFixtures: [AgentKind: [(title: String, state: AgentTitleState)]] = [:]

/// Titles carrying glyph prefixes that program-status agents must not treat as state.
private let sampleStateTitles = [
    "◇  Ready (project)      ", "✦  Working… (project)", "✋  Action Required (project)",
]

private func signals(
    for kind: AgentKind, state: ReportedProgramStatus.State? = nil,
    reason: ReportedProgramStatus.Kind? = nil, title: String? = nil
) -> PaneSignals {
    let executable = kind.adapter.recognition.executables.sorted()[0]
    return PaneSignals(
        foregroundExecutable: executable, foregroundPID: 4242, foregroundArguments: [executable],
        terminalTitle: title,
        reportedStatus: state.map { ReportedProgramStatus(app: nil, state: $0, kind: reason) })
}

@Test(arguments: AgentKind.allCases)
func adapterIsRecognizedByItsExecutablesHostedScriptsAndReportedApps(kind: AgentKind) {
    let adapter = kind.adapter
    let recognition = adapter.recognition
    #expect(adapter.kind == kind)
    #expect(!adapter.displayName.isEmpty)
    #expect(!recognition.executables.isEmpty)
    for name in recognition.executables {
        #expect(AgentKind(executable: name) == kind)
        #expect(AgentKind(executable: name.uppercased()) == kind)
        #expect(AgentKind.mayLaunch(executable: name))
    }
    for script in recognition.hostedScripts {
        #expect(
            AgentKind(executable: "node", arguments: ["node", "--no-warnings", "/x/bin/\(script)"])
                == kind)
    }
    for marker in recognition.hostedPathMarkers {
        #expect(AgentKind(executable: "Bun", arguments: ["bun", "/n/lib\(marker)main.js"]) == kind)
    }
    for app in recognition.reportedApps {
        #expect(AgentKind(reportedApp: app.uppercased()) == kind)
    }
}

@Test func noTwoAdaptersClaimTheSameExecutableScriptOrReportedApp() {
    var executables: [String: AgentKind] = [:]
    var scripts: [String: AgentKind] = [:]
    var apps: [String: AgentKind] = [:]
    for adapter in AgentRegistry.adapters {
        for name in adapter.recognition.executables {
            #expect(executables.updateValue(adapter.kind, forKey: name) == nil)
            #expect(!PaneProcessClassifier.isShell(name))
        }
        for name in adapter.recognition.hostedScripts {
            #expect(scripts.updateValue(adapter.kind, forKey: name) == nil)
        }
        for name in adapter.recognition.reportedApps {
            #expect(apps.updateValue(adapter.kind, forKey: name) == nil)
        }
    }
    #expect(AgentRegistry.adapters.map(\.kind) == AgentKind.allCases)
}

@Test(arguments: AgentKind.allCases)
func reportedStatesReadTheSameForEveryAgent(kind: AgentKind) {
    let cases: [(ReportedProgramStatus.State, ReportedProgramStatus.Kind?, AgentPhase, String)] = [
        (.idle, nil, .idle, "Ready"), (.working, nil, .working, "Working"),
        (.done, nil, .done, "Done"), (.error, nil, .error, "Error"),
        (.blocked, .permission, .needsInput, "Needs permission"),
        (.blocked, .question, .needsInput, "Has a question"),
        (.blocked, .auth, .needsInput, "Needs sign-in"),
    ]
    for (state, reason, phase, label) in cases {
        let status = PaneStatus.resolve(
            signals(for: kind, state: state, reason: reason), previous: nil, now: now)
        #expect(status.kind == .agent(kind))
        #expect(status.phase == phase)
        #expect(status.label == label)
        #expect(status.source == .terminalProtocol)
    }
}

@Test(arguments: AgentKind.allCases)
func staleReportNeverTurnsAShellIntoAnAgent(kind: AgentKind) {
    for app in kind.adapter.recognition.reportedApps {
        let status = PaneStatus.resolve(
            PaneSignals(
                foregroundExecutable: "-zsh",
                reportedStatus: ReportedProgramStatus(app: app, state: .blocked, kind: .question)),
            previous: nil, now: now)
        #expect(status.kind == .shell)
        #expect(status.attentionLevel == .none)
    }
}

@Test(arguments: AgentKind.allCases)
func everyModeMapsToASharedLevelUnderItsOwnName(kind: AgentKind) {
    let modes = kind.adapter.modes
    #expect(!modes.isEmpty)
    #expect(Set(modes.map { $0.nativeName.lowercased() }).count == modes.count)
    for mode in modes {
        #expect(!mode.nativeName.isEmpty)
        #expect(mode.displayName == mode.level.displayName)
        #expect(mode.detailedName.hasPrefix(mode.displayName))
        // The chip shows the agent's own name when it is short, and the level otherwise.
        #expect([mode.nativeName, mode.displayName].contains(mode.shortName))
        #expect(mode.shortName.count <= AgentMode.shortNameLimit)
    }
}

@Test func sharedModeLabelKeepsTheAgentsOwnNameAsDetail() {
    #expect(CopilotAdapter.autopilot.displayName == "Autonomous")
    #expect(CopilotAdapter.autopilot.detailedName == "Autonomous (Autopilot)")
    #expect(CopilotAdapter.interactive.detailedName == "Ask first (Interactive)")
    #expect(CopilotAdapter.plan.detailedName == "Plan")
    #expect(CopilotAdapter.autopilot.shortName == "Autopilot")
    #expect(KiroAdapter.spec.shortName == "Spec")
    #expect(ClaudeCodeAdapter.acceptEdits.shortName == "Accept Edits")
    #expect(ClaudeCodeAdapter.bypassPermissions.shortName == "Unrestricted")
    #expect(CodexAdapter.approveForMe.shortName == "Approve for me")
    #expect(CodexAdapter.onRequestWorkspaceWrite.shortName == "Auto-edit")
}

@Test(arguments: AgentKind.allCases)
func launchFlagsSelectTheDocumentedModeAndSilenceMeansNoClaim(kind: AgentKind) throws {
    let adapter = kind.adapter
    let executable = adapter.recognition.executables.sorted()[0]
    #expect(adapter.launchMode(from: [executable]) == nil)
    #expect(adapter.launchMode(from: []) == nil)
    let fixtures = try #require(launchFixtures[kind], "Add launch fixtures for \(kind).")
    for fixture in fixtures {
        let mode = adapter.launchMode(from: [executable] + fixture.arguments)
        #expect(mode?.nativeName == fixture.mode, "\(kind) \(fixture.arguments)")
        if let mode { #expect(adapter.modes.contains(mode)) }
        var hosted = signals(for: kind, state: .idle)
        hosted.foregroundArguments = [executable] + fixture.arguments
        #expect(PaneStatus.resolve(hosted, previous: nil, now: now).mode == mode)
    }
}

@Test(arguments: AgentKind.allCases)
func titlesCarryStateOnlyForAgentsWhoseStateSourceIsTheTitle(kind: AgentKind) throws {
    let adapter = kind.adapter
    switch adapter.stateSource {
    case .programStatus:
        for title in sampleStateTitles + titleFixtures.values.joined().map(\.title) {
            let status = PaneStatus.resolve(
                signals(for: kind, title: title), previous: nil, now: now)
            #expect(status.phase == .idle)
            #expect(status.source == .process)
        }
    case .terminalTitle:
        let fixtures = try #require(titleFixtures[kind], "Add title fixtures for \(kind).")
        #expect(Set(fixtures.map(\.state)) == [.ready, .working, .needsAttention])
        for fixture in fixtures {
            let status = PaneStatus.resolve(
                signals(for: kind, title: fixture.title), previous: nil, now: now)
            #expect(status.source == .terminalTitle)
            #expect(status.activity == nil)
            let reported = PaneStatus.resolve(
                signals(for: kind, state: .error, title: fixture.title), previous: nil, now: now)
            #expect(reported.phase == .error)
            #expect(reported.source == .terminalProtocol)
        }
        #expect(
            PaneStatus.resolve(signals(for: kind, title: "No glyph"), previous: nil, now: now)
                .source == .process)
    }
}

@Test(arguments: AgentKind.allCases.filter { $0.adapter.stateSource == .terminalTitle })
func titleStateInfersDoneAndNeverGuessesWhyTheAgentWaits(kind: AgentKind) throws {
    let fixtures = try #require(titleFixtures[kind])
    func title(_ state: AgentTitleState) throws -> String {
        try #require(fixtures.first { $0.state == state }).title
    }
    func resolve(_ state: AgentTitleState, after previous: PaneStatus?) throws -> PaneStatus {
        PaneStatus.resolve(
            signals(for: kind, title: try title(state)), previous: previous, now: now)
    }

    let discovered = try resolve(.ready, after: nil)
    #expect(discovered.label == "Ready")
    let working = try resolve(.working, after: discovered)
    #expect(working.label == "Working")

    let waiting = try resolve(.needsAttention, after: working)
    #expect(waiting.label == "Needs you")
    #expect(waiting.attention == .unspecified)
    #expect(waiting.attentionLevel == .urgent)

    let finished = try resolve(.ready, after: try resolve(.working, after: waiting))
    #expect(finished.label == "Done")
    #expect(finished.attentionLevel == .review)
    let seen = try resolve(.ready, after: finished.marked(acknowledged: true))
    #expect(seen.label == "Done")
    #expect(seen.attentionLevel == .none)
    #expect(try resolve(.working, after: seen).label == "Working")

    var restarted = signals(for: kind, title: try title(.ready))
    restarted.foregroundPID = 9
    #expect(PaneStatus.resolve(restarted, previous: working, now: now).label == "Ready")

    let other = PaneStatus.resolve(
        PaneSignals(foregroundExecutable: "vim", terminalTitle: try title(.needsAttention)),
        previous: nil, now: now)
    #expect(other.kind == .command("vim"))
    #expect(other.attentionLevel == .none)
}
