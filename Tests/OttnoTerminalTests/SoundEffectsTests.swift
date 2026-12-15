import AppKit
import Foundation
import PaneNavigator
import TerminalKit
import Testing
import TileLayout

@testable import OttnoTerminal

private let sampleTime = Date(timeIntervalSince1970: 3_000_000)

private func agentStatus(
    _ kind: AgentKind = .copilot, phase: AgentPhase, attention: AttentionReason? = nil,
    mode: AgentMode? = nil
) -> PaneStatus {
    PaneStatus(
        kind: .agent(kind), phase: phase, attention: attention, mode: mode,
        source: .terminalProtocol, since: sampleTime, acknowledged: false, agentPID: 4242)
}

@Test func soundTransitionsMatchEveryDocumentedStateWithoutChimingOnInitialHydration() {
    let shell = PaneStatus(kind: .shell, since: sampleTime)
    let ready = agentStatus(phase: .idle)
    let working = agentStatus(phase: .working)
    let done = agentStatus(phase: .done)
    let error = agentStatus(phase: .error)
    let permission = agentStatus(phase: .needsInput, attention: .permission)
    let question = agentStatus(phase: .needsInput, attention: .question)
    let signIn = agentStatus(phase: .needsInput, attention: .auth)
    let unspecified = agentStatus(phase: .needsInput, attention: .unspecified)
    let nilAttention = agentStatus(phase: .needsInput, attention: nil)
    let exited = PaneStatus(kind: .exited, since: sampleTime)

    // Initial hydration produces no cue.
    for state in [shell, ready, working, done, error, permission, exited] {
        #expect(SoundCue.transition(from: nil, to: state) == nil)
    }

    // All 9 PaneStatus transitions map to their exact mastered sound cues.
    #expect(SoundCue.transition(from: shell, to: ready) == .agentReady)
    #expect(SoundCue.transition(from: ready, to: working) == .workStarted)
    #expect(SoundCue.transition(from: working, to: done) == .workDone)
    #expect(SoundCue.transition(from: working, to: permission) == .needsPermission)
    #expect(SoundCue.transition(from: working, to: question) == .hasQuestion)
    #expect(SoundCue.transition(from: working, to: signIn) == .needsSignIn)
    #expect(SoundCue.transition(from: working, to: unspecified) == .needsYou)
    #expect(SoundCue.transition(from: working, to: nilAttention) == .needsYou)
    #expect(SoundCue.transition(from: working, to: error) == .errorStopped)
    #expect(SoundCue.transition(from: shell, to: exited) == .paneExited)
    #expect(SoundCue.transition(from: working, to: exited) == .paneExited)

    // Unchanged states and returning from Done to idle Ready stay silent.
    #expect(SoundCue.transition(from: working, to: working) == nil)
    #expect(SoundCue.transition(from: permission, to: permission) == nil)
    #expect(SoundCue.transition(from: done, to: ready) == nil)
    #expect(SoundCue.transition(from: exited, to: exited) == nil)
}

/// Grok Build 2.0.21 reports `done` only while its pane is out of focus. These are the records
/// it sent, in order, for each kind of turn, starting from a shell in the pane.
@Test func grokChimesAtTheEndOfATurnWhetherOrNotItsPaneHasFocus() {
    typealias Report = (ReportedProgramStatus.State, ReportedProgramStatus.Kind?, String?)
    func play(_ reports: [Report]) -> (cues: [SoundCue], last: PaneStatus) {
        var status = PaneStatus.resolve(
            PaneSignals(foregroundExecutable: "-zsh", foregroundPID: 4100), previous: nil,
            now: sampleTime)
        var cues: [SoundCue] = []
        for (state, reason, message) in reports {
            let next = PaneStatus.resolve(
                PaneSignals(
                    foregroundExecutable: "agent-host-2.0.21-macos-aarch64", foregroundPID: 4242,
                    foregroundArguments: ["grok"], terminalTitle: "grok",
                    reportedStatus: ReportedProgramStatus(
                        app: "grok", state: state, kind: reason, message: message)),
                previous: status, now: sampleTime)
            if let cue = SoundCue.transition(from: status, to: next) { cues.append(cue) }
            status = next
        }
        return (cues, status)
    }
    let turn: [Report] = [
        (.idle, nil, nil), (.working, nil, "Waiting for response…"), (.working, nil, "Thinking"),
        (.working, nil, "Responding"),
    ]

    // Out of focus, Grok reports done.
    let unfocused = play(turn + [(.done, nil, "Turn complete in 11s."), (.idle, nil, nil)])
    #expect(unfocused.cues == [.agentReady, .workStarted, .workDone])
    #expect(unfocused.last.label == "Done")

    // In focus, it reports idle straight after working; that is the end of the turn too, and
    // the next report of idle keeps it done.
    let focused = play(turn + [(.idle, nil, nil), (.idle, nil, nil)])
    #expect(focused.cues == [.agentReady, .workStarted, .workDone])
    #expect(focused.last.label == "Done")
    #expect(focused.last.attentionLevel == .review)

    // A turn the operator stops, and a `!` shell command, end without a chime.
    let cancelled = play([
        (.idle, nil, nil), (.working, nil, "Thinking"), (.working, nil, "Cancelling"),
        (.idle, nil, nil),
    ])
    #expect(cancelled.cues == [.agentReady, .workStarted])
    #expect(cancelled.last.label == "Ready")
    let command = play([
        (.idle, nil, nil), (.working, nil, "Working"), (.working, nil, "sleep 2…"),
        (.working, nil, "Working"), (.idle, nil, nil),
    ])
    #expect(command.cues == [.agentReady, .workStarted])
    #expect(command.last.label == "Ready")

    // Trusting a new folder is a request, not a turn.
    let trust = play([(.blocked, .permission, "Trust this folder?"), (.idle, nil, nil)])
    #expect(trust.cues == [.needsPermission])
    #expect(trust.last.label == "Ready")
}

