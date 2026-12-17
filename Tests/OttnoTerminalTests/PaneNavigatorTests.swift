import Foundation
import Testing
import TileLayout

@testable import PaneNavigator

private let now = Date(timeIntervalSince1970: 1_000_000)

private func copilotSignals(
    state: ReportedProgramStatus.State? = nil, kind: ReportedProgramStatus.Kind? = nil,
    title: String? = nil, pid: Int32 = 4242, arguments: [String] = ["copilot"]
) -> PaneSignals {
    PaneSignals(
        foregroundExecutable: "copilot", foregroundPID: pid, foregroundArguments: arguments,
        terminalTitle: title,
        reportedStatus: state.map { ReportedProgramStatus(app: "copilot", state: $0, kind: kind) })
}

// MARK: Untrusted text

@Test func untrustedTextRemovesInvisibleAndControlCharactersAndFoldsWhitespace() {
    let spoofed = "ok\u{202E}evil\u{200B}\u{0007}\n\t  text\u{FEFF}"
    #expect(UntrustedText.sanitize(spoofed, limit: 100) == "okevil text")
    #expect(UntrustedText.sanitize("   \n\u{200B} ", limit: 10) == nil)
    #expect(UntrustedText.sanitize(nil, limit: 10) == nil)
    #expect(UntrustedText.sanitize("👩‍💻 ship it", limit: 100) == "👩‍💻 ship it")
}

@Test func untrustedTextTruncatesOnCharacterBoundariesAndBoundsWork() throws {
    #expect(UntrustedText.sanitize("abcdef", limit: 4) == "abcd…")
    #expect(UntrustedText.sanitize("abcd", limit: 4) == "abcd")
    let huge = String(repeating: "word ", count: 200_000)
    let result = try #require(UntrustedText.sanitize(huge, limit: 60))
    #expect(result.count <= 61 && result.hasSuffix("…"))
    let family = String(repeating: "👨‍👩‍👧‍👦", count: 20)
    #expect(UntrustedText.sanitize(family, limit: 5) == String(repeating: "👨‍👩‍👧‍👦", count: 5) + "…")
}

// MARK: Detection

@Test func agentDetectionHandlesNativeNodeHostedAndReportedCopilot() {
    #expect(AgentKind(executable: "copilot") == .copilot)
    #expect(AgentKind(executable: "Copilot") == .copilot)
    #expect(
        AgentKind(executable: "node", arguments: ["node", "/x/bin/copilot", "--plan"]) == .copilot)
    #expect(
        AgentKind(
            executable: "node",
            arguments: ["node", "--no-warnings", "/n/lib/node_modules/@github/copilot/index.js"])
            == .copilot)
    #expect(AgentKind(executable: "node", arguments: ["node", "server.js"]) == nil)
    #expect(AgentKind(executable: "vim") == nil)
    #expect(AgentKind(reportedApp: "Copilot") == .copilot)
    #expect(AgentKind(reportedApp: "other") == nil)
}

@Test func agentDetectionRecognizesKiroCLIAndItsBundledAgentServer() {
    #expect(AgentKind(executable: "kiro-cli") == .kiro)
    #expect(AgentKind(executable: "kiro-cli-chat") == .kiro)
    #expect(AgentKind(reportedApp: "kiro-cli") == .kiro)
    let hostedTUI = [
        "/Users/x/Library/Application Support/kiro-cli/bun",
        "--no-env-file",
        "--config=/Users/x/Library/Application Support/kiro-cli/bunfig.toml",
        "/Users/x/Library/Application Support/kiro-cli/tui.js",
        "chat",
        "-a",
    ]
    #expect(AgentKind(executable: "bun", arguments: hostedTUI) == .kiro)
    #expect(KiroAdapter().launchMode(from: hostedTUI) == KiroAdapter.trustAllTools)
    #expect(KiroAdapter().launchMode(from: ["kiro-cli-chat", "-a"]) == KiroAdapter.trustAllTools)
    #expect(
        AgentKind(
            executable: "node",
            arguments: [
                "node",
                "/Users/x/Library/Application Support/kiro-cli/kas/3.8.2-abc/node_modules"
                    + "/@kiro/agent/dist/server/acp-server.js",
            ]) == .kiro)
    #expect(AgentKind(executable: "node", arguments: ["node", "server.js"]) != .kiro)
    #expect(AgentKind(executable: "kiro") != .kiro)

    let launched = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "kiro-cli", foregroundPID: 4242,
            foregroundArguments: ["kiro-cli", "chat", "-a"]),
        previous: nil, now: now)
    #expect(launched.kind == .agent(.kiro))
    #expect(launched.phase == .idle)
    #expect(launched.source == .process)
    #expect(launched.mode == KiroAdapter.trustAllTools)
    #expect(launched.mode?.detailedName == "Unrestricted (Trust all tools)")

    let waiting = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "kiro-cli", foregroundPID: 4242,
            foregroundArguments: ["kiro-cli"],
            reportedStatus: ReportedProgramStatus(
                app: "kiro-cli", state: .blocked, kind: .permission)),
        previous: nil, now: now)
    #expect(waiting.kind == .agent(.kiro))
    #expect(waiting.phase == .needsInput)
    #expect(waiting.source == .terminalProtocol)
}

