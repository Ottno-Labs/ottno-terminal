import CoreGraphics
import Testing
import TileLayout

@testable import Workspace

@Test func resizingDividersPreservesPaneFocusAndIsUnavailableWhileZoomed() throws {
    let metrics = LayoutMetrics(width: 1000, height: 700)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let divider = try #require(workspace.divider(nearFocusedPaneIn: .left))
    let minimums = [
        first.id: CGSize(width: 100, height: 100),
        second.id: CGSize(width: 100, height: 100),
    ]
    let original = workspace.layout
    let moved = workspace.moveDivider(divider, by: 40, minimumSizes: minimums, metrics: metrics)
    #expect(moved)
    #expect(workspace.layout != original)
    #expect(workspace.focusedPane == second.id)
    #expect(workspace.panes[first.id] == first && workspace.panes[second.id] == second)

    workspace.toggleZoom(second.id)
    #expect(workspace.divider(nearFocusedPaneIn: .left) == nil)
    let movedWhileZoomed = workspace.moveDivider(
        divider, by: 20, minimumSizes: minimums, metrics: metrics)
    let balancedWhileZoomed = workspace.balance(minimumSizes: minimums, metrics: metrics)
    #expect(!movedWhileZoomed)
    #expect(!balancedWhileZoomed)
    workspace.toggleZoom(second.id)
    let balanced = workspace.balance(minimumSizes: minimums, metrics: metrics)
    #expect(balanced)
    #expect(
        TileLayout.frames(workspace.layout, metrics: metrics)
            == TileLayout.frames(original, metrics: metrics))
}

@Test func swappingPanesPreservesIdentityFocusAndCanBeReversed() {
    let metrics = LayoutMetrics(width: 900, height: 600)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp/first", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp/second", metrics: metrics)
    workspace.focus(first.id)
    workspace.toggleZoom(first.id)
    let original = workspace.layout

    let swapped = workspace.swapPanes(first.id, second.id)
    #expect(swapped)
    #expect(workspace.layout == TileLayout.swap(original, first.id, second.id))
    #expect(workspace.panes[first.id] == first)
    #expect(workspace.panes[second.id] == second)
    #expect(workspace.focusedPane == first.id)
    #expect(workspace.zoomedPane == nil)

    let samePane = workspace.swapPanes(first.id, first.id)
    let missingPane = workspace.swapPanes(first.id, PaneID(999))
    let reversed = workspace.swapPanes(first.id, second.id)
    #expect(!samePane)
    #expect(!missingPane)
    #expect(reversed)
    #expect(workspace.layout == original)
}

@Test func changingFocusKeepsZoomOnTheFocusedPaneOnly() {
    let metrics = LayoutMetrics(width: 900, height: 600)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    workspace.focus(first.id)
    workspace.toggleZoom(first.id)
    #expect(workspace.zoomedPane == first.id)

    workspace.focus(first.id)
    #expect(workspace.zoomedPane == first.id)
    workspace.focus(second.id)
    #expect(workspace.focusedPane == second.id)
    #expect(workspace.zoomedPane == nil)

    workspace.toggleZoom(first.id)
    #expect(workspace.zoomedPane == nil)
}

@Test func reopeningAPaneWhileZoomedReturnsToTheGrid() {
    let metrics = LayoutMetrics(width: 900, height: 600)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    _ = workspace.closePane(second.id, metrics: metrics)
    workspace.toggleZoom(first.id)
    #expect(workspace.zoomedPane == first.id)

    let reopened = workspace.reopenLastClosed(metrics: metrics)
    #expect(reopened?.id == second.id)
    #expect(workspace.focusedPane == second.id)
    #expect(workspace.zoomedPane == nil)
}

@Test func proposingANewPaneDoesNotMutateTheWorkspace() {
    let metrics = LayoutMetrics(width: 900, height: 600)
    var workspace = Workspace()
    workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let original = workspace.layout

    let proposed = workspace.layoutForNewPane(metrics: metrics)
    #expect(workspace.layout == original)
    #expect(workspace.panes[proposed.paneID] == nil)

    let added = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    #expect(added.id == proposed.paneID)
    #expect(workspace.layout == proposed.layout)
}

@Test func paneNumbersAreReusedAndClosedLayoutCanBeRestored() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    #expect(first.number == 1)
    #expect(second.number == 2)

    _ = workspace.closePane(first.id, metrics: metrics)
    let reopened = workspace.reopenLastClosed(metrics: metrics)
    #expect(reopened?.number == 1)
    #expect(workspace.layout.rows.flatMap { $0 }.count == 2)
}

