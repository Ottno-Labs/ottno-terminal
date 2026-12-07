import AppKit
import Darwin
import TileLayout

struct PanePosition {
    let row: Int
    let column: Int
}

func fail(_ message: String) -> Never {
    fputs("layout-lab: \(message)\n", stderr)
    exit(EXIT_FAILURE)
}

func parsePair(_ value: String, option: String) -> (Double, Double) {
    let components = value.lowercased().split(separator: "x", omittingEmptySubsequences: false)
    guard components.count == 2,
        let first = Double(components[0]),
        let second = Double(components[1]),
        first.isFinite,
        second.isFinite,
        first > 0,
        second > 0
    else {
        fail("\(option) expects two positive numbers separated by x")
    }
    return (first, second)
}

func panePositions(_ rows: [[PaneID]]) -> [PaneID: PanePosition] {
    var result: [PaneID: PanePosition] = [:]
    for row in rows.indices {
        for column in rows[row].indices {
            result[rows[row][column]] = PanePosition(row: row, column: column)
        }
    }
    return result
}

func formatPanes(_ panes: [PaneID]) -> String {
    guard !panes.isEmpty else {
        return "[]"
    }
    return "[" + panes.map { String($0.rawValue) }.joined(separator: ", ") + "]"
}

let defaultFont = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
var size = (1728.0, 1117.0)
var cell = (
    Double(defaultFont.maximumAdvancement.width),
    Double(defaultFont.ascender - defaultFont.descender + defaultFont.leading)
)
var headerHeight = 22.0
var backingScaleFactor = 1.0
var hysteresis = 0.08
var sequence = Array(repeating: "add", count: 15).joined(separator: " ")

let arguments = Array(CommandLine.arguments.dropFirst())
var argumentIndex = 0
while argumentIndex < arguments.count {
    let option = arguments[argumentIndex]
    argumentIndex += 1
    switch option {
    case "--help", "-h":
        print(
            """
            Usage: layout-lab [--size WIDTHxHEIGHT] [--cell WIDTHxHEIGHT] [--header POINTS]
                              [--scale FACTOR] [--hysteresis VALUE] [--sequence "OPERATIONS"]

            Operations: add, close PANE, swap PANE PANE, resize WIDTHxHEIGHT, reopen
            Defaults to the current system monospaced font metrics and 15 adds after pane 1.
            """
        )
        exit(EXIT_SUCCESS)
    case "--size", "--cell", "--sequence", "--header", "--scale", "--hysteresis":
        guard argumentIndex < arguments.count else {
            fail("\(option) requires a value")
        }
        let value = arguments[argumentIndex]
        argumentIndex += 1
        switch option {
        case "--size":
            size = parsePair(value, option: option)
        case "--cell":
            cell = parsePair(value, option: option)
        case "--sequence":
            sequence = value
        case "--header":
            guard let parsed = Double(value), parsed.isFinite, parsed >= 0 else {
                fail("--header expects a nonnegative number")
            }
            headerHeight = parsed
        case "--scale":
            guard let parsed = Double(value), parsed.isFinite, parsed > 0 else {
                fail("--scale expects a positive number")
            }
            backingScaleFactor = parsed
        case "--hysteresis":
            guard let parsed = Double(value), parsed.isFinite, parsed >= 0 else {
                fail("--hysteresis expects a nonnegative number")
            }
            hysteresis = parsed
        default:
            fail("unsupported option \(option)")
        }
    default:
        fail("unknown option \(option); use --help for usage")
    }
}

var metrics = LayoutMetrics(
    width: size.0,
    height: size.1,
    cellWidth: cell.0,
    cellHeight: cell.1,
    headerHeight: headerHeight,
    hysteresis: hysteresis,
    backingScaleFactor: backingScaleFactor
)
var layout = LayoutArrangement(rows: [[PaneID(1)]])
var nextPaneID: UInt64 = 2
var closed: [(pane: PaneID, before: LayoutArrangement, after: LayoutArrangement)] = []
let operations = sequence.split(whereSeparator: \.isWhitespace).map(String.init)

