import AppKit
import PaneNavigator
import Testing
import TileLayout
import Workspace

@testable import OttnoTerminal

private let reference = Date(timeIntervalSince1970: 2_000_000)

private func copilot(
    _ state: ReportedProgramStatus.State?, kind: ReportedProgramStatus.Kind? = nil
) -> PaneSignals {
    PaneSignals(
        foregroundExecutable: "copilot", foregroundArguments: ["copilot"],
        reportedStatus: state.map { ReportedProgramStatus(app: "copilot", state: $0, kind: kind) })
}

private func pane(
    _ number: Int, signals: PaneSignals = PaneSignals(), focused: Bool = false,
    name: String? = nil, note: String? = nil
) -> NavigatorPane {
    NavigatorPane(
        id: PaneID(UInt64(number)), number: number, workingDirectory: "/tmp", name: name,
        note: note, isFocused: focused, signals: signals)
}

@MainActor
private func makeModel(
    now: @escaping () -> Date = { reference },
    lookupDelays: [Duration] = NavigatorModel.defaultLookupDelays,
    sessionReader: @escaping (AgentKind) -> (any AgentSessionReader)? = { _ in nil }
) throws -> (NavigatorModel, NavigatorPreferences, () -> Void) {
    let suite = "ai.ottno.test.navigator-model.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let preferences = NavigatorPreferences(defaults: defaults)
    preferences.readsSessionFiles = false
    let model = NavigatorModel(
        preferences: preferences, now: now, lookupDelays: lookupDelays,
        sessionReader: sessionReader)
    return (
        model, preferences,
        {
            model.invalidate()
            defaults.removePersistentDomain(forName: suite)
        }
    )
}

@MainActor
@Test func finishedWorkStaysUnseenUntilTheOperatorFocusesItInAnActiveWindow() throws {
    let (model, _, cleanup) = try makeModel()
    defer { cleanup() }
    model.update(panes: [pane(1, signals: copilot(.working)), pane(2)])
    model.update(panes: [pane(1, signals: copilot(.done)), pane(2, focused: true)])
    #expect(model.entries[0].attentionLevel == .review)
    #expect(model.summary.toReview == 1)

    // A focused pane in a window the operator is not looking at is still unseen.
    model.update(panes: [pane(1, signals: copilot(.done), focused: true), pane(2)])
    #expect(model.entries[0].attentionLevel == .review)

    model.isWindowActive = true
    #expect(model.entries[0].attentionLevel == .none)
    model.update(panes: [pane(1, signals: copilot(.done)), pane(2, focused: true)])
    #expect(model.entries[0].attentionLevel == .none)
}

@MainActor
@Test func questionsAndPermissionsStayUrgentEvenWhenFocused() throws {
    let (model, _, cleanup) = try makeModel()
    defer { cleanup() }
    model.isWindowActive = true
    model.update(panes: [
        pane(1, signals: copilot(.blocked, kind: .permission), focused: true),
        pane(2, signals: copilot(.blocked, kind: .question)),
        pane(3, signals: copilot(.working)),
    ])
    #expect(model.summary.needYou == 2)
    #expect(model.summary.badgeCount == 2)
    #expect(model.nextNeedingAttention(after: PaneID(1)) == PaneID(2))
    #expect(model.nextNeedingAttention(after: PaneID(2)) == PaneID(1))
}

@MainActor
@Test func plainShellsNeverCountAsAgentsOrNeedAttention() throws {
    let (model, _, cleanup) = try makeModel()
    defer { cleanup() }
    model.update(panes: [
        pane(1, signals: PaneSignals(foregroundExecutable: "zsh", foregroundArguments: ["zsh"]))
    ])
    #expect(model.summary.agents == 0)
    #expect(model.summary.badgeCount == 0)
    #expect(model.nextNeedingAttention(after: nil) == nil)
}

