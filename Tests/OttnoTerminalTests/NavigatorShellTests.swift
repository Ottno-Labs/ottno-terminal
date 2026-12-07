import AppKit
import PaneNavigator
import Testing
import TileLayout
import Workspace

@testable import OttnoTerminal
@testable import TerminalKit

@MainActor
private func makeController(
    visible: Bool? = true, width: CGFloat? = nil
) throws -> (TerminalWindowController, UserDefaults, () -> Void) {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.navigator.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let preferences = NavigatorPreferences(defaults: defaults)
    preferences.visibilityOverride = visible
    if let width { preferences.width = width }
    let controller = TerminalWindowController.forTesting(navigatorDefaults: defaults)
    controller.window?.isReleasedWhenClosed = false
    return (
        controller, defaults,
        {
            controller.grid.terminateSessions()
            controller.window?.close()
            defaults.removePersistentDomain(forName: suite)
        }
    )
}

@MainActor
private func paneFrames(_ grid: TerminalGridView) -> [Int: CGRect] {
    var result: [Int: CGRect] = [:]
    for pane in grid.subviews.compactMap({ $0 as? TerminalPaneView }) {
        result[pane.pane.number] = pane.frame
    }
    return result
}

@MainActor
@Test func windowOpensWithAnUnchangedTilingAreaBesideTheSidebar() throws {
    let (controller, _, cleanup) = try makeController()
    defer { cleanup() }
    #expect(controller.isNavigatorVisible)
    #expect(controller.grid.bounds.size == NSSize(width: 900, height: 600))
    let sidebarWidth = controller.shell.sidebarWidth
    #expect(sidebarWidth >= NavigatorPreferences.widthRange.lowerBound)
    #expect(abs(sidebarWidth - NavigatorPreferences.defaultWidth) < 1, "Divider at \(sidebarWidth)")
    #expect(controller.chromeSize.width >= sidebarWidth)
    #expect(controller.chromeSize.height > 0)
}

@MainActor
@Test func hiddenSidebarOpensWithTheSameTilingArea() throws {
    let (controller, _, cleanup) = try makeController(visible: false)
    defer { cleanup() }
    #expect(!controller.isNavigatorVisible)
    #expect(controller.grid.bounds.size == NSSize(width: 900, height: 600))
    #expect(controller.chromeSize.width == 0)
}

@MainActor
@Test func tilesLayOutIdenticallyWhetherTheSidebarIsShownOrHidden() throws {
    let (shown, _, cleanupShown) = try makeController(visible: true)
    let (hidden, _, cleanupHidden) = try makeController(visible: false)
    defer {
        cleanupShown()
        cleanupHidden()
    }
    for controller in [shown, hidden] {
        controller.resizeWindow(toGridSize: NSSize(width: 1000, height: 700))
        for _ in 0..<3 { controller.grid.addPane() }
        controller.grid.layoutSubtreeIfNeeded()
    }
    #expect(shown.grid.bounds.size == hidden.grid.bounds.size)
    #expect(paneFrames(shown.grid) == paneFrames(hidden.grid))
    #expect(paneFrames(shown.grid).count == 4)
}

@MainActor
@Test func windowResizeConstrainsTheGridNotTheWholeContentArea() throws {
    let (controller, _, cleanup) = try makeController()
    defer { cleanup() }
    let window = try #require(controller.window)
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let chrome = controller.chromeSize
    let minimum = try #require(controller.grid.singlePaneMinimumSize())
    #expect(window.contentMinSize.width == minimum.width + chrome.width)
    #expect(window.contentMinSize.height == minimum.height + chrome.height)

    let tooNarrow = NSSize(width: 100 + chrome.width, height: 900 + chrome.height)
    let frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: tooNarrow))
    let constrained = controller.windowWillResize(window, to: frame.size)
    let content = window.contentRect(forFrameRect: NSRect(origin: .zero, size: constrained))
    #expect(content.width - chrome.width >= minimum.width)
    #expect(content.height - chrome.height >= minimum.height)
    #expect(content.height <= tooNarrow.height)
}

