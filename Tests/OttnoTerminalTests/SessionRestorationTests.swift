import AppKit
import Foundation
import PaneNavigator
import TerminalKit
import Testing
import TileLayout
import Workspace

@testable import OttnoTerminal

private struct LegacyWindow: Encodable {
    let frame: CGRect
    let workspace: WorkspaceSnapshot
}

private struct LegacySession: Encodable {
    let version = 1
    let windows: [LegacyWindow]
}

private func savedWorkspace(directory: String) -> WorkspaceSnapshot {
    let first = PaneID(11)
    let second = PaneID(18)
    let third = PaneID(23)
    return WorkspaceSnapshot(
        panes: [
            WorkspacePane(id: first, number: 1, workingDirectory: directory),
            WorkspacePane(id: second, number: 3, workingDirectory: directory),
            WorkspacePane(id: third, number: 7, workingDirectory: directory),
        ],
        layout: LayoutArrangement(
            rows: [[third, first], [second]], rowWeights: [0.6, 0.4],
            columnWeights: [[0.3, 0.7], [1]]),
        focusedPane: first)
}

@MainActor
@Test func launchStartsOneFreshPaneAndLeavesLegacyStateUntouched() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    let previousServicesProvider = application.servicesProvider
    let suite = "ai.ottno.test.fresh-launch.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let savedWindow = LegacyWindow(
        frame: CGRect(x: 120, y: 80, width: 900, height: 600),
        workspace: savedWorkspace(directory: "/tmp"))
    let saved = try JSONEncoder().encode(LegacySession(windows: [savedWindow, savedWindow]))
    let standard = UserDefaults.standard
    let previousArguments = standard.volatileDomain(forName: UserDefaults.argumentDomain)
    var arguments = previousArguments
    arguments["restorableWindows"] = saved
    arguments["restoreWindowsOnLaunch"] = true
    standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    defaults.set(true, forKey: TerminalProfileStore.offerKey)
    let delegate = AppDelegate.forTesting(
        secureKeyboardEntry: SecureKeyboardEntry(
            defaults: defaults, enableInput: { 0 }, disableInput: { 0 }),
        profileStore: TerminalProfileStore(defaults: defaults), settingsDefaults: defaults)
    defer {
        delegate.applicationWillTerminate(
            Notification(name: NSApplication.willTerminateNotification))
        for controller in delegate.windows { controller.window?.close() }
        application.mainMenu = previousMenu
        application.servicesProvider = previousServicesProvider
        standard.setVolatileDomain(previousArguments, forName: UserDefaults.argumentDomain)
        defaults.removePersistentDomain(forName: suite)
    }

    #expect(standard.data(forKey: "restorableWindows") == saved)
    #expect(!delegate.applicationShouldSaveSecureApplicationState(application))
    #expect(!delegate.applicationShouldRestoreSecureApplicationState(application))
    delegate.applicationDidFinishLaunching(
        Notification(name: NSApplication.didFinishLaunchingNotification))
    #expect(delegate.windows.count == 1)
    let controller = try #require(delegate.windows.first)
    #expect(try #require(controller.window).isRestorable == false)
    #expect(controller.grid.snapshot().panes.count == 1)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    #expect(pane.session.launch == .loginShell)
    controller.grid.addPane()
    delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(standard.data(forKey: "restorableWindows") == saved)
}

@Test func workspaceRestorationPreservesNumbersOrderAndWeights() throws {
    let snapshot = savedWorkspace(directory: "/tmp")
    var workspace = try Workspace(restoring: snapshot)
    #expect(workspace.snapshot() == snapshot)
    let added = workspace.addPane(
        workingDirectory: "/tmp", metrics: LayoutMetrics(width: 1200, height: 900))
    #expect(added.number == 2)
    #expect(added.id == PaneID(24))
    #expect(!workspace.canReopen)
}