@MainActor
@Test func filterAndDensityPersistAndRouteActionsToTheGrid() throws {
    let (model, preferences, cleanup) = try makeModel()
    defer { cleanup() }
    model.filter = .needsYou
    model.density = .compact
    #expect(preferences.filter == .needsYou)
    #expect(preferences.density == .compact)
    let reopened = NavigatorModel(preferences: preferences)
    #expect(reopened.filter == .needsYou)
    #expect(reopened.density == .compact)

    var focused: [PaneID] = []
    var closed: [PaneID] = []
    var edits: [String] = []
    model.onFocusRequested = { focused.append($0) }
    model.onCloseRequested = { closed.append($0) }
    model.onLabelsEdited = { id, name, note in
        edits.append("\(id.rawValue):\(name ?? "-"):\(note ?? "-")")
    }
    model.focus(PaneID(3))
    model.close(PaneID(4))
    model.setLabels(name: "api", note: nil, for: PaneID(5))
    #expect(focused == [PaneID(3)])
    #expect(closed == [PaneID(4)])
    #expect(edits == ["5:api:-"])
}

@MainActor
@Test func unavailableFiltersShowAllPanesWithoutLosingTheSavedFilter() throws {
    let (model, preferences, cleanup) = try makeModel()
    defer { cleanup() }
    model.filter = .needsYou
    model.update(panes: [pane(1)])
    #expect(!model.showsFilters)
    #expect(model.arrangement.panes.map(\.number) == [1])
    model.update(panes: [pane(1), pane(2, signals: copilot(.blocked, kind: .question))])
    #expect(model.showsFilters)
    #expect(model.arrangement.attention.map(\.number) == [2])
    model.update(panes: [pane(1), pane(2)])
    #expect(!model.showsFilters)
    #expect(model.arrangement.panes.map(\.number) == [1, 2])
    #expect(preferences.filter == .needsYou)
}

@MainActor
@Test func operatorLabelsLeadTheCardAndAreOnlyEverTheirOwnText() throws {
    let (model, _, cleanup) = try makeModel()
    defer { cleanup() }
    model.update(panes: [
        pane(1, signals: copilot(.working), name: "build-fix", note: "Fix the flaky test")
    ])
    let entry = model.entries[0]
    #expect(entry.displayTitle == "build-fix")
    #expect(entry.intent == "Fix the flaky test")
    #expect(entry.intentIsOperatorAuthored)
}

private struct StubSessionReader: AgentSessionReader {
    var mode: AgentMode?

    func sessionLocation(forPID pid: Int32) -> URL? { nil }
    func details(at location: URL) -> AgentSessionDetails? { nil }
    func defaultMode() -> AgentMode? { mode }
}

@MainActor
@Test(arguments: AgentKind.allCases)
func sessionFileSwitchGatesTheReaderOfEveryAgent(kind: AgentKind) throws {
    var requested: [AgentKind] = []
    let configured = AgentMode(level: .plan, nativeName: "Configured")
    let (model, preferences, cleanup) = try makeModel(sessionReader: { kind in
        requested.append(kind)
        return StubSessionReader(mode: configured)
    })
    defer { cleanup() }
    let executable = kind.adapter.recognition.executables.sorted()[0]
    let agent = pane(
        1,
        signals: PaneSignals(
            foregroundExecutable: executable, foregroundPID: 4242,
            foregroundArguments: [executable]))

    model.update(panes: [agent])
    #expect(requested.isEmpty)
    #expect(model.entries[0].status.agent == kind)
    #expect(model.entries[0].status.mode == nil)

    preferences.readsSessionFiles = true
    model.update(panes: [agent, pane(2)])
    #expect(requested == [kind])
    #expect(model.entries[0].status.mode == configured)
}

/// A clock tests move by hand; session readers read it off the main actor.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    var date: Date { lock.withLock { current } }
    func advance(by interval: TimeInterval) { lock.withLock { current += interval } }
}

/// A session that appears once the clock reaches `appearsAt`, serving whatever details the
/// test sets.
private final class LateSessionReader: AgentSessionReader, @unchecked Sendable {
    private let lock = NSLock()
    private let clock: TestClock
    private let appearsAt: Date
    private var lookupCount = 0
    private var readCount = 0
    private var served: AgentSessionDetails?
    let followsChanges: Bool

    init(
        clock: TestClock, appearsAt: Date, details: AgentSessionDetails?,
        followsChanges: Bool = true
    ) {
        self.clock = clock
        self.appearsAt = appearsAt
        served = details
        self.followsChanges = followsChanges
    }

    var lookups: Int { lock.withLock { lookupCount } }
    var reads: Int { lock.withLock { readCount } }
    func serve(_ details: AgentSessionDetails?) { lock.withLock { served = details } }