@Test func closeAndReopenKeepsWorkingDirectory() {
    let metrics = LayoutMetrics(width: 1200, height: 800)
    var workspace = Workspace()
    let pane = workspace.addPane(workingDirectory: "/Users/example", metrics: metrics)
    _ = workspace.closePane(pane.id, metrics: metrics)
    #expect(workspace.reopenLastClosed(metrics: metrics)?.workingDirectory == "/Users/example")
}

@Test func closingFocusedPaneSelectsNextThenPreviousAndPreservesOtherFocus() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let third = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)

    workspace.focus(second.id)
    _ = workspace.closePane(second.id, metrics: metrics)
    #expect(workspace.focusedPane == third.id)

    _ = workspace.closePane(first.id, metrics: metrics)
    #expect(workspace.focusedPane == third.id)

    _ = workspace.closePane(third.id, metrics: metrics)
    #expect(workspace.focusedPane == nil)

    var endPaneWorkspace = Workspace()
    let firstPane = endPaneWorkspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let lastPane = endPaneWorkspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    endPaneWorkspace.focus(lastPane.id)
    _ = endPaneWorkspace.closePane(lastPane.id, metrics: metrics)
    #expect(endPaneWorkspace.focusedPane == firstPane.id)
}

@Test func focusNavigationUsesPermanentNumbersAndWrapsReadingOrder() throws {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var workspace = Workspace()
    let first = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let second = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let third = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let order = workspace.layout.rows.flatMap { $0 }

    #expect(workspace.pane(number: first.number) == first.id)
    #expect(workspace.pane(number: 9) == nil)
    workspace.focus(try #require(order.first))
    #expect(workspace.adjacentPane(forward: false) == order.last)
    workspace.focus(try #require(order.last))
    #expect(workspace.adjacentPane(forward: true) == order.first)

    _ = workspace.closePane(second.id, metrics: metrics)
    let replacement = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    #expect(replacement.number == second.number)
    #expect(workspace.pane(number: second.number) == replacement.id)
    #expect(workspace.pane(number: third.number) == third.id)
}

@Test func spatialFocusUsesNeighboringRowsAndStopsAtEdges() throws {
    let metrics = LayoutMetrics(width: 700, height: 700)
    var workspace = Workspace()
    for _ in 0..<4 {
        workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    }
    let rows = workspace.layout.rows
    try #require(rows.count == 2 && rows.allSatisfy { $0.count == 2 })

    workspace.focus(rows[0][0])
    #expect(workspace.pane(in: .left, metrics: metrics) == nil)
    #expect(workspace.pane(in: .up, metrics: metrics) == nil)
    #expect(workspace.pane(in: .right, metrics: metrics) == rows[0][1])
    #expect(workspace.pane(in: .down, metrics: metrics) == rows[1][0])

    workspace.focus(rows[1][1])
    #expect(workspace.pane(in: .right, metrics: metrics) == nil)
    #expect(workspace.pane(in: .down, metrics: metrics) == nil)
    #expect(workspace.pane(in: .left, metrics: metrics) == rows[1][0])
    #expect(workspace.pane(in: .up, metrics: metrics) == rows[0][1])
}

@Test func reopeningUsesAnAvailableNumberAndKeepsThePaneID() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var workspace = Workspace()
    let closed = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    _ = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)

    _ = workspace.closePane(closed.id, metrics: metrics)
    let numberReuse = workspace.addPane(workingDirectory: "/tmp", metrics: metrics)
    let reopened = workspace.reopenLastClosed(metrics: metrics)

    #expect(numberReuse.number == closed.number)
    #expect(reopened?.id == closed.id)
    #expect(reopened?.number == 3)
    let numbers = workspace.panes.values.map(\.number)
    #expect(Set(numbers).count == numbers.count)
}

@Test func closeHistoryRetainsOnlyTheTenMostRecentPanes() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var workspace = Workspace()
    let panes = (1...11).map {
        workspace.addPane(workingDirectory: "/tmp/\($0)", metrics: metrics)
    }

    for pane in panes {
        #expect(workspace.closePane(pane.id, metrics: metrics) == pane)
    }

    var reopenedNumbers: [Int] = []
    for _ in 0..<11 {
        if let pane = workspace.reopenLastClosed(metrics: metrics) {
            reopenedNumbers.append(pane.number)
        }
    }

    #expect(reopenedNumbers == Array((2...11).reversed()))
    #expect(workspace.reopenLastClosed(metrics: metrics) == nil)
}
