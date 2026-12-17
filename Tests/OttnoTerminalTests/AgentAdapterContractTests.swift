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
        (["--mode=interactive"], "Interactive"), (["--allow-all"], "All permissions"),
        (["--yolo"], "All permissions"), (["--plan", "--allow-all"], "Plan"),
        (["--allow-all", "--assisted-approval"], nil),
        (["--allow-all", "--deny-tool=write"], nil),
        (["--allow-all", "--mode=interactive"], nil),
        (["--mode", "plan", "--mode", "autopilot"], nil),
        (["mcp", "--allow-all"], nil), (["--help", "--autopilot"], nil),
        (["--version", "--yolo"], nil), (["--acp", "--autopilot"], nil),
        (["--mode", "bogus"], nil),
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
        (["mcp", "--dangerously-skip-permissions"], nil),
        (["doctor", "--permission-mode", "auto"], nil),
        (["--help", "--permission-mode", "plan"], nil),
        (["--version", "--dangerously-skip-permissions"], nil),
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
    .opencode: [
        (["--auto"], "Auto Accept"), (["--yolo"], "Auto Accept"),
        (["--dangerously-skip-permissions"], "Auto Accept"),
        (["~/project", "--auto"], "Auto Accept"), (["--auto", "."], "Auto Accept"),
        (["-c", "--auto"], "Auto Accept"), (["--standalone", "--auto"], "Auto Accept"),
        (["-s", "mini", "--auto"], "Auto Accept"),
        (["--prompt", "serve", "--auto"], "Auto Accept"),
        (["--server=https://example.com", "--auto"], "Auto Accept"),
        (["run", "--auto", "fix the build"], "Auto Accept"), (["run", "fix the build"], nil),
        (["mini", "--auto"], nil), (["serve", "--auto"], nil), (["acp", "--auto"], nil),
        (["session", "list", "--auto"], nil), (["--auto", "--help"], nil), (["-h", "--auto"], nil),
        (["--version", "--auto"], nil), (["--completions", "zsh", "--auto"], nil),
        (["--wizard", "--auto"], nil), (["--auto=false"], nil), (["--", "--auto"], nil),
        (["--standalone"], nil), (["-c"], nil),
    ],
    .grok: [
        (["--permission-mode", "default"], "Ask"), (["--permission-mode=plan"], "Plan"),
        (["--permission-mode", "auto"], "Auto-review"),
        (["--permission-mode", "bypassPermissions"], "Always-approve"),
        (["--always-approve"], "Always-approve"), (["--yolo"], "Always-approve"),
        (["--yolo", "--permission-mode", "bypassPermissions"], "Always-approve"),
        (["fix", "the", "login", "test", "--permission-mode", "plan"], "Plan"),
        (["--permission-mode", "plan", "update the docs"], "Plan"),
        (["-m", "grok-4.6", "--permission-mode", "auto"], "Auto-review"),
        (["--cwd", "login", "--yolo"], "Always-approve"),
        (["-p", "usage", "--always-approve"], "Always-approve"),
        (["-w", "feat", "--permission-mode", "plan"], "Plan"),
        (["--worktree=help", "--yolo"], "Always-approve"),
        (["-s", "0193e9a0-0000-7000-8000-000000000000", "--yolo"], "Always-approve"),
        (["--permission-mode", "acceptEdits"], nil), (["--permission-mode", "dontAsk"], nil),
        (["--permission-mode", "Plan"], nil), (["--permission-mode", "ask"], nil),
        (["--permission-mode", "always-approve"], nil), (["--permission-mode"], nil),
        (["--permission-mode", "plan", "--permission-mode", "auto"], nil),
        (["--always-approve", "--permission-mode", "plan"], nil),
        (["--yolo", "--permission-mode", "auto"], nil),
        (["--permission-mode", "plan", "--no-plan"], nil),
        (["-r", "--yolo"], nil), (["--resume", "abc", "--permission-mode", "plan"], nil),
        (["--resume=abc", "--yolo"], nil), (["-c", "--permission-mode", "plan"], nil),
        (["--continue", "--yolo"], nil), (["-r", "abc", "--fork-session", "--yolo"], nil),
        (["--help", "--yolo"], nil), (["-h", "--permission-mode", "plan"], nil),
        (["-v", "--yolo"], nil), (["--version", "--always-approve"], nil),
        (["agent", "--always-approve", "stdio"], nil), (["dashboard", "--yolo"], nil),
        (["persist", "attach", "--yolo"], nil), (["sessions", "list", "--yolo"], nil),
        (["update", "--yolo"], nil), (["--yolo", "mcp", "list"], nil),
        (["--", "--yolo"], nil), (["--add-dir", "x"], nil), (["fix the build"], nil),
    ],
    .muse: [
        (["--permission-profile", ":read-only"], "Read only"),
        (["--permission-profile=:ask-me"], "Ask me"),
        (["--permission-profile", ":auto-review"], "Auto-review"),
        (["--permission-profile", ":unrestricted"], "YOLO"), (["--yolo"], "YOLO"),
        (["--disable-sandbox", "--permission-profile", ":ask-me"], "Ask me"),
        (["fix the login test", "--yolo"], "YOLO"), (["--model", "resume", "--yolo"], "YOLO"),
        (["-c", "sessions=1", "--yolo"], "YOLO"), (["-w", "--yolo"], "YOLO"),
        (["-w", "create", "--permission-profile", ":ask-me"], "Ask me"),
        (["--worktree", "existing", "--worktree-existing", "usage", "--yolo"], "YOLO"),
        (["--permission-profile", "ask-me"], nil), (["--permission-profile", ":Ask-Me"], nil),
        (["--permission-profile", ":team-policy"], nil), (["--permission-profile"], nil),
        (["--permission-profile", ":ask-me", "--permission-profile", ":unrestricted"], nil),
        (["--yolo", "--permission-profile", ":ask-me"], nil),
        (["--yolo", "--permission-profile", ":unrestricted"], nil),
        (["--approval-mode", "never"], nil), (["--disable-approval", "--yolo"], nil),
        (["--approval-mode=untrusted", "--permission-profile", ":ask-me"], nil),
        (["--approval-judge", "off", "--permission-profile", ":auto-review"], nil),
        (["--disable-sandbox"], nil), (["resume", "--last", "--yolo"], nil),
        (["exec", "--yolo", "fix the build"], nil), (["sessions", "--yolo"], nil),
        (["--help", "--yolo"], nil), (["-V", "--yolo"], nil), (["--version", "--yolo"], nil),
        (["--", "--yolo"], nil), (["fix the build"], nil),
    ],
]