    func sessionLocation(forPID pid: Int32) -> URL? {
        lock.withLock { lookupCount += 1 }
        return clock.date >= appearsAt ? URL(fileURLWithPath: "/tmp/ottno-session-\(pid)") : nil
    }

    func details(at location: URL) -> AgentSessionDetails? {
        lock.withLock {
            readCount += 1
            return served
        }
    }
    func defaultMode() -> AgentMode? { nil }
}

/// Waits up to about three seconds for detached session reads to land, running `step` (for
/// example one poll) before each check.
@MainActor
private func eventually(
    _ condition: () -> Bool, step: () -> Void = {}
) async -> Bool {
    for _ in 0..<300 {
        step()
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

private func claudePane() -> NavigatorPane {
    pane(
        1,
        signals: PaneSignals(
            foregroundExecutable: "claude", foregroundPID: 4242, foregroundArguments: ["claude"]))
}

@MainActor
@Test func sessionLookupKeepsRetryingWhileTheAgentRuns() async throws {
    let clock = TestClock(reference)
    let reader = LateSessionReader(
        clock: clock, appearsAt: reference.addingTimeInterval(40),
        details: AgentSessionDetails(sessionID: "s", initialPrompt: "Fix the flaky build"))
    let (model, preferences, cleanup) = try makeModel(
        now: { clock.date }, lookupDelays: [.zero], sessionReader: { _ in reader })
    defer { cleanup() }
    preferences.readsSessionFiles = true
    model.update(panes: [claudePane()])
    #expect(await eventually { reader.lookups == 1 })

    // Within the retry interval, polls do not look again.
    clock.advance(by: 5)
    for _ in 0..<5 {
        model.pollOnce()
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(reader.lookups == 1)

    // Past it, the running agent is looked up again, one attempt at a time.
    clock.advance(by: 11)
    #expect(await eventually({ reader.lookups == 2 }, step: { model.pollOnce() }))
    clock.advance(by: 4)
    for _ in 0..<5 {
        model.pollOnce()
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(reader.lookups == 2)
    #expect(model.entries[0].intent == nil)

    // The session appears long after the lookups made at launch, and its prompt is shown.
    clock.advance(by: 21)
    #expect(
        await eventually(
            { model.entries[0].intent == "Fix the flaky build" }, step: { model.pollOnce() }))
    #expect(reader.lookups == 3)
}

@MainActor
@Test func theFirstPromptStaysShownWhenALaterReadMissesIt() async throws {
    let clock = TestClock(reference)
    let reader = LateSessionReader(
        clock: clock, appearsAt: reference,
        details: AgentSessionDetails(
            sessionID: "s", initialPrompt: "Ship the release", mode: ClaudeCodeAdapter.plan))
    let (model, preferences, cleanup) = try makeModel(
        now: { clock.date }, lookupDelays: [.zero], sessionReader: { _ in reader })
    defer { cleanup() }
    preferences.readsSessionFiles = true
    model.update(panes: [claudePane()])
    #expect(await eventually { model.entries[0].intent == "Ship the release" })
    #expect(model.entries[0].status.mode == ClaudeCodeAdapter.plan)

    // A later read without the prompt still updates the mode, and keeps the prompt.
    reader.serve(AgentSessionDetails(sessionID: "s", mode: ClaudeCodeAdapter.auto))
    #expect(
        await eventually(
            { model.entries[0].status.mode == ClaudeCodeAdapter.auto },
            step: { model.pollOnce() }))
    #expect(model.entries[0].intent == "Ship the release")

    // So does a read that finds nothing at all, which keeps the mode as well.
    reader.serve(nil)
    let reads = reader.reads
    #expect(await eventually({ reader.reads > reads + 2 }, step: { model.pollOnce() }))
    try await Task.sleep(for: .milliseconds(50))
    #expect(model.entries[0].intent == "Ship the release")
    #expect(model.entries[0].status.mode == ClaudeCodeAdapter.auto)
}

@MainActor
@Test func theRecordedModeStaysUntilTheSessionRecordsAnother() async throws {
    let clock = TestClock(reference)
    let reader = LateSessionReader(
        clock: clock, appearsAt: reference,
        details: AgentSessionDetails(sessionID: "s", mode: ClaudeCodeAdapter.plan))
    let (model, preferences, cleanup) = try makeModel(
        now: { clock.date }, lookupDelays: [.zero], sessionReader: { _ in reader })
    defer { cleanup() }
    preferences.readsSessionFiles = true
    model.update(panes: [claudePane()])
    #expect(await eventually { model.entries[0].status.mode == ClaudeCodeAdapter.plan })

    // A read that does not reach the mode's record, as late in a long turn, keeps the mode.
    reader.serve(AgentSessionDetails(sessionID: "s", isTurnActive: true))
    #expect(
        await eventually({ model.entries[0].status.phase == .working }, step: { model.pollOnce() })
    )
    #expect(model.entries[0].status.mode == ClaudeCodeAdapter.plan)

    // A record that claims no mode clears it.
    reader.serve(AgentSessionDetails(sessionID: "s", recordsNoMode: true))
    #expect(
        await eventually({ model.entries[0].status.mode == nil }, step: { model.pollOnce() }))

    // A new session does not inherit the last one's mode.
    reader.serve(AgentSessionDetails(sessionID: "s", mode: ClaudeCodeAdapter.acceptEdits))
    #expect(
        await eventually(
            { model.entries[0].status.mode == ClaudeCodeAdapter.acceptEdits },
            step: { model.pollOnce() }))
    reader.serve(AgentSessionDetails(sessionID: "t", isTurnActive: true))
    #expect(
        await eventually({ model.entries[0].status.mode == nil }, step: { model.pollOnce() }))
    #expect(model.entries[0].status.phase == .working)
}