@Test func openCodeReadsItsReportsTitleAndAutoAcceptFlag() {
    #expect(AgentKind(executable: "opencode") == .opencode)
    #expect(AgentKind(executable: "opencode.exe") == .opencode)
    #expect(AgentKind(reportedApp: "opencode") == .opencode)
    #expect(AgentKind(executable: "open") == nil)
    #expect(AgentKind(executable: "node", arguments: ["node", "/x/bin/opencode"]) == nil)

    // The records and titles OpenCode 2.4.6 sent in one session, in order.
    func resolve(
        _ state: ReportedProgramStatus.State, _ reason: ReportedProgramStatus.Kind? = nil,
        message: String? = nil, title: String, after previous: PaneStatus?,
        arguments: [String] = ["opencode"]
    ) -> PaneStatus {
        PaneStatus.resolve(
            PaneSignals(
                foregroundExecutable: "opencode", foregroundPID: 4242,
                foregroundArguments: arguments, terminalTitle: title,
                reportedStatus: ReportedProgramStatus(
                    app: "opencode", state: state, kind: reason, message: message)),
            previous: previous, now: now)
    }
    let home = resolve(.idle, title: "OpenCode", after: nil)
    #expect(home.kind == .agent(.opencode))
    #expect(home.label == "Ready")
    #expect(home.sessionName == nil)
    #expect(home.agentLabel == "OpenCode")

    let untitled = resolve(.working, title: "OpenCode", after: home)
    #expect(untitled.label == "Working")
    #expect(untitled.sessionName == nil)
    let working = resolve(.working, title: "OC | Fix the login test", after: untitled)
    #expect(working.sessionName == "Fix the login test")
    #expect(working.activity == nil)
    #expect(
        NavigatorEntry(id: PaneID(1), number: 1, workingDirectory: "/tmp/app", status: working)
            .displayTitle == "Fix the login test")

    let waiting = resolve(
        .blocked, .permission, message: "Permission needs input",
        title: "OC | Fix the login test", after: working)
    #expect(waiting.label == "Needs permission")
    #expect(waiting.message == "Permission needs input")
    #expect(waiting.attentionLevel == .urgent)

    let answered = resolve(.working, title: "OC | Fix the login test", after: waiting)
    let finished = resolve(.idle, title: "OC | Fix the login test", after: answered)
    #expect(finished.label == "Done")
    #expect(finished.attentionLevel == .review)
    #expect(finished.sessionName == "Fix the login test")

    let auto = resolve(.idle, title: "OpenCode", after: nil, arguments: ["opencode", "--auto"])
    #expect(auto.mode == OpenCodeAdapter.autoAccept)
    #expect(auto.agentLabel == "OpenCode · Auto Accept")
    #expect(auto.agentDetail == "OpenCode unrestricted mode (Auto Accept)")
}

@Test func grokReadsItsReportsVersionedExecutableAndLaunchMode() {
    // The cask links `grok` to one file named for its version; the pane sees that name.
    #expect(AgentKind(executable: "agent-host-2.0.21-macos-aarch64") == .grok)
    #expect(AgentKind(executable: "grok") == .grok)
    #expect(AgentKind(reportedApp: "grok") == .grok)
    #expect(AgentKind.mayLaunch(executable: "agent-host-2.0.21-macos-aarch64"))
    #expect(AgentKind(executable: "agent") == nil)
    #expect(AgentKind(executable: "agent-host") == nil)

    // The records and titles Grok Build 2.0.21 sent in one session, in order. With subagents,
    // the terminal keeps several records and the most urgent one is reported.
    let executable = "agent-host-2.0.21-macos-aarch64"
    func resolve(
        _ state: ReportedProgramStatus.State, _ reason: ReportedProgramStatus.Kind? = nil,
        message: String? = nil, title: String, after previous: PaneStatus?,
        arguments: [String] = ["/opt/homebrew/bin/grok"]
    ) -> PaneStatus {
        PaneStatus.resolve(
            PaneSignals(
                foregroundExecutable: executable, foregroundPID: 4242,
                foregroundArguments: arguments, terminalTitle: title,
                reportedStatus: ReportedProgramStatus(
                    app: "grok", state: state, kind: reason, message: message)),
            previous: previous, now: now)
    }
    let arguments = ["/opt/homebrew/bin/grok", "--permission-mode", "default"]
    let trust = resolve(
        .blocked, .permission, message: "Trust this folder?", title: "grok", after: nil,
        arguments: arguments)
    #expect(trust.kind == .agent(.grok))
    #expect(trust.label == "Needs permission")
    #expect(trust.message == "Trust this folder?")
    #expect(trust.mode == GrokAdapter.ask)
    #expect(trust.agentLabel == "Grok · Ask")
    #expect(trust.agentDetail == "Grok ask first mode (Ask)")

    let ready = resolve(.idle, title: "grok", after: trust, arguments: arguments)
    #expect(ready.label == "Ready")
    let started = resolve(.idle, title: "grok", after: nil, arguments: arguments)
    #expect(started.label == "Ready")
    #expect(started.activity == nil)

    let working = resolve(
        .working, message: "Thinking", title: "⠼ - Thinking - grok", after: started,
        arguments: arguments)
    #expect(working.label == "Working")
    #expect(working.activity == "Thinking")
    #expect(working.sessionName == nil)

    let waiting = resolve(
        .blocked, .permission, message: "Allow Edit to note.txt?",
        title: "⚠ Action required - ⠙ - Running Write `note.txt` - Create note.txt - grok",
        after: working, arguments: arguments)
    #expect(waiting.label == "Needs permission")
    #expect(waiting.attentionLevel == .urgent)
    #expect(waiting.activity == "Running Write `note.txt`")
    // The title's session name is generated, not one the operator chose.
    #expect(waiting.sessionName == nil)

    // While a subagent works, the root reports working too.
    let subagent = resolve(
        .working, message: "Waiting for subagent…",
        title: "⠹ - Waiting for subagent… - Create note.txt - grok", after: waiting,
        arguments: arguments)
    #expect(subagent.label == "Working")
    #expect(subagent.activity == "Waiting for subagent…")

    let finished = resolve(
        .done, message: "Turn complete in 39s.", title: "Create note.txt - grok",
        after: subagent, arguments: arguments)
    #expect(finished.label == "Done")
    #expect(finished.attentionLevel == .review)
    #expect(finished.activity == nil)

    let plan = resolve(
        .idle, title: "grok", after: nil,
        arguments: ["/opt/homebrew/bin/grok", "--permission-mode", "plan"])
    #expect(plan.agentLabel == "Grok · Plan")
    let plain = resolve(.idle, title: "grok", after: nil)
    #expect(plain.mode == nil)
    #expect(plain.agentLabel == "Grok")
    let yolo = resolve(
        .idle, title: "grok", after: nil, arguments: ["/opt/homebrew/bin/grok", "--yolo"])
    #expect(yolo.agentLabel == "Grok · Always-approve")
    #expect(yolo.agentDetail == "Grok unrestricted mode (Always-approve)")
}

