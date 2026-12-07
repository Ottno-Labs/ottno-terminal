import CoreGraphics
import Foundation
import Testing

@testable import TileLayout

@Test func growthMatchesPrototypeForSixteenInchWindow() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var layout = LayoutArrangement()
    var shapes: [String] = []

    for number in 1...16 {
        layout = TileLayout.add(layout, pane: PaneID(UInt64(number)), metrics: metrics)
        shapes.append(layout.rows.map { String($0.count) }.joined(separator: "+"))
    }

    #expect(
        shapes == [
            "1", "2", "2+1", "2+2", "2+3", "3+3", "3+4", "4+4",
            "3+3+3", "3+3+4", "3+4+4", "4+4+4", "4+4+5", "4+5+5", "5+5+5", "4+4+4+4",
        ])
}

@Test func growthMatchesMeasuredFontMetricsForSixteenInchWindow() {
    let metrics = LayoutMetrics(
        width: 1728,
        height: 1117,
        cellWidth: 8.0361328125,
        cellHeight: 15.310546875,
        headerHeight: 22
    )
    var layout = LayoutArrangement()
    var shapes: [String] = []
    var movedPaneCount = 0

    for number in 1...16 {
        let before = layout
        layout = TileLayout.add(layout, pane: PaneID(UInt64(number)), metrics: metrics)
        shapes.append(layout.rows.map { String($0.count) }.joined(separator: "+"))
        movedPaneCount += relocatedPanes(from: before, to: layout).count
    }

    #expect(
        shapes == [
            "1", "2", "2+1", "2+2", "2+3", "3+3", "3+4", "3+3+2",
            "3+3+3", "3+3+4", "3+4+4", "4+4+4", "4+4+5", "4+5+5", "5+5+5",
            "4+4+4+4",
        ])
    #expect(movedPaneCount == 4)
    #expect(TileLayout.canFit(paneCount: 35, metrics: metrics))
    #expect(!TileLayout.canFit(paneCount: 36, metrics: metrics))
}

@Test func addAndClosePreserveUniquePanesAndBalancedRows() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var layout = LayoutArrangement()
    for number in 1...16 {
        layout = TileLayout.add(layout, pane: PaneID(UInt64(number)), metrics: metrics)
    }

    layout = TileLayout.close(layout, pane: PaneID(4), metrics: metrics)
    let panes = layout.rows.flatMap { $0 }
    #expect(Set(panes).count == 15)
    #expect(panes.count == 15)
    #expect((layout.rows.map(\.count).max() ?? 0) - (layout.rows.map(\.count).min() ?? 0) <= 1)
}

@Test func framesStayInsideWindowWithoutOverlaps() {
    let metrics = LayoutMetrics(width: 1000, height: 700)
    let layout = LayoutArrangement(rows: [[PaneID(1), PaneID(2)], [PaneID(3)]])
    let frames = TileLayout.frames(layout, metrics: metrics)
    #expect(frames.count == 3)
    #expect(
        frames.values.allSatisfy {
            $0.minX >= 0 && $0.minY >= 0 && $0.maxX <= 1000 && $0.maxY <= 700
        }
    )
    #expect(frames[PaneID(1)]!.intersection(frames[PaneID(2)]!).isNull)
    #expect(frames[PaneID(1)]!.intersection(frames[PaneID(3)]!).isNull)
}

@Test func swapKeepsPaneNumbersOpaqueToTheLayout() {
    let layout = LayoutArrangement(rows: [[PaneID(1), PaneID(2)]])
    let swapped = TileLayout.swap(layout, PaneID(1), PaneID(2))
    #expect(swapped.rows == [[PaneID(2), PaneID(1)]])
}

@Test func duplicateAddDoesNotDuplicatePane() {
    let layout = LayoutArrangement(rows: [[PaneID(1), PaneID(2)]])
    #expect(
        TileLayout.add(layout, pane: PaneID(1), metrics: LayoutMetrics(width: 1728, height: 1117))
            == layout)
}