/// Titles and the session each one names, for agents that title the terminal with a session.
private let sessionTitleFixtures: [AgentKind: [(title: String, name: String?)]] = [
    .opencode: [
        ("OC | Fix the login test", "Fix the login test"),
        ("OC | Refactor the session reader for long…", "Refactor the session reader for long…"),
        ("OpenCode", nil), ("OC | ", nil), ("Fix the login test", nil),
    ]
]

/// Titles and the state each one shows, for agents whose state source is the title.
private let titleFixtures: [AgentKind: [(title: String, state: AgentTitleState)]] = [:]

/// For agents that report `done` only some of the time, the last `working` messages after which
/// `idle` from the same process ends a turn, and those after which it does not.
private let idleTurnEndFixtures: [AgentKind: (endsTurn: [String?], endsNoTurn: [String?])] = [
    .grok: (
        endsTurn: ["Responding", "Thinking", "Running Write `note.txt`", nil],
        endsNoTurn: ["Cancelling", "Working"]
    )
]

/// Titles carrying glyph prefixes that program-status agents must not treat as state.
private let sampleStateTitles = [
    "◇  Ready (project)      ", "✦  Working… (project)", "✋  Action Required (project)",
]

private func signals(
    for kind: AgentKind, state: ReportedProgramStatus.State? = nil,
    reason: ReportedProgramStatus.Kind? = nil, message: String? = nil, title: String? = nil
) -> PaneSignals {
    let executable = kind.adapter.recognition.executables.sorted()[0]
    return PaneSignals(
        foregroundExecutable: executable, foregroundPID: 4242, foregroundArguments: [executable],
        terminalTitle: title,
        reportedStatus: state.map {
            ReportedProgramStatus(app: nil, state: $0, kind: reason, message: message)
        })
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
    for base in recognition.versionedExecutables {
        for name in ["\(base)-2.0.21-macos-aarch64", "\(base)-1", "\(base)-10.4"] {
            #expect(AgentKind(executable: name) == kind, "\(name)")
            #expect(AgentKind(executable: name.uppercased()) == kind, "\(name)")
            #expect(AgentKind.mayLaunch(executable: name), "\(name)")
        }
        // Only a version follows the base; other suffixes, and the base alone, are other programs.
        for name in [base, "\(base)-", "\(base)-daemon", "\(base)2.0", "x-\(base)-2.0"] {
            #expect(AgentKind(executable: name) == nil, "\(name)")
            #expect(!AgentKind.mayLaunch(executable: name), "\(name)")
        }
    }
    for script in recognition.hostedScripts {
        #expect(
            AgentKind(executable: "node", arguments: ["node", "--no-warnings", "/x/bin/\(script)"])
                == kind)
        #expect(
            AgentKind(
                executable: "npx",
                arguments: ["npx", "--package", "@example/pkg", "/x/bin/\(script)"])
                == kind)
    }
    for marker in recognition.hostedPathMarkers {
        #expect(AgentKind(executable: "Bun", arguments: ["bun", "/n/lib\(marker)main.js"]) == kind)
        #expect(
            AgentKind(
                executable: "bunx",
                arguments: ["bunx", "--config", "c.toml", "/n/lib\(marker)x.js"]
            ) == kind)
    }
    for app in recognition.reportedApps {
        #expect(AgentKind(reportedApp: app.uppercased()) == kind)
    }
}