@Test func museReadsItsReportsVersionedExecutableAndLaunchMode() {
    // The launcher script runs one file named for its version; the pane sees that name.
    #expect(AgentKind(executable: "muse-bin-1.5.0-R11039.1") == .muse)
    #expect(AgentKind(executable: "muse") == .muse)
    #expect(AgentKind(reportedApp: "muse") == .muse)
    #expect(AgentKind.mayLaunch(executable: "muse-bin-1.5.0-R11039.1"))
    #expect(AgentKind(executable: "muse-bin") == nil)

    // The records and titles Muse Code 1.5.0 sent, in order. It reports no message, and its
    // title is the working folder's name, with a spinner while it works.
    let executable = "muse-bin-1.5.0-R11039.1"
    func resolve(
        _ state: ReportedProgramStatus.State, _ reason: ReportedProgramStatus.Kind? = nil,
        title: String, after previous: PaneStatus?,
        arguments: [String] = ["/Users/me/.local/bin/muse-bin-1.5.0-R11039.1"]
    ) -> PaneStatus {
        PaneStatus.resolve(
            PaneSignals(
                foregroundExecutable: executable, foregroundPID: 4242,
                foregroundArguments: arguments, terminalTitle: title,
                reportedStatus: ReportedProgramStatus(app: "muse", state: state, kind: reason)),
            previous: previous, now: now)
    }
    let arguments = ["/Users/me/.local/bin/muse-bin-1.5.0-R11039.1", "--yolo"]
    let signIn = resolve(.blocked, .auth, title: "app", after: nil, arguments: arguments)
    #expect(signIn.kind == .agent(.muse))
    #expect(signIn.label == "Needs sign-in")
    #expect(signIn.mode == MuseAdapter.yolo)
    #expect(signIn.agentLabel == "Muse · YOLO")
    #expect(signIn.agentDetail == "Muse unrestricted mode (YOLO)")

    let started = resolve(.idle, title: "app", after: nil, arguments: arguments)
    #expect(started.label == "Ready")
    let working = resolve(.working, title: "⠋ app", after: started, arguments: arguments)
    #expect(working.label == "Working")
    #expect(working.activity == nil)
    #expect(working.sessionName == nil)
    let asking = resolve(.blocked, .question, title: "⠙ app", after: working, arguments: arguments)
    #expect(asking.label == "Has a question")
    #expect(asking.attentionLevel == .urgent)
    // A turn ends with done whether or not the pane has focus.
    let finished = resolve(.done, title: "app", after: working, arguments: arguments)
    #expect(finished.label == "Done")
    #expect(finished.attentionLevel == .review)
    // A turn stopped with Esc reports idle.
    #expect(resolve(.idle, title: "app", after: working, arguments: arguments).label == "Ready")
    // The usage limit stops a turn with an error.
    #expect(resolve(.error, title: "app", after: working, arguments: arguments).label == "Error")

    let profile = resolve(
        .idle, title: "app", after: nil,
        arguments: ["/Users/me/.local/bin/muse", "--permission-profile", ":read-only"])
    #expect(profile.agentLabel == "Muse · Read only")
    #expect(profile.agentDetail == "Muse ask first mode (Read only)")
    let plain = resolve(.idle, title: "app", after: nil)
    #expect(plain.mode == nil)
    #expect(plain.agentLabel == "Muse")
    // The session log records the profile in force, which outranks the launch flags.
    var recorded = PaneSignals(
        foregroundExecutable: executable, foregroundPID: 4242, foregroundArguments: arguments,
        terminalTitle: "app", reportedStatus: ReportedProgramStatus(app: "muse", state: .idle))
    recorded.session = AgentSessionDetails(
        sessionID: "s", name: "release-prep", mode: MuseAdapter.autoReview)
    let fromLog = PaneStatus.resolve(recorded, previous: nil, now: now)
    #expect(fromLog.agentLabel == "Muse · Auto-review")
    #expect(fromLog.sessionName == "release-prep")
}

@Test func grokTitlesGiveActivityOnlyWhileTheSpinnerShows() {
    let adapter = GrokAdapter()
    let cases: [(String, String?)] = [
        ("⠹ - Waiting for response… - grok", "Waiting for response…"),
        ("⠸ - Responding - Quit command ends the session - grok", "Responding"),
        ("⚠ Action required - ⠧ - Running Write `/tmp/a.…", "Running Write `/tmp/a.…"),
        ("⠋ - Running Bash `ls` - Fix the build - grok", "Running Bash `ls`"),
        ("grok", nil), ("Create note.txt containing hi - grok", nil),
        ("Reply with the single word ok and nothi… - grok", nil),
        ("⚠ Action required - Trust this folder - grok", nil), ("⠹ - ", nil),
        ("⠹ Thinking - grok", nil), ("x - Thinking - grok", nil), ("", nil),
    ]
    for (title, activity) in cases {
        #expect(adapter.activity(fromTitle: title) == activity, "\(title)")
    }
}