@Test func canFitReportsPrototypeCapacityAndMinimumOverflow() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    #expect(TileLayout.canFit(paneCount: 35, metrics: metrics))
    #expect(!TileLayout.canFit(paneCount: 36, metrics: metrics))

    let tooSmall = LayoutMetrics(width: 200, height: 100)
    let layout = LayoutArrangement(rows: [[PaneID(1)], [PaneID(2)]])
    #expect(!TileLayout.canFit(paneCount: 2, metrics: tooSmall))
    #expect(TileLayout.resize(layout, metrics: tooSmall) == layout)
}

@Test func windowResizePreservesMinimumsAndAllowsReflow() throws {
    let first = PaneID(1)
    let second = PaneID(2)
    let arrangement = LayoutArrangement(
        rows: [[first, second]], columnWeights: [[0.36, 0.64]])
    let minimums = [
        first: CGSize(width: 320, height: 142),
        second: CGSize(width: 320, height: 142),
    ]

    for scale in [1.0, 2.0] {
        let metrics = LayoutMetrics(
            width: 900, height: 400, cellWidth: 8, cellHeight: 15,
            headerHeight: 22, backingScaleFactor: scale)
        let proposed = CGSize(width: 800, height: 400)
        let clamped = try #require(
            TileLayout.constrainedSize(
                arrangement, metrics: metrics, minimumSizes: minimums, proposed: proposed))
        #expect(clamped.width > proposed.width && clamped.width < metrics.width)
        var finalMetrics = metrics
        finalMetrics.width = clamped.width
        finalMetrics.height = clamped.height
        let layout = TileLayout.resize(arrangement, metrics: finalMetrics)
        #expect(layout == arrangement)
        let frames = TileLayout.frames(layout, metrics: finalMetrics)
        #expect(
            frames.allSatisfy { id, frame in
                guard let minimum = minimums[id] else { return false }
                return frame.width >= minimum.width && frame.height >= minimum.height
            })

        let tall = CGSize(width: 330, height: 600)
        let reflowed = try #require(
            TileLayout.constrainedSize(
                arrangement, metrics: metrics, minimumSizes: minimums, proposed: tall))
        #expect(reflowed == tall)
        finalMetrics.width = tall.width
        finalMetrics.height = tall.height
        #expect(TileLayout.resize(arrangement, metrics: finalMetrics).rows.count == 2)

        let diagonal = CGSize(width: 500, height: 180)
        let bounded = try #require(
            TileLayout.constrainedSize(
                arrangement, metrics: metrics, minimumSizes: minimums, proposed: diagonal))
        finalMetrics.width = bounded.width
        finalMetrics.height = bounded.height
        let boundedFrames = TileLayout.frames(
            TileLayout.resize(arrangement, metrics: finalMetrics), metrics: finalMetrics)
        #expect(bounded.width >= diagonal.width && bounded.width <= metrics.width)
        #expect(bounded.height >= diagonal.height && bounded.height <= metrics.height)
        #expect(
            boundedFrames.allSatisfy { id, frame in
                guard let minimum = minimums[id] else { return false }
                return frame.width >= minimum.width && frame.height >= minimum.height
            })
    }
}

@Test func undersizedWindowCanGrowAndMissingMinimumsAreRejected() throws {
    let pane = PaneID(1)
    let arrangement = LayoutArrangement(rows: [[pane]])
    let metrics = LayoutMetrics(width: 250, height: 120, cellWidth: 8, cellHeight: 15)
    let minimums = [pane: CGSize(width: 320, height: 140)]
    #expect(
        TileLayout.constrainedSize(
            arrangement, metrics: metrics, minimumSizes: minimums,
            proposed: CGSize(width: 400, height: 100))
            == CGSize(width: 400, height: 120))
    #expect(
        TileLayout.constrainedSize(
            arrangement, metrics: metrics, minimumSizes: minimums,
            proposed: CGSize(width: 340, height: 160))
            == CGSize(width: 340, height: 160))
    #expect(
        TileLayout.constrainedSize(
            arrangement, metrics: metrics, minimumSizes: [:],
            proposed: CGSize(width: 400, height: 160)) == nil)
}

