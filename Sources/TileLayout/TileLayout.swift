import CoreGraphics
import Foundation

public struct PaneID: Codable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(_ rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

public struct LayoutMetrics: Sendable {
    public var width: Double
    public var height: Double
    public var cellWidth: Double
    public var cellHeight: Double
    public var gap: Double
    public var headerHeight: Double
    public var idealColumns: Int
    public var idealRows: Int
    public var minimumColumns: Int
    public var minimumRows: Int
    public var hysteresis: Double
    public var backingScaleFactor: Double

    public init(
        width: Double,
        height: Double,
        cellWidth: Double = 7.8,
        cellHeight: Double = 16,
        gap: Double = 1,
        headerHeight: Double = 20,
        idealColumns: Int = 100,
        idealRows: Int = 34,
        minimumColumns: Int = 40,
        minimumRows: Int = 8,
        hysteresis: Double = 0.08,
        backingScaleFactor: Double = 1
    ) {
        self.width = width
        self.height = height
        self.cellWidth = cellWidth
        self.cellHeight = cellHeight
        self.gap = gap
        self.headerHeight = headerHeight
        self.idealColumns = idealColumns
        self.idealRows = idealRows
        self.minimumColumns = minimumColumns
        self.minimumRows = minimumRows
        self.hysteresis = hysteresis
        self.backingScaleFactor = backingScaleFactor
    }
}

public struct LayoutArrangement: Codable, Equatable, Sendable {
    public var rows: [[PaneID]]
    public var rowWeights: [Double]
    public var columnWeights: [[Double]]

    public init(
        rows: [[PaneID]] = [],
        rowWeights: [Double]? = nil,
        columnWeights: [[Double]]? = nil
    ) {
        self.rows = rows
        self.rowWeights = rowWeights ?? Array(repeating: 1, count: rows.count)
        self.columnWeights = columnWeights ?? rows.map { Array(repeating: 1, count: $0.count) }
    }
}

public enum TileDivider: Hashable, Sendable {
    case row(after: Int)
    case column(row: Int, after: Int)
}

public enum TileLayout {
    public static func canFit(paneCount: Int, metrics: LayoutMetrics) -> Bool {
        guard paneCount > 0 else {
            return true
        }
        return (1...paneCount).contains {
            cost(paneCount: paneCount, rowCount: $0, metrics: metrics) < 100
        }
    }

    public static func add(
        _ arrangement: LayoutArrangement,
        pane: PaneID,
        metrics: LayoutMetrics
    ) -> LayoutArrangement {
        guard !arrangement.rows.contains(where: { $0.contains(pane) }) else {
            return arrangement
        }
        guard !arrangement.rows.isEmpty else {
            return LayoutArrangement(rows: [[pane]])
        }

        let target = chooseRowCount(
            paneCount: count(arrangement.rows) + 1,
            current: arrangement.rows.count,
            metrics: metrics
        )
        var rows = arrangement.rows

        if target > rows.count {
            rows = grow(rows, newPane: pane)
            while rows.count < target {
                rows = grow(rows)
            }
            return LayoutArrangement(rows: rows)
        }

        let shortest = rows.map(\.count).min() ?? 0
        let rowIndex = rows.indices.last(where: { rows[$0].count == shortest })!
        rows[rowIndex].append(pane)

        while rows.count > target {
            rows = shrink(rows)
        }

        guard rows.count == arrangement.rows.count else {
            return LayoutArrangement(rows: rows)
        }

        var result = arrangement
        result.rows = rows
        result.rowWeights = resizedWeights(arrangement.rowWeights, count: rows.count)
        result.columnWeights = resizedColumnWeights(arrangement.columnWeights, rows: rows)
        let finalRowIndex = rows.firstIndex(where: { $0.contains(pane) })!
        result.columnWeights[finalRowIndex] = Array(repeating: 1, count: rows[finalRowIndex].count)
        return result
    }

    public static func close(
        _ arrangement: LayoutArrangement,
        pane: PaneID,
        metrics: LayoutMetrics
    ) -> LayoutArrangement {
        guard let rowIndex = arrangement.rows.firstIndex(where: { $0.contains(pane) }) else {
            return arrangement
        }
        guard let columnIndex = arrangement.rows[rowIndex].firstIndex(of: pane) else {
            return arrangement
        }
        var rows = arrangement.rows
        rows[rowIndex].remove(at: columnIndex)
        var hole: (row: Int, column: Int)? = (rowIndex, columnIndex)
        if rows[rowIndex].isEmpty {
            rows.remove(at: rowIndex)
            hole = nil
        }
        guard !rows.isEmpty else {
            return LayoutArrangement()
        }

        let target = chooseRowCount(paneCount: count(rows), current: rows.count, metrics: metrics)
        while rows.count > target {
            rows = shrink(rows)
            if let currentHole = hole, currentHole.row >= rows.count {
                hole = nil
            }
        }
        while rows.count < target {
            rows = grow(rows)
        }
        rows = rebalance(rows, hole: hole)

        guard rows.count == arrangement.rows.count else {
            return LayoutArrangement(rows: rows)
        }
        var result = arrangement
        result.rows = rows
        result.columnWeights = resizedColumnWeights(arrangement.columnWeights, rows: rows)
        let touchedIndex = min(rowIndex, rows.count - 1)
        result.columnWeights[touchedIndex] = Array(repeating: 1, count: rows[touchedIndex].count)
        return result
    }

    public static func resize(
        _ arrangement: LayoutArrangement,
        metrics: LayoutMetrics
    ) -> LayoutArrangement {
        guard !arrangement.rows.isEmpty else {
            return arrangement
        }
        let target = chooseRowCount(
            paneCount: count(arrangement.rows),
            current: arrangement.rows.count,
            metrics: metrics
        )
        var rows = arrangement.rows
        while rows.count > target {
            rows = shrink(rows)
        }
        while rows.count < target {
            rows = grow(rows)
        }
        return rows == arrangement.rows ? arrangement : LayoutArrangement(rows: rows)
    }

    public static func constrainedSize(
        _ arrangement: LayoutArrangement,
        metrics: LayoutMetrics,
        minimumSizes: [PaneID: CGSize],
        proposed: CGSize
    ) -> CGSize? {
        let panes = arrangement.rows.flatMap { $0 }
        guard Set(panes).count == panes.count, Set(panes) == Set(minimumSizes.keys),
            arrangement.rows.allSatisfy({ !$0.isEmpty }),
            metrics.width.isFinite, metrics.width >= 0,
            metrics.height.isFinite, metrics.height >= 0,
            metrics.cellWidth.isFinite, metrics.cellWidth > 0,
            metrics.cellHeight.isFinite, metrics.cellHeight > 0,
            metrics.gap.isFinite, metrics.gap >= 0,
            metrics.headerHeight.isFinite, metrics.headerHeight >= 0,
            metrics.idealColumns > 0, metrics.idealRows > 0,
            metrics.minimumColumns > 0, metrics.minimumRows > 0,
            metrics.hysteresis.isFinite,
            proposed.width.isFinite, proposed.width >= 0,
            proposed.height.isFinite, proposed.height >= 0,
            minimumSizes.values.allSatisfy({
                $0.width.isFinite && $0.width >= 0 && $0.height.isFinite && $0.height >= 0
            })
        else { return nil }
        guard !panes.isEmpty else { return proposed }

        func fits(_ size: CGSize) -> Bool {
            var candidate = metrics
            candidate.width = Double(size.width)
            candidate.height = Double(size.height)
            let resized = resize(arrangement, metrics: candidate)
            let paneFrames = frames(resized, metrics: candidate)
            return minimumSizes.allSatisfy { id, minimum in
                guard let frame = paneFrames[id] else { return false }
                return frame.width >= minimum.width && frame.height >= minimum.height
            }
        }

        if fits(proposed) { return proposed }
        let current = CGSize(width: metrics.width, height: metrics.height)
        guard fits(current) else {
            return CGSize(
                width: max(current.width, proposed.width),
                height: max(current.height, proposed.height))
        }

        let scale =
            metrics.backingScaleFactor.isFinite && metrics.backingScaleFactor > 0
            ? metrics.backingScaleFactor : 1
        let distance =
            max(abs(proposed.width - current.width), abs(proposed.height - current.height)) * scale
        let iterations = min(20, max(1, Int(ceil(log2(max(1, distance)))) + 1))
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<iterations {
            let middle = (lower + upper) / 2
            let size = CGSize(
                width: current.width + (proposed.width - current.width) * middle,
                height: current.height + (proposed.height - current.height) * middle)
            if fits(size) {
                lower = middle
            } else {
                upper = middle
            }
        }

        func alignedTowardCurrent(_ value: CGFloat, current: CGFloat) -> CGFloat {
            let scaled = value * scale
            return (value < current ? ceil(scaled) : floor(scaled)) / scale
        }
        let result = CGSize(
            width: alignedTowardCurrent(
                current.width + (proposed.width - current.width) * lower, current: current.width),
            height: alignedTowardCurrent(
                current.height + (proposed.height - current.height) * lower, current: current.height
            )
        )
        return fits(result) ? result : current
    }

    public static func swap(
        _ arrangement: LayoutArrangement,
        _ first: PaneID,
        _ second: PaneID
    ) -> LayoutArrangement {
        guard first != second,
            let firstPosition = position(of: first, in: arrangement.rows),
            let secondPosition = position(of: second, in: arrangement.rows)
        else {
            return arrangement
        }
        var result = arrangement
        result.rows[firstPosition.row][firstPosition.column] = second
        result.rows[secondPosition.row][secondPosition.column] = first
        return result
    }

    public static func moveDivider(
        _ arrangement: LayoutArrangement,
        divider: TileDivider,
        by delta: Double,
        minimumSizes: [PaneID: CGSize],
        metrics: LayoutMetrics
    ) -> LayoutArrangement? {
        guard delta.isFinite, metrics.width.isFinite, metrics.height.isFinite,
            metrics.width > 0, metrics.height > 0, metrics.gap.isFinite, metrics.gap >= 0,
            let affected = panes(adjacentTo: divider, in: arrangement)
        else {
            return nil
        }
        let currentFrames = frames(arrangement, metrics: metrics)
        let scale =
            metrics.backingScaleFactor.isFinite && metrics.backingScaleFactor > 0
            ? metrics.backingScaleFactor : 1
        let firstMinimums = affected.first.compactMap { minimumSizes[$0] }
        let secondMinimums = affected.second.compactMap { minimumSizes[$0] }
        guard firstMinimums.count == affected.first.count,
            secondMinimums.count == affected.second.count,
            (firstMinimums + secondMinimums).allSatisfy({
                $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0
            }),
            let firstFrame = affected.first.first.flatMap({ currentFrames[$0] }),
            let secondFrame = affected.second.first.flatMap({ currentFrames[$0] })
        else {
            return nil
        }

        var result = arrangement
        let lower: Double
        let upper: Double
        let usable: Double
        switch divider {
        case .column(let row, let column):
            lower = min(0, Double(firstMinimums[0].width - firstFrame.width))
            upper = max(0, Double(secondFrame.width - secondMinimums[0].width))
            usable =
                floor(metrics.width * scale) / scale
                - metrics.gap * Double(arrangement.rows[row].count - 1)
            result.columnWeights = resizedColumnWeights(
                arrangement.columnWeights, rows: arrangement.rows)
            guard usable > 0 else { return nil }
            let movement = alignedMovement(delta, lower: lower, upper: upper, scale: scale)
            guard movement != 0 else { return arrangement }
            result.columnWeights[row][column] += movement / usable
            result.columnWeights[row][column + 1] -= movement / usable
        case .row(let row):
            guard let firstMinimum = firstMinimums.map(\.height).max(),
                let secondMinimum = secondMinimums.map(\.height).max()
            else { return nil }
            lower = min(0, Double(secondMinimum - secondFrame.height))
            upper = max(0, Double(firstFrame.height - firstMinimum))
            usable =
                floor(metrics.height * scale) / scale
                - metrics.gap * Double(arrangement.rows.count - 1)
            result.rowWeights = normalized(arrangement.rowWeights, count: arrangement.rows.count)
            guard usable > 0 else { return nil }
            let movement = alignedMovement(delta, lower: lower, upper: upper, scale: scale)
            guard movement != 0 else { return arrangement }
            result.rowWeights[row] -= movement / usable
            result.rowWeights[row + 1] += movement / usable
        }
        guard result.rowWeights.allSatisfy({ $0.isFinite && $0 > 0 }),
            result.columnWeights.flatMap({ $0 }).allSatisfy({ $0.isFinite && $0 > 0 })
        else {
            return nil
        }
        return result
    }

    public static func balance(
        _ arrangement: LayoutArrangement,
        divider: TileDivider? = nil,
        minimumSizes: [PaneID: CGSize],
        metrics: LayoutMetrics
    ) -> LayoutArrangement? {
        guard metrics.width.isFinite, metrics.height.isFinite,
            metrics.width > 0, metrics.height > 0, metrics.gap.isFinite, metrics.gap >= 0
        else { return nil }
        let affected: [PaneID]
        var result = arrangement
        if let divider {
            guard let sides = panes(adjacentTo: divider, in: arrangement) else { return nil }
            switch divider {
            case .row:
                affected = arrangement.rows.flatMap { $0 }
                result.rowWeights = Array(repeating: 1, count: arrangement.rows.count)
            case .column(let row, _):
                affected = arrangement.rows[row]
                result.columnWeights = resizedColumnWeights(
                    arrangement.columnWeights, rows: arrangement.rows)
                result.columnWeights[row] = Array(repeating: 1, count: arrangement.rows[row].count)
            }
            guard !sides.first.isEmpty, !sides.second.isEmpty else { return nil }
        } else {
            affected = arrangement.rows.flatMap { $0 }
            result = LayoutArrangement(rows: arrangement.rows)
        }
        guard !affected.isEmpty else { return nil }
        let previous = frames(arrangement, metrics: metrics)
        let proposed = frames(result, metrics: metrics)
        for pane in affected {
            guard let minimum = minimumSizes[pane], let before = previous[pane],
                let after = proposed[pane],
                minimum.width.isFinite, minimum.height.isFinite,
                minimum.width > 0, minimum.height > 0
            else {
                return nil
            }
            if (after.width < minimum.width && after.width < before.width)
                || (after.height < minimum.height && after.height < before.height)
            {
                return nil
            }
        }
        return result
    }

    public static func reopen(
        _ arrangement: LayoutArrangement,
        pane: PaneID,
        before: LayoutArrangement,
        after: LayoutArrangement,
        metrics: LayoutMetrics
    ) -> LayoutArrangement {
        arrangement == after ? before : add(arrangement, pane: pane, metrics: metrics)
    }

    public static func frames(
        _ arrangement: LayoutArrangement,
        metrics: LayoutMetrics
    ) -> [PaneID: CGRect] {
        guard !arrangement.rows.isEmpty else {
            return [:]
        }
        let rowWeights = normalized(arrangement.rowWeights, count: arrangement.rows.count)
        let scale =
            metrics.backingScaleFactor.isFinite && metrics.backingScaleFactor > 0
            ? metrics.backingScaleFactor : 1
        func aligned(_ value: Double) -> Double {
            let scaled = value * scale
            // Prevent weight arithmetic near a half-pixel from moving unrelated boundaries.
            let tolerance = max(scaled.ulp, Double.ulpOfOne) * 32
            return (scaled + (scaled < 0 ? -tolerance : tolerance)).rounded() / scale
        }
        let width = floor(metrics.width * scale) / scale
        let height = floor(metrics.height * scale) / scale
        let usableHeight = max(
            0,
            height - metrics.gap * Double(max(0, arrangement.rows.count - 1))
        )
        var top = height
        var result: [PaneID: CGRect] = [:]

        for rowIndex in arrangement.rows.indices {
            let row = arrangement.rows[rowIndex]
            let rowHeight = usableHeight * rowWeights[rowIndex]
            let bottom =
                rowIndex == arrangement.rows.count - 1 ? 0 : aligned(top - rowHeight)
            let actualRowHeight = max(0, top - bottom)
            let columnWeights = normalized(
                rowIndex < arrangement.columnWeights.count
                    ? arrangement.columnWeights[rowIndex] : [],
                count: row.count
            )
            let usableWidth = max(0, width - metrics.gap * Double(max(0, row.count - 1)))
            var x = 0.0
            for columnIndex in row.indices {
                let columnWidth = usableWidth * columnWeights[columnIndex]
                let right =
                    columnIndex == row.count - 1 ? width : aligned(x + columnWidth)
                result[row[columnIndex]] = CGRect(
                    x: x,
                    y: bottom,
                    width: max(0, right - x),
                    height: actualRowHeight
                )
                x = right + metrics.gap
            }
            top = bottom - metrics.gap
        }
        return result
    }

    private static func chooseRowCount(
        paneCount: Int,
        current: Int,
        metrics: LayoutMetrics
    ) -> Int {
        guard paneCount > 0 else {
            return 0
        }
        let costs = (1...paneCount).map { rowCount in
            (rowCount, cost(paneCount: paneCount, rowCount: rowCount, metrics: metrics))
        }
        guard costs.contains(where: { $0.1 < 100 }) else {
            return current
        }
        let best = costs.min {
            if ($0.1 * 1_000_000_000_000).rounded()
                == ($1.1 * 1_000_000_000_000).rounded()
            {
                return $0.0 < $1.0
            }
            return $0.1 < $1.1
        }!
        if let currentCost = costs.first(where: { $0.0 == current })?.1,
            currentCost - best.1 <= metrics.hysteresis
        {
            return current
        }
        return best.0
    }

    private static func cost(paneCount: Int, rowCount: Int, metrics: LayoutMetrics) -> Double {
        let counts = balancedCounts(paneCount: paneCount, rowCount: rowCount)
        let rowHeight = (metrics.height - metrics.gap * Double(rowCount - 1)) / Double(rowCount)
        let cellRows = Int(floor((rowHeight - metrics.headerHeight) / metrics.cellHeight))
        var total = 0.0
        var belowMinimum = false
        for columns in counts {
            let paneWidth = (metrics.width - metrics.gap * Double(columns - 1)) / Double(columns)
            let cellColumns = Int(floor(paneWidth / metrics.cellWidth))
            if cellColumns < metrics.minimumColumns || cellRows < metrics.minimumRows {
                belowMinimum = true
            }
            let safeColumns = max(cellColumns, 1)
            let safeRows = max(cellRows, 1)
            total +=
                Double(columns)
                * (pow(log(Double(safeColumns) / Double(metrics.idealColumns)), 2)
                    + pow(log(Double(safeRows) / Double(metrics.idealRows)), 2))
        }
        return total / Double(paneCount) + (belowMinimum ? 100 : 0)
    }

    private static func balancedCounts(paneCount: Int, rowCount: Int) -> [Int] {
        let base = paneCount / rowCount
        let extra = paneCount % rowCount
        return (0..<rowCount).map { $0 < extra ? base + 1 : base }
    }

    private static func grow(_ source: [[PaneID]], newPane: PaneID? = nil) -> [[PaneID]] {
        var rows = source
        let total = count(rows) + (newPane == nil ? 0 : 1)
        let target = total / (rows.count + 1)
        let peelCount = max(0, target - (newPane == nil ? 0 : 1))
        var peeled: [(Int, Int, PaneID)] = []
        for offset in 0..<peelCount {
            let longest = rows.map(\.count).max() ?? 0
            guard let sourceIndex = rows.indices.last(where: { rows[$0].count == longest }),
                let pane = rows[sourceIndex].popLast()
            else {
                break
            }
            peeled.append((sourceIndex, -offset, pane))
        }
        peeled.sort { ($0.0, $0.1) < ($1.0, $1.1) }
        rows.append(peeled.map(\.2) + (newPane.map { [$0] } ?? []))
        return rows
    }

    private static func shrink(_ source: [[PaneID]]) -> [[PaneID]] {
        var rows = source
        guard let dissolved = rows.popLast() else {
            return rows
        }
        for pane in dissolved {
            let shortest = rows.map(\.count).min() ?? 0
            let rowIndex = rows.indices.last(where: { rows[$0].count == shortest })!
            rows[rowIndex].append(pane)
        }
        return rows
    }

    private static func rebalance(
        _ source: [[PaneID]],
        hole: (row: Int, column: Int)?
    ) -> [[PaneID]] {
        var rows = source
        while let shortest = rows.map(\.count).min(),
            let longest = rows.map(\.count).max(),
            longest - shortest > 1
        {
            let shortestRows = rows.indices.filter { rows[$0].count == shortest }
            let receiver =
                hole.flatMap { shortestRows.contains($0.row) ? $0.row : nil }
                ?? shortestRows.last!
            let donor = rows.indices
                .filter { rows[$0].count == longest }
                .min { (abs($0 - receiver), -$0) < (abs($1 - receiver), -$1) }!
            if let pane = rows[donor].popLast() {
                if let hole, receiver == hole.row {
                    rows[receiver].insert(pane, at: min(hole.column, rows[receiver].count))
                    return rebalance(rows, hole: nil)
                }
                rows[receiver].append(pane)
            }
        }
        return rows
    }

    private static func count(_ rows: [[PaneID]]) -> Int {
        rows.reduce(0) { $0 + $1.count }
    }

    private static func position(
        of pane: PaneID,
        in rows: [[PaneID]]
    ) -> (row: Int, column: Int)? {
        for row in rows.indices {
            if let column = rows[row].firstIndex(of: pane) {
                return (row, column)
            }
        }
        return nil
    }

    private static func panes(adjacentTo divider: TileDivider, in arrangement: LayoutArrangement)
        -> (first: [PaneID], second: [PaneID])?
    {
        switch divider {
        case .row(let row):
            guard row >= 0, row < arrangement.rows.count - 1,
                !arrangement.rows[row].isEmpty, !arrangement.rows[row + 1].isEmpty
            else { return nil }
            return (arrangement.rows[row], arrangement.rows[row + 1])
        case .column(let row, let column):
            guard arrangement.rows.indices.contains(row),
                column >= 0, column < arrangement.rows[row].count - 1
            else { return nil }
            return ([arrangement.rows[row][column]], [arrangement.rows[row][column + 1]])
        }
    }

    private static func alignedMovement(
        _ delta: Double, lower: Double, upper: Double, scale: Double
    ) -> Double {
        let requested = (min(max(delta, lower), upper) * scale).rounded()
        return min(max(requested, ceil(lower * scale)), floor(upper * scale)) / scale
    }

    private static func resizedWeights(_ weights: [Double], count: Int) -> [Double] {
        normalized(weights, count: count)
    }

    private static func resizedColumnWeights(
        _ weights: [[Double]],
        rows: [[PaneID]]
    ) -> [[Double]] {
        rows.indices.map { index in
            normalized(index < weights.count ? weights[index] : [], count: rows[index].count)
        }
    }

    private static func normalized(_ weights: [Double], count: Int) -> [Double] {
        guard count > 0 else {
            return []
        }
        guard weights.count == count, weights.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            return Array(repeating: 1 / Double(count), count: count)
        }
        let sum = weights.reduce(0, +)
        guard sum.isFinite, sum > 0 else {
            return Array(repeating: 1 / Double(count), count: count)
        }
        return weights.map { $0 / sum }
    }
}