@MainActor
@Test func everyMasteredNotificationSoundExistsInResourcesAndLoadsCleanly() throws {
    let player = SystemSoundPlayer()
    #expect(SoundCue.allCases.count == 11)
    for cue in SoundCue.allCases {
        let url = try #require(player.soundURL(for: cue), "Missing \(cue.fileName)")
        let data = try Data(contentsOf: url)
        // Standard 48 kHz stereo PCM WAVs start with RIFF....WAVE.
        #expect(data.count > 44, "\(cue.fileName)")
        #expect(String(decoding: data.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: data[8..<12], as: UTF8.self) == "WAVE")
        let sound = try #require(NSSound(contentsOf: url, byReference: false), "\(cue.fileName)")
        #expect(sound.duration > 0.4 && sound.duration < 3.0, "\(cue.fileName)")
    }
}

@MainActor
@Test func soundEffectsCoalesceBurstsRespectCooldownFocusAndBellSuppression() throws {
    let suite = "ai.ottno.test.sound-effects.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    var clock: TimeInterval = 100
    let player = SilentSoundPlayer()
    let effects = SoundEffects(defaults: defaults, player: player, now: { clock })
    defer { effects.shutdown() }

    // Same-tick burst across 3 panes picks the single highest-priority cue (`needsPermission`).
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(1), cue: .workStarted, status: agentStatus(phase: .working),
            isFocusedInActiveWindow: false),
        PaneSoundTransition(
            paneID: PaneID(2), cue: .workDone, status: agentStatus(phase: .done),
            isFocusedInActiveWindow: false),
        PaneSoundTransition(
            paneID: PaneID(3), cue: .needsPermission,
            status: agentStatus(phase: .needsInput, attention: .permission),
            isFocusedInActiveWindow: false),
    ])
    #expect(player.played.map(\.cue) == [.needsPermission])

    // Terminal bell right after a state cue is suppressed so OSC 7501 + BEL never double-chimes.
    clock += 0.10
    effects.playBell()
    #expect(player.played.map(\.cue) == [.needsPermission])

    // Same cue within 300ms cooldown is debounced.
    clock += 0.10
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(4), cue: .needsPermission,
            status: agentStatus(phase: .needsInput, attention: .permission),
            isFocusedInActiveWindow: false)
    ])
    #expect(player.played.map(\.cue) == [.needsPermission])

    // Past 450ms, terminal bell plays cleanly.
    clock += 0.40
    effects.playBell()
    #expect(player.played.map(\.cue) == [.needsPermission, .terminalBell])

    // Subtle cues (`workStarted`, `agentReady`) in the focused active pane are muted, allowing a
    // lower-priority unmuted cue on an unfocused pane in the same tick to play instead.
    clock += 1.0
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(1), cue: .workStarted, status: agentStatus(phase: .working),
            isFocusedInActiveWindow: true),
        PaneSoundTransition(
            paneID: PaneID(2), cue: .paneExited,
            status: PaneStatus(kind: .exited, since: sampleTime),
            isFocusedInActiveWindow: false),
    ])
    #expect(player.played.map(\.cue) == [.needsPermission, .terminalBell, .paneExited])
}

@MainActor
@Test func unrestrictedModeBriefPermissionFlashDoesNotChimeWhenAutoAccepted() async throws {
    let suite = "ai.ottno.test.sound-unrestricted.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    let player = SilentSoundPlayer()
    let effects = SoundEffects(defaults: defaults, player: player, now: { 500 })
    defer { effects.shutdown() }
    var stillWaiting = true
    effects.isPaneStillWaiting = { _ in stillWaiting }

    // OpenCode in Auto Accept briefly emits `blocked` then returns to `working` within 50ms.
    let blocked = agentStatus(
        .opencode, phase: .needsInput, attention: .permission, mode: OpenCodeAdapter.autoAccept)
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(1), cue: .needsPermission, status: blocked,
            isFocusedInActiveWindow: false)
    ])
    #expect(player.played.isEmpty)
    stillWaiting = false
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(1), cue: .workStarted,
            status: agentStatus(.opencode, phase: .working, mode: OpenCodeAdapter.autoAccept),
            isFocusedInActiveWindow: true)
    ])
    try await Task.sleep(for: .milliseconds(400))
    #expect(player.played.isEmpty)

    // A required permission that stays waiting past the grace window still chimes.
    stillWaiting = true
    effects.handleTransitions([
        PaneSoundTransition(
            paneID: PaneID(2), cue: .needsPermission, status: blocked,
            isFocusedInActiveWindow: false)
    ])
    for _ in 0..<200 where player.played.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(player.played.map(\.cue) == [.needsPermission])
}

@MainActor
@Test func terminalBellCharacterTriggersPaneSessionBellCallback() async throws {
    let session = PaneSession(workingDirectory: "/tmp", environment: TestShell.environment())
    var bells = 0
    session.onBell = { bells += 1 }
    session.terminalView.feed(text: "\u{07}")
    for _ in 0..<100 where bells == 0 {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(bells == 1)
}