@Test func successiveSixteenPaneResizesKeepMeasuredMinimums() throws {
    let panes = (1...16).map { PaneID(UInt64($0)) }
    let minimums = Dictionary(
        uniqueKeysWithValues: panes.map { ($0, CGSize(width: 320, height: 142)) })
    let proposals = [
        CGSize(width: 1500, height: 1000),
        CGSize(width: 1000, height: 900),
        CGSize(width: 800, height: 400),
        CGSize(width: 500, height: 1200),
        CGSize(width: 1800, height: 300),
        CGSize(width: 600, height: 600),
        CGSize(width: 2000, height: 1100),
    ]
    for scale in [1.0, 2.0] {
        var metrics = LayoutMetrics(
            width: 1728, height: 1117, cellWidth: 8, cellHeight: 15,
            headerHeight: 22, backingScaleFactor: scale)
        var arrangement = LayoutArrangement()
        for pane in panes {
            arrangement = TileLayout.add(arrangement, pane: pane, metrics: metrics)
        }
        for proposed in proposals {
            let size = try #require(
                TileLayout.constrainedSize(
                    arrangement, metrics: metrics, minimumSizes: minimums, proposed: proposed))
            metrics.width = size.width
            metrics.height = size.height
            arrangement = TileLayout.resize(arrangement, metrics: metrics)
            let frames = TileLayout.frames(arrangement, metrics: metrics)
            #expect(frames.count == panes.count)
            #expect(
                frames.allSatisfy { id, frame in
                    guard let minimum = minimums[id] else { return false }
                    return frame.width >= minimum.width && frame.height >= minimum.height
                })
        }
    }
}

@Test func closeFillsTheFreedCellAndResetsOnlyTouchedColumnWeights() {
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2)], [PaneID(3), PaneID(4), PaneID(5)]],
        rowWeights: [0.4, 0.6],
        columnWeights: [[0.25, 0.75], [0.2, 0.3, 0.5]]
    )
    let closed = TileLayout.close(
        layout,
        pane: PaneID(1),
        metrics: LayoutMetrics(width: 1728, height: 1117)
    )

    #expect(closed.rows == [[PaneID(5), PaneID(2)], [PaneID(3), PaneID(4)]])
    #expect(closed.rowWeights == [0.4, 0.6])
    #expect(closed.columnWeights == [[1, 1], [0.5, 0.5]])
}

@Test func addingResetsOnlyTheTouchedRowAndResizeResetsAllWeights() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2)], [PaneID(3), PaneID(4)]],
        rowWeights: [0.4, 0.6],
        columnWeights: [[0.25, 0.75], [0.2, 0.8]]
    )
    let added = TileLayout.add(layout, pane: PaneID(5), metrics: metrics)
    #expect(added.rows == [[PaneID(1), PaneID(2)], [PaneID(3), PaneID(4), PaneID(5)]])
    #expect(added.rowWeights == [0.4, 0.6])
    #expect(added.columnWeights[0] == [0.25, 0.75])
    let touchedWeights = added.columnWeights[1]
    #expect(touchedWeights.count == 3)
    let hasEqualWeights = touchedWeights.allSatisfy { abs($0 - 1) < 1e-12 }
    #expect(hasEqualWeights)

    let singleRow = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2), PaneID(3), PaneID(4)]],
        rowWeights: [1],
        columnWeights: [[0.1, 0.2, 0.3, 0.4]]
    )
    let resized = TileLayout.resize(singleRow, metrics: metrics)
    #expect(resized.rows.count == 2)
    #expect(resized.rowWeights == [1, 1])
    #expect(resized.columnWeights == [[1, 1], [1, 1]])
}