@MainActor
@Test func aSessionThatRecordsOnlyItsFirstPromptIsNotReadOnceThePromptIsKnown() async throws {
    let clock = TestClock(reference)
    let reader = LateSessionReader(
        clock: clock, appearsAt: reference, details: AgentSessionDetails(sessionID: "s"),
        followsChanges: false)
    let (model, preferences, cleanup) = try makeModel(
        now: { clock.date }, lookupDelays: [.zero], sessionReader: { _ in reader })
    defer { cleanup() }
    preferences.readsSessionFiles = true
    model.update(panes: [claudePane()])

    // Until the prompt is known, the session is read on every poll.
    #expect(await eventually { reader.reads == 1 })
    #expect(await eventually({ reader.reads >= 4 }, step: { model.pollOnce() }))
    reader.serve(AgentSessionDetails(sessionID: "s", initialPrompt: "Draft the plan"))
    #expect(
        await eventually(
            { model.entries[0].intent == "Draft the plan" }, step: { model.pollOnce() }))

    // Then it is not read again, and the prompt stays.
    try await Task.sleep(for: .milliseconds(50))
    let reads = reader.reads
    for _ in 0..<5 {
        model.pollOnce()
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(reader.reads == reads)
    #expect(model.entries[0].intent == "Draft the plan")
}

@MainActor
private func descendants<T: NSView>(of view: NSView, as type: T.Type) -> [T] {
    view.subviews.flatMap { subview -> [T] in
        (subview as? T).map { [$0] + descendants(of: subview, as: type) }
            ?? descendants(of: subview, as: type)
    }
}