print(
    String(
        format:
            "Initial: %.0f x %.0f pt, cells %.4f x %.4f pt, header %.1f pt, scale %.2f, hysteresis %.2f",
        metrics.width,
        metrics.height,
        metrics.cellWidth,
        metrics.cellHeight,
        metrics.headerHeight,
        metrics.backingScaleFactor,
        metrics.hysteresis
    )
)
print("  [1]")

var operationIndex = 0
var step = 0
while operationIndex < operations.count {
    let operation = operations[operationIndex]
    operationIndex += 1
    step += 1
    let before = layout
    var status = operation
    switch operation {
    case "add":
        let paneCount = layout.rows.reduce(0) { $0 + $1.count }
        if TileLayout.canFit(paneCount: paneCount + 1, metrics: metrics) {
            layout = TileLayout.add(layout, pane: PaneID(nextPaneID), metrics: metrics)
            nextPaneID += 1
        } else {
            status = "add (overflow: no layout meets the minimum)"
        }
    case "close":
        guard operationIndex < operations.count,
            let rawValue = UInt64(operations[operationIndex]),
            let pane = layout.rows.flatMap({ $0 }).first(where: { $0.rawValue == rawValue })
        else {
            fail("close requires an existing pane number")
        }
        operationIndex += 1
        let snapshot = layout
        layout = TileLayout.close(layout, pane: pane, metrics: metrics)
        closed.append((pane, snapshot, layout))
        if closed.count > 10 {
            closed.removeFirst()
        }
    case "swap":
        guard operationIndex + 1 < operations.count,
            let firstValue = UInt64(operations[operationIndex]),
            let secondValue = UInt64(operations[operationIndex + 1])
        else {
            fail("swap requires two pane numbers")
        }
        operationIndex += 2
        let first = PaneID(firstValue)
        let second = PaneID(secondValue)
        guard layout.rows.flatMap({ $0 }).contains(first),
            layout.rows.flatMap({ $0 }).contains(second)
        else {
            fail("swap requires two existing panes")
        }
        layout = TileLayout.swap(layout, first, second)
    case "resize":
        guard operationIndex < operations.count else {
            fail("resize requires WIDTHxHEIGHT")
        }
        let newSize = parsePair(operations[operationIndex], option: "resize")
        operationIndex += 1
        metrics.width = newSize.0
        metrics.height = newSize.1
        layout = TileLayout.resize(layout, metrics: metrics)
    case "reopen":
        guard let snapshot = closed.popLast() else {
            fail("reopen requires a pane in the close history")
        }
        layout = TileLayout.reopen(
            layout,
            pane: snapshot.pane,
            before: snapshot.before,
            after: snapshot.after,
            metrics: metrics
        )
    default:
        fail("unknown operation \(operation)")
    }

    let oldPositions = panePositions(before.rows)
    let newPositions = panePositions(layout.rows)
    let existingPanes = oldPositions.keys
        .filter { newPositions[$0] != nil }
        .sorted { $0.rawValue < $1.rawValue }
    let moved = existingPanes.filter { oldPositions[$0]!.row != newPositions[$0]!.row }
    let shifted = existingPanes.filter {
        oldPositions[$0]!.row == newPositions[$0]!.row
            && oldPositions[$0]!.column != newPositions[$0]!.column
    }
    let shape = layout.rows.map { String($0.count) }.joined(separator: "+")
    let paneCount = layout.rows.reduce(0) { $0 + $1.count }
    print(
        "\(step + 1). \(status): \(shape.isEmpty ? "empty" : shape), "
            + "moved \(formatPanes(moved)), shifted \(formatPanes(shifted)), "
            + "can fit next \(TileLayout.canFit(paneCount: paneCount + 1, metrics: metrics))"
    )
    for row in layout.rows {
        print("  " + row.map { "[\($0.rawValue)]" }.joined(separator: " "))
    }
    let frames = TileLayout.frames(layout, metrics: metrics)
    for pane in layout.rows.flatMap({ $0 }).sorted(by: { $0.rawValue < $1.rawValue }) {
        guard let frame = frames[pane] else {
            fail("layout produced no frame for pane \(pane.rawValue)")
        }
        print(
            String(
                format: "    %llu: x %.2f y %.2f w %.2f h %.2f",
                pane.rawValue,
                Double(frame.minX),
                Double(frame.minY),
                Double(frame.width),
                Double(frame.height)
            )
        )
    }
}