@Test func launchArgumentsSelectModeWithPlanTakingPrecedence() {
    func mode(_ arguments: String...) -> AgentMode? {
        CopilotLaunchArguments.mode(from: ["copilot"] + arguments)
    }
    #expect(mode() == nil)
    #expect(mode("--autopilot") == CopilotAdapter.autopilot)
    #expect(mode("--plan") == CopilotAdapter.plan)
    #expect(mode("--mode", "plan") == CopilotAdapter.plan)
    #expect(mode("--mode=interactive") == CopilotAdapter.interactive)
    #expect(mode("--mode", "bogus") == nil)
    #expect(mode("--plan", "--autopilot") == CopilotAdapter.plan)
    #expect(mode("--mode") == nil)
}

// MARK: Reducer

@Test func plainShellAndOtherCommandsAreNotAgentsEvenWithStaleReports() {
    let shell = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "-zsh",
            reportedStatus: ReportedProgramStatus(app: "copilot", state: .blocked, kind: .question)),
        previous: nil, now: now)
    #expect(shell.kind == .shell)
    #expect(shell.attentionLevel == .none)

    let vim = PaneStatus.resolve(
        PaneSignals(foregroundExecutable: "vim"), previous: nil, now: now)
    #expect(vim.kind == .command("vim"))
    #expect(vim.label == "Running vim")

    let exited = PaneStatus.resolve(
        PaneSignals(foregroundExecutable: "copilot", hasExited: true), previous: nil, now: now)
    #expect(exited.kind == .exited)
}

@Test func reportedStatesMapToPhasesAndAttentionReasons() {
    let cases: [(ReportedProgramStatus.State, ReportedProgramStatus.Kind?, AgentPhase, String)] = [
        (.idle, nil, .idle, "Ready"), (.working, nil, .working, "Working"),
        (.done, nil, .done, "Done"), (.error, nil, .error, "Error"),
        (.blocked, .permission, .needsInput, "Needs permission"),
        (.blocked, .question, .needsInput, "Has a question"),
        (.blocked, .auth, .needsInput, "Needs sign-in"),
        (.blocked, nil, .needsInput, "Has a question"),
    ]
    for (state, kind, phase, label) in cases {
        let status = PaneStatus.resolve(
            copilotSignals(state: state, kind: kind), previous: nil, now: now)
        #expect(status.phase == phase)
        #expect(status.label == label)
        #expect(status.source == .terminalProtocol)
    }
}

@Test func attentionLevelsFollowPhaseAndAcknowledgement() {
    var needs = PaneStatus.resolve(
        copilotSignals(state: .blocked, kind: .permission), previous: nil, now: now)
    #expect(needs.attentionLevel == .urgent)
    needs = needs.marked(acknowledged: true)
    #expect(needs.attentionLevel == .urgent)

    let unseenDone = PaneStatus.resolve(
        copilotSignals(state: .working),
        previous: nil, now: now)
    let finished = PaneStatus.resolve(
        copilotSignals(state: .done), previous: unseenDone, now: now.addingTimeInterval(30))
    #expect(finished.attentionLevel == .review)
    #expect(finished.marked(acknowledged: true).attentionLevel == .none)

    let error = PaneStatus.resolve(
        copilotSignals(state: .error), previous: unseenDone, now: now.addingTimeInterval(30))
    #expect(error.attentionLevel == .urgent)
    #expect(error.marked(acknowledged: true).attentionLevel == .none)
}

@Test func discoveringAFinishedAgentDoesNotRaiseUnseenAttention() {
    let discovered = PaneStatus.resolve(copilotSignals(state: .done), previous: nil, now: now)
    #expect(discovered.acknowledged)
    #expect(discovered.attentionLevel == .none)
}

@Test func timestampAndAcknowledgementPersistUntilThePhaseChanges() {
    let working = PaneStatus.resolve(copilotSignals(state: .working), previous: nil, now: now)
    let later = now.addingTimeInterval(20)
    let stillWorking = PaneStatus.resolve(
        copilotSignals(state: .working, title: "Refactoring - GitHub Copilot"),
        previous: working, now: later)
    #expect(stillWorking.since == now)
    let done = PaneStatus.resolve(copilotSignals(state: .done), previous: stillWorking, now: later)
    #expect(done.since == later)
    #expect(!done.acknowledged)
    let seen = done.marked(acknowledged: true)
    let again = PaneStatus.resolve(
        copilotSignals(state: .done), previous: seen, now: later.addingTimeInterval(5))
    #expect(again.acknowledged)
    #expect(again.since == later)
}

@Test func modePrecedenceIsSessionThenLaunchFlagsThenConfiguredDefault() {
    var signals = copilotSignals(state: .idle, arguments: ["copilot", "--plan"])
    signals.defaultMode = CopilotAdapter.autopilot
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == CopilotAdapter.plan)

    signals.session = AgentSessionDetails(sessionID: "s", mode: CopilotAdapter.interactive)
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == CopilotAdapter.interactive)

    signals.session = nil
    signals.foregroundArguments = ["copilot"]
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == CopilotAdapter.autopilot)
}