@Test func noTwoAdaptersClaimTheSameExecutableScriptOrReportedApp() {
    var executables: [String: AgentKind] = [:]
    var versioned: [String: AgentKind] = [:]
    var scripts: [String: AgentKind] = [:]
    var apps: [String: AgentKind] = [:]
    for adapter in AgentRegistry.adapters {
        for name in adapter.recognition.executables {
            #expect(executables.updateValue(adapter.kind, forKey: name) == nil)
            #expect(!PaneProcessClassifier.isShell(name))
        }
        for base in adapter.recognition.versionedExecutables {
            #expect(versioned.updateValue(adapter.kind, forKey: base) == nil)
            #expect(!PaneProcessClassifier.isShell("\(base)-1"))
        }
        for name in adapter.recognition.hostedScripts {
            #expect(scripts.updateValue(adapter.kind, forKey: name) == nil)
        }
        for name in adapter.recognition.reportedApps {
            #expect(apps.updateValue(adapter.kind, forKey: name) == nil)
        }
    }
    // A versioned base never also names another agent's executable.
    for base in versioned.keys {
        #expect(executables[base] == nil || executables[base] == versioned[base])
    }
    #expect(AgentRegistry.adapters.map(\.kind) == AgentKind.allCases)
}

@Test func versionedExecutableNamesMatchOnlyABaseFollowedByAVersion() {
    let recognition = AgentRecognition(executables: ["tool"], versionedExecutables: ["tool-host"])
    #expect(recognition.matches(executable: "tool", arguments: []))
    #expect(recognition.matches(executable: "tool-host-2.0.21-macos-aarch64", arguments: []))
    #expect(recognition.matches(executable: "TOOL-HOST-3", arguments: []))
    for name in ["tool-host", "tool-host-", "tool-host-daemon", "tool-host-v2", "tool-hosts-2"] {
        #expect(!recognition.matches(executable: name, arguments: []), "\(name)")
    }
    // Without versioned names, recognition is unchanged.
    #expect(AgentRecognition(executables: ["tool"]).versionedExecutables.isEmpty)
    #expect(!AgentRecognition(executables: ["tool"]).matches(executable: "tool-2", arguments: []))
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

@Test(arguments: AgentKind.allCases)
func theEndOfATurnReadsAsDoneWhetherOrNotTheAgentReportsIt(kind: AgentKind) {
    func resolve(
        _ state: ReportedProgramStatus.State, _ reason: ReportedProgramStatus.Kind? = nil,
        message: String? = nil, after previous: PaneStatus?
    ) -> PaneStatus {
        PaneStatus.resolve(
            signals(for: kind, state: state, reason: reason, message: message),
            previous: previous, now: now)
    }
    let adapter = kind.adapter
    let started = resolve(.idle, after: nil)
    #expect(started.label == "Ready")
    let working = resolve(.working, after: started)
    let ended = resolve(adapter.reportsDone ? .done : .idle, after: working)
    #expect(ended.label == "Done")
    #expect(ended.attentionLevel == .review)
    #expect(ended.source == .terminalProtocol)

    if adapter.reportsDone {
        guard let fixture = idleTurnEndFixtures[kind] else {
            // An agent that always reports done means idle as ready.
            #expect(resolve(.idle, after: working).label == "Ready")
            return
        }
        for message in fixture.endsTurn {
            let last = resolve(.working, message: message, after: started)
            let idle = resolve(.idle, after: last)
            #expect(idle.label == "Done", "\(kind) \(message ?? "no message")")
            #expect(idle.attentionLevel == .review)
            // Done stays until the next turn, also once it has been seen.
            let seen = resolve(.idle, after: idle.marked(acknowledged: true))
            #expect(seen.label == "Done")
            #expect(seen.attentionLevel == .none)
            #expect(resolve(.working, after: seen).label == "Working")
        }
        for message in fixture.endsNoTurn {
            let last = resolve(.working, message: message, after: started)
            #expect(resolve(.idle, after: last).label == "Ready", "\(kind) \(message ?? "-")")
        }
        // A request answered without a turn, such as trusting a folder, leaves it ready.
        let asked = resolve(.blocked, .permission, after: started)
        #expect(resolve(.idle, after: asked).label == "Ready")
        #expect(resolve(.idle, after: resolve(.error, after: working)).label == "Ready")
    } else {
        // Done stays until the next turn, also once it has been seen.
        let seen = resolve(.idle, after: ended.marked(acknowledged: true))
        #expect(seen.label == "Done")
        #expect(seen.attentionLevel == .none)
        #expect(resolve(.working, after: seen).label == "Working")
        // A wait that ends without more work is also the end of a turn.
        let waiting = resolve(.blocked, .permission, after: working)
        #expect(resolve(.idle, after: waiting).label == "Done")
    }
    // Another process of the same agent starts ready.
    var restarted = signals(for: kind, state: .idle)
    restarted.foregroundPID = 9
    #expect(PaneStatus.resolve(restarted, previous: working, now: now).label == "Ready")
}

@Test(arguments: AgentKind.allCases)
func onlyAgentsThatTitleTheTerminalWithASessionNameIt(kind: AgentKind) {
    let adapter = kind.adapter
    let fixtures = sessionTitleFixtures[kind] ?? []
    let others = sessionTitleFixtures.filter { $0.key != kind }.values.joined()
    for (title, name) in fixtures + others.map({ ($0.title, nil) }) {
        #expect(adapter.sessionName(fromTitle: title) == name, "\(kind) \(title)")
        let status = PaneStatus.resolve(
            signals(for: kind, state: .working, title: title), previous: nil, now: now)
        #expect(status.sessionName == name, "\(kind) \(title)")
    }
    // A name the session files record outranks the title.
    var recorded = signals(for: kind, state: .idle, title: fixtures.first?.title)
    recorded.session = AgentSessionDetails(sessionID: "s", name: "Release")
    #expect(PaneStatus.resolve(recorded, previous: nil, now: now).sessionName == "Release")
}

@Test func reportedProgressPreservesPercentageOnlyDuringActiveOrBlockedWork() {
    let working = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "claude", foregroundPID: 42, foregroundArguments: ["claude"],
            reportedStatus: ReportedProgramStatus(
                app: "claude-code", state: .working, progress: 64)),
        previous: nil, now: now)
    #expect(working.agent == .claude)
    #expect(working.phase == .working)
    #expect(working.progress == 64)

    let remoteClaude = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "ssh", foregroundPID: 99, foregroundArguments: ["ssh", "devbox"],
            reportedStatus: ReportedProgramStatus(
                app: "claude-code", state: .blocked, kind: .permission, progress: 80)),
        previous: nil, now: now)
    #expect(remoteClaude.agent == .claude)
    #expect(remoteClaude.phase == .needsInput)
    #expect(remoteClaude.attention == .permission)
    #expect(remoteClaude.progress == 80)

    let done = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "claude", foregroundPID: 42, foregroundArguments: ["claude"],
            reportedStatus: ReportedProgramStatus(app: "claude-code", state: .done, progress: 100)),
        previous: working, now: now)
    #expect(done.phase == .done)
    #expect(done.progress == nil)
}
