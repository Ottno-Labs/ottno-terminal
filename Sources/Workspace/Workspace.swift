import CoreGraphics
import TileLayout

public enum PaneFocusDirection: Equatable, Sendable {
    case left, right, up, down
}

public struct WorkspacePane: Codable, Equatable, Sendable {
    public let id: PaneID
    public let number: Int
    public var workingDirectory: String
    /// The operator's own name and intent for the pane. Optional, so snapshots saved before
    /// these existed still decode unchanged.
    public var name: String?
    public var note: String?

    public init(
        id: PaneID, number: Int, workingDirectory: String, name: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.number = number
        self.workingDirectory = workingDirectory
        self.name = name
        self.note = note
    }
}

public struct WorkspaceSnapshot: Codable, Equatable, Sendable {
    public var panes: [WorkspacePane]
    public var layout: LayoutArrangement
    public var focusedPane: PaneID?

    public init(panes: [WorkspacePane], layout: LayoutArrangement, focusedPane: PaneID?) {
        self.panes = panes
        self.layout = layout
        self.focusedPane = focusedPane
    }
}

public enum WorkspaceRestorationError: Error {
    case invalidSnapshot
}

public struct Workspace: Sendable {
    public static let maximumRestoredPanes = 128
    public private(set) var panes: [PaneID: WorkspacePane] = [:]
    public private(set) var layout = LayoutArrangement()
    public private(set) var focusedPane: PaneID?
    public private(set) var zoomedPane: PaneID?
    private var nextPaneID: UInt64 = 1
    private var closedPanes:
        [(pane: WorkspacePane, before: LayoutArrangement, after: LayoutArrangement)] = []

    public init() {}

    public init(restoring snapshot: WorkspaceSnapshot) throws {
        let panes = snapshot.panes
        let ids = panes.map(\.id)
        let rows = snapshot.layout.rows
        let rowIDs = rows.flatMap { $0 }
        let rowWeights = snapshot.layout.rowWeights
        let columnWeights = snapshot.layout.columnWeights
        guard !panes.isEmpty, panes.count <= Self.maximumRestoredPanes,
            Set(ids).count == panes.count, Set(panes.map(\.number)).count == panes.count,
            panes.allSatisfy({
                $0.id.rawValue > 0 && $0.id.rawValue < UInt64.max / 2 && $0.number > 0
                    && $0.workingDirectory.hasPrefix("/") && $0.workingDirectory.count <= 4096
                    && !$0.workingDirectory.contains("\0")
            }),
            !rows.isEmpty, rows.allSatisfy({ !$0.isEmpty }),
            rowIDs.count == ids.count, Set(rowIDs) == Set(ids),
            rowWeights.count == rows.count, columnWeights.count == rows.count,
            rows.indices.allSatisfy({ columnWeights[$0].count == rows[$0].count }),
            Self.validWeights(rowWeights),
            columnWeights.allSatisfy(Self.validWeights),
            let focused = snapshot.focusedPane, ids.contains(focused)
        else {
            throw WorkspaceRestorationError.invalidSnapshot
        }
        self.panes = Dictionary(uniqueKeysWithValues: panes.map { ($0.id, $0) })
        layout = snapshot.layout
        focusedPane = focused
        nextPaneID = (ids.map(\.rawValue).max() ?? 0) + 1
    }

    public func snapshot() -> WorkspaceSnapshot {
        WorkspaceSnapshot(
            panes: panes.values.sorted { $0.number < $1.number },
            layout: layout, focusedPane: focusedPane)
    }

    private static func validWeights(_ weights: [Double]) -> Bool {
        weights.allSatisfy { $0.isFinite && $0 > 0 }
            && weights.reduce(0, +).isFinite
    }

    public var canReopen: Bool {
        !closedPanes.isEmpty
    }

    public func layoutForNewPane(metrics: LayoutMetrics) -> (
        paneID: PaneID, layout: LayoutArrangement
    ) {
        let id = PaneID(nextPaneID)
        return (id, TileLayout.add(layout, pane: id, metrics: metrics))
    }

    @discardableResult
    public mutating func addPane(
        workingDirectory: String,
        metrics: LayoutMetrics
    ) -> WorkspacePane {
        let proposed = layoutForNewPane(metrics: metrics)
        let pane = WorkspacePane(
            id: proposed.paneID,
            number: lowestAvailableNumber(),
            workingDirectory: workingDirectory
        )
        nextPaneID += 1
        layout = proposed.layout
        panes[pane.id] = pane
        focusedPane = pane.id
        zoomedPane = nil
        return pane
    }

    @discardableResult
    public mutating func closePane(_ id: PaneID, metrics: LayoutMetrics) -> WorkspacePane? {
        guard let pane = panes.removeValue(forKey: id) else {
            return nil
        }
        let previousOrder = layout.rows.flatMap { $0 }
        let previousPosition = previousOrder.firstIndex(of: id)
        let before = layout
        layout = TileLayout.close(layout, pane: id, metrics: metrics)
        closedPanes.append((pane, before, layout))
        if closedPanes.count > 10 {
            closedPanes.removeFirst()
        }
        if focusedPane == id {
            let next = previousPosition.flatMap { position in
                previousOrder.dropFirst(position + 1).first(where: { panes[$0] != nil })
            }
            let previous = previousPosition.flatMap { position in
                previousOrder[..<position].reversed().first(where: { panes[$0] != nil })
            }
            focusedPane = next ?? previous
        }
        if zoomedPane == id {
            zoomedPane = nil
        }
        return pane
    }