@Test func claudeSessionModeOutranksItsLaunchFlagsAndTheConfiguredDefault() {
    var signals = PaneSignals(
        foregroundExecutable: "claude", foregroundPID: 4242,
        foregroundArguments: ["claude", "--permission-mode", "auto"])
    signals.defaultMode = ClaudeCodeAdapter.acceptEdits
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == ClaudeCodeAdapter.auto)

    signals.session = AgentSessionDetails(
        sessionID: "s", initialPrompt: "Tidy the docs", mode: ClaudeCodeAdapter.plan)
    let planned = PaneStatus.resolve(signals, previous: nil, now: now)
    #expect(planned.mode == ClaudeCodeAdapter.plan)
    #expect(planned.agentLabel == "Claude Code · Plan")
    #expect(planned.detectedIntent == "Tidy the docs")

    signals.session = AgentSessionDetails(sessionID: "s")
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == ClaudeCodeAdapter.auto)
    signals.foregroundArguments = ["claude"]
    #expect(
        PaneStatus.resolve(signals, previous: nil, now: now).mode == ClaudeCodeAdapter.acceptEdits)
}

@Test func codexSessionPlanModeOutranksItsLaunchFlags() {
    var signals = PaneSignals(
        foregroundExecutable: "codex", foregroundPID: 4242,
        foregroundArguments: ["codex", "-a", "never", "-s", "workspace-write"])
    #expect(
        PaneStatus.resolve(signals, previous: nil, now: now).mode
            == CodexAdapter.neverAskWorkspaceWrite)

    signals.session = AgentSessionDetails(
        sessionID: "s", initialPrompt: "Plan the migration", mode: CodexAdapter.plan)
    let planned = PaneStatus.resolve(signals, previous: nil, now: now)
    #expect(planned.mode == CodexAdapter.plan)
    #expect(planned.agentLabel == "Codex · Plan")
    #expect(planned.detectedIntent == "Plan the migration")

    signals.session = AgentSessionDetails(sessionID: "s")
    #expect(
        PaneStatus.resolve(signals, previous: nil, now: now).mode
            == CodexAdapter.neverAskWorkspaceWrite)
}

@Test func kiroVibeSessionKeepsWhatItsLaunchFlagsClaim() {
    let vibe = KiroSessionReader.details(
        sessionID: "s", session: ["agentMode": "vibe", "status": "in_progress"])
    var signals = PaneSignals(
        foregroundExecutable: "kiro-cli", foregroundPID: 4242,
        foregroundArguments: ["kiro-cli", "chat", "-a"], session: vibe)
    let trusted = PaneStatus.resolve(signals, previous: nil, now: now)
    #expect(trusted.mode == KiroAdapter.trustAllTools)
    #expect(trusted.phase == .working)
    #expect(trusted.source == .sessionFile)

    signals.session = KiroSessionReader.details(sessionID: "s", session: ["agentMode": "spec"])
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).mode == KiroAdapter.spec)
}

@Test func sessionTurnStateFillsInWhenNoTerminalReportExists() {
    var signals = copilotSignals()
    signals.session = AgentSessionDetails(sessionID: "s", isTurnActive: true)
    let status = PaneStatus.resolve(signals, previous: nil, now: now)
    #expect(status.phase == .working)
    #expect(status.source == .sessionFile)

    signals.reportedStatus = ReportedProgramStatus(app: "copilot", state: .blocked, kind: .question)
    #expect(PaneStatus.resolve(signals, previous: nil, now: now).phase == .needsInput)
}

private struct TitleStateStubAdapter: AgentAdapter {
    let kind = AgentKind.antigravity
    let displayName = "Stub"
    let recognition = AgentRecognition(executables: ["stub"])
    let stateSource = AgentStateSource.terminalTitle
    let modes = [AgentMode(level: .askFirst, nativeName: "Default")]

    func activity(fromTitle title: String) -> String? { nil }

    func titleState(fromTitle title: String) -> AgentTitleState? {
        switch title.first {
        case "◇": .ready
        case "✦": .working
        case "✋": .needsAttention
        default: nil
        }
    }
}

@Test func titleStateAdapterInfersDoneAndNeverGuessesWhyTheAgentWaits() {
    let adapter = TitleStateStubAdapter()
    func resolve(
        _ title: String, pid: Int32 = 4242, reported: ReportedProgramStatus? = nil,
        after previous: PaneStatus?
    ) -> PaneStatus {
        PaneStatus.resolve(
            PaneSignals(
                foregroundExecutable: "stub", foregroundPID: pid, foregroundArguments: ["stub"],
                terminalTitle: title, reportedStatus: reported),
            matchedAdapter: adapter, previous: previous, now: now)
    }

    let discovered = resolve("◇ Ready", after: nil)
    #expect(discovered.label == "Ready")
    #expect(discovered.source == .terminalTitle)
    #expect(discovered.activity == nil)

    let working = resolve("✦ Working", after: discovered)
    #expect(working.label == "Working")

    let waiting = resolve("✋ Action Required", after: working)
    #expect(waiting.label == "Needs you")
    #expect(waiting.attention == .unspecified)
    #expect(waiting.attentionLevel == .urgent)

    let finished = resolve("◇ Ready", after: resolve("✦ Working", after: waiting))
    #expect(finished.label == "Done")
    #expect(finished.attentionLevel == .review)
    let seen = resolve("◇ Ready", after: finished.marked(acknowledged: true))
    #expect(seen.label == "Done")
    #expect(seen.attentionLevel == .none)
    #expect(resolve("✦ Working", after: seen).label == "Working")

    #expect(resolve("◇ Ready", pid: 9, after: working).label == "Ready")
    #expect(resolve("No glyph", after: nil).source == .process)
    let reported = resolve(
        "✦ Working", reported: ReportedProgramStatus(app: nil, state: .error), after: nil)
    #expect(reported.phase == .error)
    #expect(reported.source == .terminalProtocol)
}