@Test func addThatDissolvesARowResetsAllWeights() {
    let rows = [
        paneIDs(in: 1..<7),
        paneIDs(in: 7..<12),
        paneIDs(in: 12..<17),
        paneIDs(in: 17..<22),
        paneIDs(in: 22..<27),
        paneIDs(in: 27..<32),
    ]
    let layout = LayoutArrangement(
        rows: rows,
        rowWeights: [1, 2, 3, 4, 5, 6],
        columnWeights: rows.map { row in row.indices.map { Double($0 + 1) } }
    )
    let metrics = LayoutMetrics(
        width: 2260,
        height: 740,
        cellWidth: 8.0361328125,
        cellHeight: 15.310546875,
        headerHeight: 22
    )
    let added = TileLayout.add(layout, pane: PaneID(32), metrics: metrics)

    #expect(added.rows.count == 5)
    #expect(added.rows.flatMap { $0 }.contains(PaneID(32)))
    #expect(added.rowWeights == Array(repeating: 1, count: 5))
    #expect(added.columnWeights == added.rows.map { Array(repeating: 1, count: $0.count) })
}

@Test func reopenRestoresAnUnchangedLayoutAndFallsBackToAddAfterChanges() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    let before = LayoutArrangement(rows: [[PaneID(1), PaneID(2)]])
    let after = TileLayout.close(before, pane: PaneID(2), metrics: metrics)

    #expect(
        TileLayout.reopen(after, pane: PaneID(2), before: before, after: after, metrics: metrics)
            == before)

    let changed = TileLayout.add(after, pane: PaneID(3), metrics: metrics)
    let reopened = TileLayout.reopen(
        changed,
        pane: PaneID(2),
        before: before,
        after: after,
        metrics: metrics
    )
    #expect(reopened.rows.flatMap { $0 }.contains(PaneID(2)))
    #expect(reopened.rows.flatMap { $0 }.contains(PaneID(3)))
}

@Test func framesArePixelAlignedBoundedNonOverlappingAndKeepOnePointGaps() {
    let metrics = LayoutMetrics(width: 1000, height: 701, backingScaleFactor: 2)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2), PaneID(3)], [PaneID(4), PaneID(5)]],
        rowWeights: [0.37, 0.63],
        columnWeights: [[1, 2, 1], [3, 2]]
    )
    let frames = TileLayout.frames(layout, metrics: metrics)
    let panes = layout.rows.flatMap { $0 }

    #expect(frames.count == panes.count)
    for frame in frames.values {
        #expect(frame.minX >= 0 && frame.minY >= 0)
        #expect(frame.maxX <= 1000 && frame.maxY <= 701)
        for coordinate in [frame.minX, frame.minY, frame.maxX, frame.maxY] {
            let scaled = Double(coordinate) * 2
            #expect(abs(scaled - scaled.rounded()) < 1e-8)
        }
    }
    for index in panes.indices {
        for other in (index + 1)..<panes.count {
            #expect(frames[panes[index]]!.intersection(frames[panes[other]]!).isNull)
        }
    }
    #expect(abs(Double(frames[PaneID(2)]!.minX - frames[PaneID(1)]!.maxX) - 1) < 1e-8)
    #expect(abs(Double(frames[PaneID(1)]!.minY - frames[PaneID(4)]!.maxY) - 1) < 1e-8)
}