@MainActor
@Test func showingTheSidebarGrowsTheWindowOnlyWhenTheTilesNoLongerFit() throws {
    let (controller, _, cleanup) = try makeController(visible: false)
    defer { cleanup() }
    let window = try #require(controller.window)
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let roomyFrame = window.frame
    controller.setNavigatorVisible(true, animated: false)
    #expect(controller.isNavigatorVisible)
    #expect(window.frame.size == roomyFrame.size)
    #expect(controller.grid.bounds.width < 900)

    let minimum = try #require(controller.grid.singlePaneMinimumSize())
    controller.setNavigatorVisible(false, animated: false)
    controller.resizeWindow(toGridSize: NSSize(width: minimum.width, height: 600))
    let tightWidth = window.frame.width
    controller.setNavigatorVisible(true, animated: false)
    #expect(window.frame.width > tightWidth)
    #expect(controller.grid.bounds.width >= minimum.width)
}

@MainActor
@Test func sidebarVisibilityAndWidthArePerOperatorPreferences() throws {
    let suite = "ai.ottno.test.navigator.prefs.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = NavigatorPreferences(defaults: defaults)
    #expect(preferences.visibilityOverride == nil)
    #expect(preferences.width == NavigatorPreferences.defaultWidth)
    #expect(preferences.filter == .all)
    #expect(preferences.density == .rich)
    preferences.width = 5000
    #expect(preferences.width == NavigatorPreferences.widthRange.upperBound)
    preferences.width = 1
    #expect(preferences.width == NavigatorPreferences.widthRange.lowerBound)
    defaults.set("nonsense", forKey: NavigatorPreferences.filterKey)
    #expect(preferences.filter == .all)

    let (controller, controllerDefaults, cleanup) = try makeController()
    defer { cleanup() }
    controller.setNavigatorVisible(false, animated: false)
    #expect(NavigatorPreferences(defaults: controllerDefaults).visibilityOverride == false)
}

@MainActor
@Test func automaticNavigatorFollowsAgentsUnlessTheOperatorOverridesIt() async throws {
    let (controller, defaults, cleanup) = try makeController(visible: nil)
    defer { cleanup() }
    NavigatorPreferences(defaults: defaults).readsSessionFiles = false
    controller.grid.onWorkspaceChanged = nil
    controller.grid.onNavigatorChanged = nil
    var panes = controller.grid.navigatorPanes
    let shell = PaneSignals()
    let agent = PaneSignals(foregroundExecutable: "copilot", foregroundArguments: ["copilot"])
    func report(_ signals: PaneSignals) async {
        panes[0].signals = signals
        controller.navigator.update(panes: panes)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    await report(shell)
    #expect(!controller.isNavigatorVisible)
    await report(agent)
    #expect(controller.isNavigatorVisible)
    #expect(controller.usesAutomaticNavigator)
    await report(shell)
    #expect(!controller.isNavigatorVisible)
    controller.setNavigatorVisible(true, animated: false)
    await report(agent)
    await report(shell)
    #expect(controller.isNavigatorVisible)
    controller.useAutomaticNavigator()
    #expect(!controller.isNavigatorVisible)
}

@MainActor
@Test func theSidebarIsASiblingOfTheGridSoTheTerminalAccessibilityTreeIsUnchanged() throws {
    let (shown, _, cleanupShown) = try makeController()
    defer { cleanupShown() }
    let (hidden, _, cleanupHidden) = try makeController(visible: false)
    defer { cleanupHidden() }
    #expect(shown.shell.splitViewItems.count == 2)
    #expect(shown.shell.sidebarItem.viewController.title == "Panes")
    #expect(!shown.grid.isDescendant(of: shown.shell.sidebarItem.viewController.view))
    for controller in [shown, hidden] {
        #expect(controller.grid.accessibilityRole() == .group)
        #expect(controller.grid.accessibilityLabel() == "Terminal pane grid")
    }
    #expect(
        (shown.grid.accessibilityChildren() ?? []).count
            == (hidden.grid.accessibilityChildren() ?? []).count)
}