@Test func titleBecomesActivityAndFirstWorkingTitleBecomesTheIntentHint() {
    let idle = PaneStatus.resolve(
        copilotSignals(state: .idle, title: "GitHub Copilot"), previous: nil, now: now)
    #expect(idle.activity == nil)
    #expect(idle.promptHint == nil)

    let first = PaneStatus.resolve(
        copilotSignals(state: .working, title: "Fix the flaky login test - GitHub Copilot"),
        previous: idle, now: now)
    #expect(first.activity == "Fix the flaky login test")
    #expect(first.promptHint == "Fix the flaky login test")

    let next = PaneStatus.resolve(
        copilotSignals(state: .working, title: "Run Shell Command Echo - GitHub Copilot"),
        previous: first, now: now)
    #expect(next.activity == "Run Shell Command Echo")
    #expect(next.promptHint == "Fix the flaky login test")

    let restarted = PaneStatus.resolve(
        copilotSignals(state: .working, title: "Other - GitHub Copilot", pid: 9),
        previous: next, now: now)
    #expect(restarted.promptHint == "Other")
}

@Test func sessionPromptOutranksTheTitleHint() {
    var signals = copilotSignals(state: .working, title: "Tool Name - GitHub Copilot")
    signals.session = AgentSessionDetails(
        sessionID: "s", name: "Release", initialPrompt: "Cut v2")
    let status = PaneStatus.resolve(signals, previous: nil, now: now)
    #expect(status.detectedIntent == "Cut v2")
    #expect(status.sessionName == "Release")
}

@Test func elapsedFormatIsCompact() {
    #expect(ElapsedFormat.short(-3) == "now")
    #expect(ElapsedFormat.short(4) == "now")
    #expect(ElapsedFormat.short(42) == "42s")
    #expect(ElapsedFormat.short(7 * 60 + 5) == "7m")
    #expect(ElapsedFormat.short(2 * 3600) == "2h")
    #expect(ElapsedFormat.short(2 * 3600 + 5 * 60) == "2h 5m")
    #expect(ElapsedFormat.short(3 * 86400 + 5) == "3d")
}

// MARK: Entries and arrangement

@Test func elapsedDescriptionIsWordedForEachAgentState() {
    func described(_ state: ReportedProgramStatus.State, after seconds: Double) -> String? {
        let status = PaneStatus.resolve(copilotSignals(state: state), previous: nil, now: now)
        return status.elapsedDescription(now: now.addingTimeInterval(seconds))
    }
    #expect(described(.working, after: 1) == "just started")
    #expect(described(.working, after: 7 * 60) == "7m")
    #expect(described(.blocked, after: 2) == "just now")
    #expect(described(.blocked, after: 3 * 60) == "waiting 3m")
    #expect(described(.done, after: 2 * 60) == "2m ago")
    #expect(described(.error, after: 90) == "1m ago")
    #expect(described(.idle, after: 600) == nil)

    let shell = PaneStatus.resolve(
        PaneSignals(foregroundExecutable: "zsh", foregroundArguments: ["zsh"]), previous: nil,
        now: now)
    #expect(shell.elapsedDescription(now: now.addingTimeInterval(600)) == nil)
}

private func entry(
    _ number: Int, phase: AgentPhase = .idle, attention: AttentionReason? = nil,
    acknowledged: Bool = true, since: Double = 0, kind: PaneStatus.Kind = .agent(.copilot),
    name: String? = nil, note: String? = nil
) -> NavigatorEntry {
    NavigatorEntry(
        id: PaneID(UInt64(number)), number: number, operatorName: name, operatorNote: note,
        workingDirectory: "/tmp/project\(number)",
        status: PaneStatus(
            kind: kind, phase: phase, attention: attention,
            since: Date(timeIntervalSince1970: since),
            acknowledged: acknowledged))
}

@Test func titleAndIntentPrecedenceFavorTheOperator() {
    var item = entry(1)
    item.status.sessionName = "Session"
    item.status.initialPrompt = "Agent prompt"
    #expect(item.displayTitle == "Session")
    #expect(item.intent == "Agent prompt")
    item.operatorName = "Deploy"
    item.operatorNote = "Watch the rollout"
    #expect(item.displayTitle == "Deploy")
    #expect(item.intent == "Watch the rollout")
    #expect(item.intentIsOperatorAuthored)
    item.operatorName = nil
    #expect(item.displayTitle == "Watch the rollout")
    var unnamed = entry(2)
    #expect(unnamed.displayTitle == "project2")
    unnamed.gitBranch = "fix/resize"
    #expect(unnamed.displayTitle == "project2 · fix/resize")
    #expect(entry(3, kind: .shell).displayTitle == "project3")
    #expect(entry(4, kind: .command("make")).displayTitle == "make")
}

@Test func arrangementPutsUrgentThenReviewFirstAndKeepsGridOrderForTheRest() {
    let entries = [
        entry(1, phase: .working), entry(2, phase: .needsInput, attention: .question, since: 50),
        entry(3, phase: .done, acknowledged: false, since: 10),
        entry(4, phase: .needsInput, attention: .permission, since: 20),
        entry(5, kind: .shell), entry(6, phase: .done, acknowledged: true),
    ]
    let all = NavigatorArrangement.make(entries: entries.shuffled(), filter: .all)
    #expect(all.attention.map(\.number) == [4, 2, 3])
    #expect(all.panes.map(\.number) == [1, 5, 6])

    let needs = NavigatorArrangement.make(entries: entries, filter: .needsYou)
    #expect(needs.attention.map(\.number) == [4, 2, 3])
    #expect(needs.panes.isEmpty)

    let working = NavigatorArrangement.make(entries: entries, filter: .working)
    #expect(working.attention.isEmpty)
    #expect(working.panes.map(\.number) == [1])
}