@Test func movingAColumnDividerChangesOnlyTheAdjacentPanesAndClampsToMinimum() throws {
    let metrics = LayoutMetrics(width: 1000, height: 700, backingScaleFactor: 2)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2), PaneID(3)], [PaneID(4), PaneID(5)]],
        rowWeights: [0.4, 0.6],
        columnWeights: [[1, 2, 1], [1, 1]]
    )
    let minimums = Dictionary(
        uniqueKeysWithValues: layout.rows.flatMap { $0 }.map {
            ($0, CGSize(width: 120, height: 100))
        }
    )
    let before = TileLayout.frames(layout, metrics: metrics)
    let moved = try #require(
        TileLayout.moveDivider(
            layout, divider: .column(row: 0, after: 0), by: 100,
            minimumSizes: minimums, metrics: metrics))
    let after = TileLayout.frames(moved, metrics: metrics)
    #expect(after[PaneID(1)]!.width - before[PaneID(1)]!.width == 100)
    #expect(before[PaneID(2)]!.width - after[PaneID(2)]!.width == 100)
    #expect(after[PaneID(3)] == before[PaneID(3)])
    #expect(after[PaneID(4)] == before[PaneID(4)])
    #expect(after[PaneID(5)] == before[PaneID(5)])

    let clamped = try #require(
        TileLayout.moveDivider(
            moved, divider: .column(row: 0, after: 0), by: 10_000,
            minimumSizes: minimums, metrics: metrics))
    let limited = TileLayout.frames(clamped, metrics: metrics)
    #expect(limited[PaneID(2)]!.width >= 120)
    #expect(limited[PaneID(2)]!.width < 120.5)
    #expect(limited[PaneID(3)] == before[PaneID(3)])
    #expect(
        TileLayout.moveDivider(
            clamped, divider: .column(row: 0, after: 0), by: 20,
            minimumSizes: minimums, metrics: metrics) == clamped)
}

@Test func dividerMovementDoesNotShrinkAnAlreadyUndersizedPane() throws {
    let metrics = LayoutMetrics(width: 400, height: 300, backingScaleFactor: 2)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2)]], columnWeights: [[1, 3]])
    let minimums = [
        PaneID(1): CGSize(width: 150, height: 100),
        PaneID(2): CGSize(width: 150, height: 100),
    ]
    let before = TileLayout.frames(layout, metrics: metrics)
    #expect(before[PaneID(1)]!.width < 150)
    #expect(
        TileLayout.moveDivider(
            layout, divider: .column(row: 0, after: 0), by: -50,
            minimumSizes: minimums, metrics: metrics) == layout)
    let improved = try #require(
        TileLayout.moveDivider(
            layout, divider: .column(row: 0, after: 0), by: 80,
            minimumSizes: minimums, metrics: metrics))
    let after = TileLayout.frames(improved, metrics: metrics)
    #expect(after[PaneID(1)]!.width > before[PaneID(1)]!.width)
    #expect(after[PaneID(2)]!.width >= 150)
}

@Test func movingARowDividerRespectsTheLargestMinimumInEachRow() throws {
    let metrics = LayoutMetrics(width: 1000, height: 700, backingScaleFactor: 2)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2)], [PaneID(3), PaneID(4)], [PaneID(5), PaneID(6)]])
    let minimums = [
        PaneID(1): CGSize(width: 120, height: 100),
        PaneID(2): CGSize(width: 120, height: 200),
        PaneID(3): CGSize(width: 120, height: 100),
        PaneID(4): CGSize(width: 120, height: 180),
        PaneID(5): CGSize(width: 120, height: 100),
        PaneID(6): CGSize(width: 120, height: 100),
    ]
    let before = TileLayout.frames(layout, metrics: metrics)
    let moved = try #require(
        TileLayout.moveDivider(
            layout, divider: .row(after: 0), by: 100,
            minimumSizes: minimums, metrics: metrics))
    let after = TileLayout.frames(moved, metrics: metrics)
    #expect(after[PaneID(1)]!.height >= 200)
    #expect(after[PaneID(1)]!.height < 200.5)
    #expect(after[PaneID(3)]!.height > before[PaneID(3)]!.height)
    #expect(after[PaneID(5)] == before[PaneID(5)])
    #expect(after[PaneID(6)] == before[PaneID(6)])
}