@MainActor
@Test func paneHeaderChipAndRingMirrorTheAgentStatusWithoutChangingPlainShells() throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.navigator-header.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let controller = TerminalWindowController.forTesting(navigatorDefaults: defaults)
    defer {
        controller.grid.terminateSessions()
        controller.window?.close()
        defaults.removePersistentDomain(forName: suite)
    }
    controller.grid.onWorkspaceChanged = nil
    controller.grid.onNavigatorChanged = nil
    controller.grid.addPane()
    let views = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
        .sorted { $0.pane.number < $1.pane.number }
    #expect(views.count == 2)
    let (first, second) = (views[0], views[1])
    controller.grid.focusPane(id: first.pane.id)

    let blocked = PaneStatus.resolve(
        copilot(.blocked, kind: .permission), previous: nil, now: reference)
    second.setNavigatorStatus(blocked)
    let chip = try #require(descendants(of: second, as: PaneStatusChipView.self).first)
    #expect(chip.style?.badge == "Needs you")
    #expect(chip.style?.symbol == "hand.raised.fill")
    #expect(second.layer?.borderWidth == 2)
    #expect(second.accessibilityLabel()?.contains("Needs permission") == true)

    // The agent chip leads with the agent's own icon, then adds the mode level's symbol and
    // words once the mode is known.
    let agentChip = try #require(descendants(of: second, as: PaneAgentChipView.self).first)
    #expect(agentChip.style?.label == "Copilot")
    #expect(agentChip.style?.agent == .copilot)
    #expect(agentChip.style?.modeSymbol == nil)
    #expect(agentChip.glyphs.count == 1)
    #expect(agentChip.glyphs.first === AgentIcons.image(for: .copilot))
    #expect(AgentIcons.isBundled(.copilot))
    var planned = copilot(.blocked, kind: .permission)
    planned.foregroundArguments.append("--plan")
    second.setNavigatorStatus(PaneStatus.resolve(planned, previous: blocked, now: reference))
    #expect(agentChip.style?.label == "Copilot · Plan")
    #expect(agentChip.style?.agent == .copilot)
    #expect(agentChip.style?.modeSymbol == AgentModeLevel.plan.symbolName)
    #expect(agentChip.glyphs.count == 2)
    #expect(agentChip.glyphs.first === AgentIcons.image(for: .copilot))
    #expect(agentChip.toolTip == "Copilot plan mode")
    #expect(agentChip.accessibilityLabel() == "Agent: Copilot plan mode")
    #expect(second.accessibilityLabel()?.hasSuffix("Copilot plan mode, Needs permission") == true)

    let shellChip = try #require(descendants(of: first, as: PaneStatusChipView.self).first)
    #expect(shellChip.style == nil)
    #expect(first.navigatorStatus == nil)
    let shellAgentChip = try #require(descendants(of: first, as: PaneAgentChipView.self).first)
    #expect(shellAgentChip.style == nil)
    #expect(shellAgentChip.isHidden)

    second.setNavigatorStatus(nil)
    #expect(chip.style == nil)
    #expect(agentChip.style == nil)
    #expect(agentChip.isHidden)
    #expect(second.layer?.borderWidth == 1)
    #expect(second.accessibilityLabel()?.contains("Copilot") == false)
}

@MainActor
@Test func narrowPaneHeadersDropTheAgentsWordsBeforeTheStateAndKeepTheTitle() throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.navigator-header-width.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let controller = TerminalWindowController.forTesting(navigatorDefaults: defaults)
    defer {
        controller.grid.terminateSessions()
        controller.window?.close()
        defaults.removePersistentDomain(forName: suite)
    }
    controller.grid.onWorkspaceChanged = nil
    controller.grid.onNavigatorChanged = nil
    let view = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.addPane()
    var signals = copilot(.working)
    signals.foregroundArguments.append("--autopilot")
    view.setNavigatorStatus(PaneStatus.resolve(signals, previous: nil, now: reference))
    view.setHeaderVisible(true)
    let agentChip = try #require(descendants(of: view, as: PaneAgentChipView.self).first)
    #expect(agentChip.style?.label == "Copilot · Autopilot")
    #expect(agentChip.toolTip == "Copilot autonomous mode (Autopilot)")
    let statusChip = try #require(descendants(of: view, as: PaneStatusChipView.self).first)
    let title = try #require(
        descendants(of: view.header, as: NSTextField.self).first {
            $0.accessibilityLabel() == "Pane title"
        })

    func look(_ chip: PaneHeaderChipView) -> String {
        chip.isHidden ? "hidden" : (chip.isCompact ? "symbol" : "words")
    }
    var steps: [String] = []
    let fullWidths = (agentChip.fullWidth, statusChip.fullWidth)
    for width in stride(from: 600, through: 40, by: -2) {
        view.frame = CGRect(x: 0, y: 0, width: CGFloat(width), height: 200)
        view.layout()
        // Lay the chips out too, as a display pass would, so their widths must not drift.
        agentChip.layoutSubtreeIfNeeded()
        statusChip.layoutSubtreeIfNeeded()
        let step = "\(look(agentChip))/\(look(statusChip))"
        if steps.last != step { steps.append(step) }
        if !statusChip.isHidden { #expect(title.frame.width >= 70, "width \(width)") }
        if !agentChip.isHidden { #expect(agentChip.frame.maxX < statusChip.frame.minX) }
        // The glyphs-only agent chip fits the agent's icon and the mode's symbol side by side.
        if !agentChip.isHidden, agentChip.isCompact {
            #expect(agentChip.frame.width == agentChip.compactWidth, "width \(width)")
            #expect(agentChip.compactWidth > statusChip.compactWidth)
            #expect(agentChip.glyphs.count == 2)
            let glyphViews = descendants(of: agentChip, as: NSImageView.self)
                .filter { !$0.isHidden }
            #expect(glyphViews.count == 2)
            for glyph in glyphViews {
                #expect(agentChip.bounds.contains(glyph.frame), "width \(width)")
            }
            if glyphViews.count == 2 {
                #expect(!glyphViews[0].frame.intersects(glyphViews[1].frame))
            }
        }
    }
    #expect(
        steps == [
            "words/words", "symbol/words", "symbol/symbol", "hidden/symbol", "hidden/hidden",
        ])
    #expect(agentChip.fullWidth == fullWidths.0)
    #expect(statusChip.fullWidth == fullWidths.1)
}