@Test func nextNeedingAttentionCyclesThroughTheQueue() {
    let entries = [
        entry(1, phase: .needsInput, attention: .question, since: 5),
        entry(2), entry(3, phase: .needsInput, attention: .permission, since: 9),
    ]
    #expect(NavigatorArrangement.nextNeedingAttention(in: entries, after: nil) == PaneID(1))
    #expect(NavigatorArrangement.nextNeedingAttention(in: entries, after: PaneID(1)) == PaneID(3))
    #expect(NavigatorArrangement.nextNeedingAttention(in: entries, after: PaneID(3)) == PaneID(1))
    #expect(NavigatorArrangement.nextNeedingAttention(in: entries, after: PaneID(2)) == PaneID(1))
    #expect(NavigatorArrangement.nextNeedingAttention(in: [entry(2)], after: nil) == nil)
}

@Test func summaryCountsAgentsOnlyAndDescribesTheWindow() {
    #expect(NavigatorSummary(entries: []).text == "No agents running")
    let entries = [
        entry(1, phase: .needsInput, attention: .question),
        entry(2, phase: .needsInput, attention: .permission),
        entry(3, phase: .working), entry(4, phase: .working),
        entry(5, phase: .done, acknowledged: false), entry(6, kind: .shell),
    ]
    let summary = NavigatorSummary(entries: entries)
    #expect(summary.text == "2 need you · 1 done · 2 working")
    #expect(summary.badgeCount == 2)
    #expect(summary.agents == 5)
    #expect(NavigatorSummary(entries: [entries[0]]).text == "1 needs you")
    #expect(NavigatorSummary(entries: [entry(1)]).text == "All quiet")
}

@Test func accessibilityLabelDescribesTheCardInOneSentence() {
    var item = entry(3, phase: .needsInput, attention: .permission, name: "build-fix")
    item.status.mode = CopilotAdapter.plan
    item.operatorNote = "Fix CI"
    item.gitBranch = "main"
    item.isFocused = true
    #expect(
        item.accessibilityLabel
            == "Pane 3, build-fix, Copilot plan mode, needs permission, Intent: Fix CI, in project3, branch main, focused"
    )
    item.status.mode = CopilotAdapter.autopilot
    #expect(item.accessibilityLabel.contains("Copilot autonomous mode (Autopilot), needs"))
}

@Test(arguments: AgentKind.allCases)
func agentLabelNamesEveryAgentAndItsMode(kind: AgentKind) {
    let name = kind.adapter.displayName
    var status = PaneStatus(kind: .agent(kind))
    #expect(status.agentLabel == name)
    #expect(status.agentDetail == name)
    for mode in kind.adapter.modes {
        status.mode = mode
        #expect(status.agentLabel == "\(name) · \(mode.shortName)")
        let detail = status.agentDetail ?? ""
        #expect(detail.hasPrefix("\(name) \(mode.displayName.lowercased()) mode"))
        #expect(detail.localizedCaseInsensitiveContains(mode.nativeName), "\(kind) \(mode)")
    }
    status.kind = .exited
    #expect(status.agentLabel == nil)
    #expect(status.agentDetail == nil)
}

@Test func agentLabelFollowsTheResolvedModeAndIsAbsentForOtherPanes() {
    func resolve(_ executable: String, _ arguments: [String] = []) -> PaneStatus {
        PaneStatus.resolve(
            PaneSignals(foregroundExecutable: executable, foregroundArguments: arguments),
            previous: nil, now: Date(timeIntervalSince1970: 0))
    }
    let plan = resolve("copilot", ["copilot", "--plan"])
    #expect(plan.agentLabel == "Copilot · Plan")
    #expect(plan.agentDetail == "Copilot plan mode")
    let autopilot = resolve("copilot", ["copilot", "--autopilot"])
    #expect(autopilot.agentLabel == "Copilot · Autopilot")
    #expect(autopilot.agentDetail == "Copilot autonomous mode (Autopilot)")
    // A name that describes the mode rather than naming it gives way to the shared level.
    let codex = resolve("codex", ["codex", "-a", "on-request", "-s", "workspace-write"])
    #expect(codex.agentLabel == "Codex · Auto-edit")
    #expect(codex.agentDetail == "Codex auto-edit mode (On request, workspace-write)")
    #expect(resolve("claude", ["claude"]).agentLabel == "Claude Code")
    #expect(resolve("-zsh", ["-zsh"]).agentLabel == nil)
    #expect(resolve("make", ["make", "test"]).agentLabel == nil)
    #expect(resolve("make", ["make", "test"]).agentDetail == nil)
    let exited = PaneStatus.resolve(
        PaneSignals(
            foregroundExecutable: "copilot", foregroundArguments: ["copilot", "--plan"],
            hasExited: true),
        previous: nil, now: Date(timeIntervalSince1970: 0))
    #expect(exited.agentLabel == nil)
}