    @discardableResult
    public mutating func reopenLastClosed(metrics: LayoutMetrics) -> WorkspacePane? {
        guard let snapshot = closedPanes.popLast() else {
            return nil
        }
        let number =
            panes.values.contains(where: { $0.number == snapshot.pane.number })
            ? lowestAvailableNumber()
            : snapshot.pane.number
        let pane = WorkspacePane(
            id: snapshot.pane.id,
            number: number,
            workingDirectory: snapshot.pane.workingDirectory
        )
        layout = TileLayout.reopen(
            layout,
            pane: pane.id,
            before: snapshot.before,
            after: snapshot.after,
            metrics: metrics
        )
        panes[pane.id] = pane
        focus(pane.id)
        return pane
    }

    @discardableResult
    public mutating func discardLastClosed() -> WorkspacePane? {
        closedPanes.popLast()?.pane
    }

    public mutating func focus(_ id: PaneID) {
        guard panes[id] != nil else {
            return
        }
        if zoomedPane != id {
            zoomedPane = nil
        }
        focusedPane = id
    }

    public func pane(number: Int) -> PaneID? {
        panes.values.first { $0.number == number }?.id
    }

    public func adjacentPane(forward: Bool) -> PaneID? {
        let order = layout.rows.flatMap { $0 }
        guard let focusedPane, let index = order.firstIndex(of: focusedPane), !order.isEmpty else {
            return nil
        }
        let offset = forward ? 1 : order.count - 1
        return order[(index + offset) % order.count]
    }

    public func pane(in direction: PaneFocusDirection, metrics: LayoutMetrics) -> PaneID? {
        guard let focusedPane,
            let row = layout.rows.firstIndex(where: { $0.contains(focusedPane) }),
            let column = layout.rows[row].firstIndex(of: focusedPane)
        else {
            return nil
        }
        switch direction {
        case .left:
            return column > 0 ? layout.rows[row][column - 1] : nil
        case .right:
            return column + 1 < layout.rows[row].count ? layout.rows[row][column + 1] : nil
        case .up, .down:
            let targetRow = direction == .up ? row - 1 : row + 1
            guard layout.rows.indices.contains(targetRow) else {
                return nil
            }
            let frames = TileLayout.frames(layout, metrics: metrics)
            guard let source = frames[focusedPane] else {
                return nil
            }
            let candidates = layout.rows[targetRow].compactMap { id in
                frames[id].map { (id: id, frame: $0) }
            }
            return candidates.min { left, right in
                let leftGap = max(0, left.frame.minX - source.midX, source.midX - left.frame.maxX)
                let rightGap = max(
                    0, right.frame.minX - source.midX, source.midX - right.frame.maxX)
                if leftGap != rightGap {
                    return leftGap < rightGap
                }
                return abs(left.frame.midX - source.midX) < abs(right.frame.midX - source.midX)
            }?.id
        }
    }

    public mutating func toggleZoom(_ id: PaneID) {
        guard focusedPane == id, panes[id] != nil else {
            return
        }
        zoomedPane = zoomedPane == id ? nil : id
    }

    @discardableResult
    public mutating func swapPanes(_ first: PaneID, _ second: PaneID) -> Bool {
        guard first != second, panes[first] != nil, panes[second] != nil else {
            return false
        }
        layout = TileLayout.swap(layout, first, second)
        zoomedPane = nil
        return true
    }

    public func divider(nearFocusedPaneIn direction: PaneFocusDirection) -> TileDivider? {
        guard zoomedPane == nil, let focusedPane,
            let row = layout.rows.firstIndex(where: { $0.contains(focusedPane) }),
            let column = layout.rows[row].firstIndex(of: focusedPane)
        else {
            return nil
        }
        switch direction {
        case .left, .right:
            guard layout.rows[row].count > 1 else { return nil }
            return .column(
                row: row, after: column + 1 < layout.rows[row].count ? column : column - 1)
        case .up, .down:
            guard layout.rows.count > 1 else { return nil }
            return .row(after: row + 1 < layout.rows.count ? row : row - 1)
        }
    }

    @discardableResult
    public mutating func moveDivider(
        _ divider: TileDivider,
        by delta: Double,
        minimumSizes: [PaneID: CGSize],
        metrics: LayoutMetrics
    ) -> Bool {
        guard zoomedPane == nil,
            let result = TileLayout.moveDivider(
                layout, divider: divider, by: delta, minimumSizes: minimumSizes, metrics: metrics),
            result != layout
        else { return false }
        layout = result
        return true
    }

    @discardableResult
    public mutating func balance(
        divider: TileDivider? = nil,
        minimumSizes: [PaneID: CGSize],
        metrics: LayoutMetrics
    ) -> Bool {
        guard zoomedPane == nil,
            let result = TileLayout.balance(
                layout, divider: divider, minimumSizes: minimumSizes, metrics: metrics),
            result != layout
        else { return false }
        layout = result
        return true
    }

    public mutating func resizeLayout(metrics: LayoutMetrics) {
        layout = TileLayout.resize(layout, metrics: metrics)
    }

    public mutating func updateWorkingDirectory(_ directory: String, for id: PaneID) {
        guard var pane = panes[id] else {
            return
        }
        pane.workingDirectory = directory
        panes[id] = pane
    }

    public mutating func setLabels(name: String?, note: String?, for id: PaneID) {
        guard var pane = panes[id] else {
            return
        }
        pane.name = name
        pane.note = note
        panes[id] = pane
    }

    private func lowestAvailableNumber() -> Int {
        let used = Set(panes.values.map(\.number))
        var number = 1
        while used.contains(number) {
            number += 1
        }
        return number
    }
}