@Test func balancingIsScopedAndDoesNotMakeUndersizedPanesSmaller() throws {
    let metrics = LayoutMetrics(width: 1000, height: 700)
    let layout = LayoutArrangement(
        rows: [[PaneID(1), PaneID(2)], [PaneID(3), PaneID(4)]],
        rowWeights: [0.4, 0.6], columnWeights: [[0.3, 0.7], [0.6, 0.4]])
    var minimums = Dictionary(
        uniqueKeysWithValues: layout.rows.flatMap { $0 }.map {
            ($0, CGSize(width: 100, height: 100))
        }
    )
    let columns = try #require(
        TileLayout.balance(
            layout, divider: .column(row: 0, after: 0),
            minimumSizes: minimums, metrics: metrics))
    #expect(columns.columnWeights[0] == [1, 1])
    #expect(columns.columnWeights[1] == layout.columnWeights[1])
    #expect(columns.rowWeights == layout.rowWeights)
    let rows = try #require(
        TileLayout.balance(
            layout, divider: .row(after: 0), minimumSizes: minimums, metrics: metrics)
    )
    #expect(rows.rowWeights == [1, 1])
    #expect(rows.columnWeights == layout.columnWeights)

    minimums[PaneID(2)] = CGSize(width: 800, height: 100)
    #expect(
        TileLayout.balance(
            layout, divider: .column(row: 0, after: 0),
            minimumSizes: minimums, metrics: metrics) == nil)
    #expect(TileLayout.balance(layout, minimumSizes: minimums, metrics: metrics) == nil)
    #expect(
        TileLayout.moveDivider(
            layout, divider: .row(after: Int.max), by: 10,
            minimumSizes: minimums, metrics: metrics) == nil)
    #expect(
        TileLayout.moveDivider(
            layout, divider: .column(row: 0, after: Int.max), by: 10,
            minimumSizes: minimums, metrics: metrics) == nil)
    #expect(
        TileLayout.moveDivider(
            layout, divider: .row(after: 0), by: .nan,
            minimumSizes: minimums, metrics: metrics) == nil)
}

@Test func randomizedDividerMovesKeepOtherFramesAndRespectMinimums() throws {
    var random = LayoutRandom(state: 21)
    let rows = [
        [PaneID(1), PaneID(2), PaneID(3)],
        [PaneID(4), PaneID(5), PaneID(6)],
        [PaneID(7), PaneID(8), PaneID(9)],
    ]
    for scale in [1.0, 2.0] {
        for _ in 0..<5000 {
            let metrics = LayoutMetrics(
                width: Double(700 + random.next(upperBound: 1000)),
                height: Double(450 + random.next(upperBound: 700)),
                backingScaleFactor: scale)
            let layout = LayoutArrangement(
                rows: rows,
                rowWeights: rows.map { _ in Double(1 + random.next(upperBound: 10)) },
                columnWeights: rows.map { row in
                    row.map { _ in Double(1 + random.next(upperBound: 10)) }
                })
            let minimums = Dictionary(
                uniqueKeysWithValues: rows.flatMap { $0 }.map {
                    (
                        $0,
                        CGSize(
                            width: 120 + random.next(upperBound: 230),
                            height: 80 + random.next(upperBound: 140))
                    )
                })
            let divider: TileDivider =
                random.next(upperBound: 2) == 0
                ? .row(after: random.next(upperBound: 2))
                : .column(row: random.next(upperBound: 3), after: random.next(upperBound: 2))
            let delta = Double(random.next(upperBound: 801) - 400)
            let before = TileLayout.frames(layout, metrics: metrics)
            let moved = try #require(
                TileLayout.moveDivider(
                    layout, divider: divider, by: delta, minimumSizes: minimums, metrics: metrics))
            let after = TileLayout.frames(moved, metrics: metrics)
            for row in rows.indices {
                for column in rows[row].indices {
                    let pane = rows[row][column]
                    let previous = try #require(before[pane])
                    let current = try #require(after[pane])
                    let minimum = try #require(minimums[pane])
                    #expect(current.width >= minimum.width || current.width >= previous.width)
                    #expect(current.height >= minimum.height || current.height >= previous.height)
                    switch divider {
                    case .row(let boundary) where row != boundary && row != boundary + 1:
                        #expect(current == previous)
                    case .column(let affectedRow, let boundary)
                    where row != affectedRow || (column != boundary && column != boundary + 1):
                        #expect(current == previous)
                    default:
                        break
                    }
                }
            }
        }
    }
}