@MainActor
@Test func attentionIsMirroredOnTheDockAndReachableFromTheMenus() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    let suite = "ai.ottno.test.navigator-attention.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    NavigatorPreferences(defaults: defaults).readsSessionFiles = false
    let delegate = AppDelegate.forTesting(settingsDefaults: defaults)
    delegate.makeMainMenu()
    let controller = TerminalWindowController.forTesting(navigatorDefaults: defaults)
    delegate.trackWindow(controller)
    defer {
        controller.grid.terminateSessions()
        controller.window?.close()
        application.mainMenu = previousMenu
        application.dockTile.badgeLabel = nil
        defaults.removePersistentDomain(forName: suite)
    }
    controller.grid.onWorkspaceChanged = nil
    controller.grid.onNavigatorChanged = nil
    controller.grid.addPane()

    let menus = (application.mainMenu?.items ?? []).compactMap(\.submenu)
    let paneMenu = try #require(
        menus.first { $0.item(withTitle: "Focus Next Pane Needing You") != nil })
    let next = try #require(paneMenu.item(withTitle: "Focus Next Pane Needing You"))
    #expect(next.keyEquivalent == "u")
    #expect(next.keyEquivalentModifierMask == [.command, .shift])
    let list = try #require(paneMenu.item(withTitle: "Panes Needing You")?.submenu)
    let viewMenu = try #require(menus.first { $0.item(withTitle: "Hide Navigator") != nil })
    let toggle = try #require(viewMenu.item(withTitle: "Hide Navigator"))
    #expect(toggle.keyEquivalent == "s")
    #expect(toggle.keyEquivalentModifierMask == [.command, .control])

    #expect(!delegate.validateMenuItem(next))
    list.delegate?.menuNeedsUpdate?(list)
    #expect(list.items.map(\.title) == ["No Panes Need You"])
    #expect(application.dockTile.badgeLabel == nil)

    var panes = controller.grid.navigatorPanes
    let waiting = panes[0]
    panes[0].signals = copilot(.blocked, kind: .question)
    panes[1].signals = copilot(.working)
    controller.navigator.update(panes: panes)
    #expect(application.dockTile.badgeLabel == "1")
    #expect(delegate.validateMenuItem(next))
    list.delegate?.menuNeedsUpdate?(list)
    #expect(list.items.count == 1)
    #expect(list.items[0].title.hasPrefix("Pane \(waiting.number) · "))
    #expect(list.items[0].title.contains("Has a question"))

    let jump = try #require(list.items[0].action)
    controller.grid.focusPane(id: panes[1].id)
    #expect(controller.grid.focusedPaneID == panes[1].id)
    #expect(NSApp.sendAction(jump, to: list.items[0].target, from: list.items[0]))
    #expect(controller.grid.focusedPaneID == waiting.id)

    controller.grid.focusPane(id: panes[1].id)
    let focusNext = try #require(next.action)
    #expect(NSApp.sendAction(focusNext, to: next.target, from: next))
    #expect(controller.grid.focusedPaneID == waiting.id)

    panes[0].signals = copilot(.working)
    controller.navigator.update(panes: panes)
    #expect(application.dockTile.badgeLabel == nil)
}