// MARK: Git branch

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ottno-nav-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func gitBranchResolvesBranchesDetachedHeadsAndWorktrees() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = root.appendingPathComponent("repo/sub/deeper", isDirectory: true)
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    let gitDirectory = root.appendingPathComponent("repo/.git", isDirectory: true)
    try FileManager.default.createDirectory(at: gitDirectory, withIntermediateDirectories: true)
    try "ref: refs/heads/feature/nav\n".write(
        to: gitDirectory.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
    #expect(GitBranchResolver.branch(forDirectory: repo.path) == "feature/nav")

    try "0123456789abcdef0123456789abcdef01234567\n".write(
        to: gitDirectory.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
    #expect(GitBranchResolver.branch(forDirectory: repo.path) == "0123456")

    let worktreeGit = root.appendingPathComponent("main.git/worktrees/wt", isDirectory: true)
    try FileManager.default.createDirectory(at: worktreeGit, withIntermediateDirectories: true)
    try "ref: refs/heads/wt-branch\n".write(
        to: worktreeGit.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
    let worktree = root.appendingPathComponent("wt", isDirectory: true)
    try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
    try "gitdir: \(worktreeGit.path)\n".write(
        to: worktree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
    #expect(GitBranchResolver.branch(forDirectory: worktree.path) == "wt-branch")

    let plain = root.appendingPathComponent("plain", isDirectory: true)
    try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
    #expect(GitBranchResolver.branch(forDirectory: plain.path) == nil)
}

// MARK: Copilot session reader

private func writeSession(
    root: URL, id: String, pid: Int32?, workspace: String? = nil, events: [String] = []
) throws -> URL {
    let directory = root.appendingPathComponent("session-state/\(id)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    if let pid {
        try "\(pid)".write(
            to: directory.appendingPathComponent("inuse.\(pid).lock"), atomically: true,
            encoding: .utf8)
    }
    if let workspace {
        try workspace.write(
            to: directory.appendingPathComponent("workspace.yaml"), atomically: true,
            encoding: .utf8)
    }
    if !events.isEmpty {
        try (events.joined(separator: "\n") + "\n").write(
            to: directory.appendingPathComponent("events.jsonl"), atomically: true,
            encoding: .utf8)
    }
    return directory
}

@Test func sessionReaderFindsTheSessionOwnedByAPIDAndReadsPromptModeAndTurn() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    _ = try writeSession(root: root, id: "other", pid: 111, events: [])
    let directory = try writeSession(
        root: root, id: "abc-123", pid: 4242,
        workspace: "id: abc-123\ncwd: /tmp/x\nname: \"Release train\"\nuser_named: true\n",
        events: [
            #"{"type":"session.start","data":{"x":1}}"#,
            #"{"type":"user.message","data":{"content":"Cut the\u202e release\nnow"}}"#,
            #"{"type":"assistant.turn_start","data":{"agentMode":"autopilot"}}"#,
            "not json at all",
            #"{"type":"session.mode_changed","data":{"previousMode":"autopilot","newMode":"plan"}}"#,
            #"{"type":"assistant.turn_start","data":{}}"#,
        ])
    let reader = CopilotSessionReader(root: root)
    #expect(reader.sessionDirectory(forPID: 4242)?.lastPathComponent == "abc-123")
    #expect(reader.sessionDirectory(forPID: 999) == nil)

    let details = try #require(reader.details(in: directory))
    #expect(details.sessionID == "abc-123")
    #expect(details.name == "Release train")
    #expect(details.initialPrompt == "Cut the release now")
    #expect(details.mode == CopilotAdapter.plan)
    #expect(details.isTurnActive == true)

    let ended = try writeSession(
        root: root, id: "ended", pid: 7,
        events: [
            #"{"type":"user.message","data":{"content":"Hi"}}"#,
            #"{"type":"assistant.turn_start","data":{"agentMode":"interactive"}}"#,
            #"{"type":"assistant.turn_end","data":{}}"#,
        ])
    #expect(reader.details(in: ended)?.isTurnActive == false)
    #expect(reader.details(in: ended)?.mode == CopilotAdapter.interactive)
}

@Test func sessionReaderIgnoresAutomaticNamesMissingFilesAndSymlinks() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let directory = try writeSession(
        root: root, id: "auto", pid: 5, workspace: "name: Generated title\nuser_named: false\n")
    let reader = CopilotSessionReader(root: root)
    let details = try #require(reader.details(in: directory))
    #expect(details.name == nil)
    #expect(details.initialPrompt == nil)
    #expect(details.isTurnActive == nil)

    let secret = root.appendingPathComponent("secret.jsonl")
    try #"{"type":"user.message","data":{"content":"leaked"}}"#.write(
        to: secret, atomically: true, encoding: .utf8)
    try FileManager.default.createSymbolicLink(
        at: directory.appendingPathComponent("events.jsonl"), withDestinationURL: secret)
    #expect(reader.details(in: directory)?.initialPrompt == nil)
}

@Test func sessionReaderBoundsLargeLogsAndReadsDefaultMode() throws {
    let root = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let filler = #"{"type":"tool.call","data":{"blob":"\#(String(repeating: "x", count: 2000))"}}"#
    var events = [#"{"type":"user.message","data":{"content":"Initial ask"}}"#]
    events += Array(repeating: filler, count: 400)
    events.append(#"{"type":"assistant.turn_start","data":{"agentMode":"plan"}}"#)
    let directory = try writeSession(root: root, id: "big", pid: 8, events: events)
    let reader = CopilotSessionReader(root: root)
    let details = try #require(reader.details(in: directory))
    #expect(details.initialPrompt == "Initial ask")
    #expect(details.mode == CopilotAdapter.plan)
    #expect(details.isTurnActive == true)

    #expect(reader.defaultMode() == nil)
    try #"{"defaultMode":"autopilot","other":{"secret":"x"}}"#.write(
        to: root.appendingPathComponent("settings.json"), atomically: true, encoding: .utf8)
    #expect(reader.defaultMode() == CopilotAdapter.autopilot)
}

@Test func sessionRootHonorsCopilotHomeOnlyWhenAbsolute() {
    #expect(
        CopilotSessionReader.defaultRoot(environment: ["COPILOT_HOME": "/opt/cp"]).path
            == "/opt/cp")
    #expect(
        CopilotSessionReader.defaultRoot(environment: ["COPILOT_HOME": "relative"])
            .lastPathComponent
            == ".copilot")
}