@Test func hysteresisKeepsRowCountMonotonicAcrossWindowResizes() {
    for paneCount in 2...24 {
        let panes = (1...paneCount).map { PaneID(UInt64($0)) }

        var widthMetrics = LayoutMetrics(width: 3440, height: 1117)
        var widthLayout = TileLayout.resize(
            LayoutArrangement(rows: [panes]),
            metrics: widthMetrics
        )
        var previousRows = widthLayout.rows.count
        for width in stride(from: 3440, through: 720, by: -20) {
            widthMetrics.width = Double(width)
            widthLayout = TileLayout.resize(widthLayout, metrics: widthMetrics)
            #expect(widthLayout.rows.count >= previousRows)
            previousRows = widthLayout.rows.count
        }

        var heightMetrics = LayoutMetrics(width: 1728, height: 2560)
        var heightLayout = TileLayout.resize(
            LayoutArrangement(rows: [panes]),
            metrics: heightMetrics
        )
        previousRows = heightLayout.rows.count
        for height in stride(from: 2560, through: 600, by: -20) {
            heightMetrics.height = Double(height)
            heightLayout = TileLayout.resize(heightLayout, metrics: heightMetrics)
            #expect(heightLayout.rows.count <= previousRows)
            previousRows = heightLayout.rows.count
        }
    }
}

@Test func closeSequenceMatchesTheStablePlacementPrototype() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var layout = LayoutArrangement()
    for number in 0..<12 {
        layout = TileLayout.add(layout, pane: PaneID(UInt64(number)), metrics: metrics)
    }

    let expectedShapes = ["3+4+4", "3+3+4", "3+3+3", "3+3+2", "3+2+2", "3+3"]
    for (victim, expectedShape) in zip([5, 0, 11, 7, 3, 9], expectedShapes) {
        layout = TileLayout.close(layout, pane: PaneID(UInt64(victim)), metrics: metrics)
        #expect(layout.rows.map { String($0.count) }.joined(separator: "+") == expectedShape)
    }
}

@Test func addsAndClosesRespectStablePlacementMoveBounds() {
    let metrics = LayoutMetrics(width: 1728, height: 1117)
    var layout = LayoutArrangement(rows: [[PaneID(1)]])
    for id in 2...16 {
        let before = layout
        layout = TileLayout.add(layout, pane: PaneID(UInt64(id)), metrics: metrics)
        let moved = relocatedPanes(from: before, to: layout)
        if layout.rows.count == before.rows.count {
            #expect(moved.isEmpty)
        } else {
            let maximumMoved = layout.rows.flatMap { $0 }.count / layout.rows.count - 1
            #expect(moved.count <= maximumMoved)
        }
    }

    for id in [5, 0, 11, 7, 3, 9] {
        let before = layout
        layout = TileLayout.close(layout, pane: PaneID(UInt64(id)), metrics: metrics)
        let moved = relocatedPanes(from: before, to: layout)
        if layout.rows.count == before.rows.count {
            #expect(moved.count <= 1)
        } else if layout.rows.count == before.rows.count - 1 {
            #expect(moved.count <= before.rows.last!.count + 1)
        }
    }
}