@Test func workspaceRestorationRejectsInconsistentSnapshots() throws {
    let snapshot = savedWorkspace(directory: "/tmp")
    var duplicateNumber = snapshot
    duplicateNumber.panes[1] = WorkspacePane(
        id: PaneID(18), number: 1, workingDirectory: "/tmp")
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: duplicateNumber)
    }

    var duplicateID = snapshot
    duplicateID.panes[1] = WorkspacePane(
        id: PaneID(11), number: 3, workingDirectory: "/tmp")
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: duplicateID)
    }

    var duplicateRow = snapshot
    duplicateRow.layout.rows[0][0] = PaneID(11)
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: duplicateRow)
    }

    var invalidWeights = snapshot
    invalidWeights.layout.columnWeights[0][0] = .infinity
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: invalidWeights)
    }

    var invalidDirectory = snapshot
    invalidDirectory.panes[0].workingDirectory = "relative/path"
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: invalidDirectory)
    }

    var invalidFocus = snapshot
    invalidFocus.focusedPane = PaneID(999)
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: invalidFocus)
    }

    var wrongWeightCount = snapshot
    wrongWeightCount.layout.rowWeights.removeLast()
    #expect(throws: WorkspaceRestorationError.self) {
        try Workspace(restoring: wrongWeightCount)
    }
}

@MainActor
@Test func restoredPanesStartFreshShellsAndFallbackForMissingFolders() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(startInitialPane: false)
    let window = try #require(controller.window)
    defer { window.close() }
    let home = PaneSession.resolveDirectory(TestShell.home, home: TestShell.home).path
    var snapshot = savedWorkspace(directory: home)
    snapshot.panes[1].workingDirectory = "/ottno-missing-\(UUID().uuidString)"
    try controller.grid.restoreWorkspace(snapshot)
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(panes.count == 3)
    #expect(panes.allSatisfy { $0.session.launch == .loginShell })
    let fallback = try #require(panes.first { $0.pane.number == 3 })
    #expect(fallback.session.didFallbackToHome)
    #expect(fallback.session.workingDirectory == home)
    snapshot.panes[1].workingDirectory = home
    #expect(controller.grid.snapshot() == snapshot)
    #expect(window.title == home)
    #expect(window.subtitle == "3 panes")
    #expect(window.tabbingMode == .disallowed)
    controller.grid.layout()
    #expect(controller.grid.snapshot().layout == snapshot.layout)
}

@Test func paneLabelsRoundTripAndSnapshotsSavedWithoutThemStillRestore() throws {
    var snapshot = savedWorkspace(directory: "/tmp")
    snapshot.panes[0].name = "build-fix"
    snapshot.panes[0].note = "Make the flaky test deterministic"
    let encoded = try JSONEncoder().encode(snapshot)
    #expect(try JSONDecoder().decode(WorkspaceSnapshot.self, from: encoded) == snapshot)
    #expect(try Workspace(restoring: snapshot).snapshot() == snapshot)

    var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var panes = try #require(object["panes"] as? [[String: Any]])
    for index in panes.indices {
        panes[index].removeValue(forKey: "name")
        panes[index].removeValue(forKey: "note")
    }
    object["panes"] = panes
    let legacy = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(WorkspaceSnapshot.self, from: legacy)
    #expect(decoded.panes.allSatisfy { $0.name == nil && $0.note == nil })
    #expect(decoded.panes.map(\.id) == snapshot.panes.map(\.id))
}

@MainActor
@Test func paneLabelsAreSanitizedPersistedAndSurviveRestoration() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(startInitialPane: false)
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    var snapshot = savedWorkspace(directory: "/tmp")
    snapshot.panes[0].name = "  api\u{202E}\u{0007}\n server  "
    snapshot.panes[0].note = String(repeating: "x", count: 900)
    snapshot.panes[1].name = " \u{200B} "
    try controller.grid.restoreWorkspace(snapshot)
    controller.grid.onNavigatorChanged = nil

    var restored = controller.grid.snapshot()
    #expect(restored.panes[0].name == "api server")
    let note = try #require(restored.panes[0].note)
    #expect(note.hasSuffix("…"))
    #expect(note.count <= UntrustedText.noteLimit + 1)
    #expect(restored.panes[1].name == nil)

    var changes = 0
    controller.grid.onWorkspaceChanged = { changes += 1 }
    controller.grid.setLabels(name: "worker", note: "Watch the queue", for: PaneID(18))
    #expect(changes == 1)
    controller.grid.setLabels(name: "   ", note: nil, for: PaneID(18))
    restored = controller.grid.snapshot()
    #expect(restored.panes[1].name == nil)
    #expect(restored.panes[1].note == nil)
    controller.grid.setLabels(name: "ignored", note: nil, for: PaneID(999))
    #expect(changes == 2)

    let encoded = try JSONEncoder().encode(controller.grid.snapshot())
    let reloaded = try JSONDecoder().decode(WorkspaceSnapshot.self, from: encoded)
    #expect(reloaded.panes[0].name == "api server")
}