@Test func seededRandomWalkPreservesArrangementAndFrameInvariants() {
    let geometries: [(Double, Double)] = [
        (1728, 1117),
        (1470, 956),
        (2560, 1440),
        (3440, 1440),
        (1440, 2560),
    ]

    for seed in 1...8 {
        var random = LayoutRandom(state: UInt64(seed))
        let geometry = geometries[random.next(upperBound: geometries.count)]
        var metrics = LayoutMetrics(width: geometry.0, height: geometry.1)
        var layout = LayoutArrangement(rows: [[PaneID(1)]])
        var nextPaneID: UInt64 = 2
        var closed: [(pane: PaneID, before: LayoutArrangement, after: LayoutArrangement)] = []

        for _ in 0..<1000 {
            let paneCount = layout.rows.reduce(0) { $0 + $1.count }
            let operation = random.next(upperBound: 11)

            if operation < 5,
                TileLayout.canFit(paneCount: paneCount + 1, metrics: metrics)
            {
                let pane = PaneID(nextPaneID)
                nextPaneID += 1
                layout = TileLayout.add(layout, pane: pane, metrics: metrics)
            } else if operation < 9, paneCount > 1 {
                let panes = layout.rows.flatMap { $0 }
                let pane = panes[random.next(upperBound: panes.count)]
                let before = layout
                layout = TileLayout.close(layout, pane: pane, metrics: metrics)
                closed.append((pane, before, layout))
                if closed.count > 10 {
                    closed.removeFirst()
                }
            } else if operation == 9 {
                metrics.width = Double(900 + random.next(upperBound: 2541))
                metrics.height = Double(600 + random.next(upperBound: 1961))
                layout = TileLayout.resize(layout, metrics: metrics)
            } else if let snapshot = closed.popLast() {
                let exactRestore = layout == snapshot.after
                layout = TileLayout.reopen(
                    layout,
                    pane: snapshot.pane,
                    before: snapshot.before,
                    after: snapshot.after,
                    metrics: metrics
                )
                if exactRestore {
                    #expect(layout == snapshot.before)
                }
            } else if TileLayout.canFit(paneCount: paneCount + 1, metrics: metrics) {
                let pane = PaneID(nextPaneID)
                nextPaneID += 1
                layout = TileLayout.add(layout, pane: pane, metrics: metrics)
            }

            expectLayoutInvariants(layout, metrics: metrics)
        }
    }
}

private struct LayoutRandom {
    var state: UInt64

    mutating func next(upperBound: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 32) % UInt64(upperBound))
    }
}

private func paneIDs(in range: Range<Int>) -> [PaneID] {
    range.map { PaneID(UInt64($0)) }
}

private func relocatedPanes(from before: LayoutArrangement, to after: LayoutArrangement) -> [PaneID]
{
    let oldPositions = positions(in: before)
    let newPositions = positions(in: after)
    return oldPositions.keys.filter { pane in
        guard let old = oldPositions[pane], let new = newPositions[pane] else {
            return false
        }
        return old.row != new.row
    }
}

private func positions(in layout: LayoutArrangement) -> [PaneID: (row: Int, column: Int)] {
    var result: [PaneID: (row: Int, column: Int)] = [:]
    for row in layout.rows.indices {
        for column in layout.rows[row].indices {
            result[layout.rows[row][column]] = (row, column)
        }
    }
    return result
}

private func expectLayoutInvariants(_ layout: LayoutArrangement, metrics: LayoutMetrics) {
    let panes = layout.rows.flatMap { $0 }
    #expect(layout.rows.allSatisfy { !$0.isEmpty })
    #expect(Set(panes).count == panes.count)
    if let shortest = layout.rows.map(\.count).min(),
        let longest = layout.rows.map(\.count).max()
    {
        #expect(longest - shortest <= 1)
    }

    let frames = TileLayout.frames(layout, metrics: metrics)
    #expect(frames.count == panes.count)
    for pane in panes {
        let frame = frames[pane]!
        #expect(frame.minX >= 0 && frame.minY >= 0)
        #expect(frame.maxX <= metrics.width && frame.maxY <= metrics.height)
    }
    for index in panes.indices {
        for other in (index + 1)..<panes.count {
            #expect(frames[panes[index]]!.intersection(frames[panes[other]]!).isNull)
        }
    }
}
