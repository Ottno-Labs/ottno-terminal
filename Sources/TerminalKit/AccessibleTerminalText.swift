import Foundation
import SwiftTerm

struct AccessibleTerminalText {
    let value: String
    let insertionPoint: Int?
    private let lineStarts: [Int]

    init(_ snapshot: TerminalContentSnapshot) {
        var value = ""
        var utf16Count = 0
        var insertionPoint: Int?

        for (index, row) in snapshot.rows.enumerated() {
            if index > 0 && !row.isWrapped {
                value.append("\n")
                utf16Count += 1
            }
            let cursor =
                row.absoluteRow == snapshot.cursorRow
                    && (0...row.cells.count).contains(snapshot.cursorColumn)
                ? snapshot.cursorColumn
                : nil
            let writtenEnd =
                row.cells.lastIndex { $0.width > 0 && !$0.isBlank }.map { $0 + 1 } ?? 0
            let end = max(writtenEnd, cursor ?? 0)
            var previousGlyphOffset = utf16Count

            for column in 0..<end {
                let cell = row.cells[column]
                if cursor == column {
                    insertionPoint = cell.width == 0 ? previousGlyphOffset : utf16Count
                }
                guard cell.width > 0 else { continue }
                previousGlyphOffset = utf16Count
                let text = cell.isBlank ? " " : cell.text
                value.append(text)
                utf16Count += text.utf16.count
            }
            if cursor == end {
                let inWideCell = end < row.cells.count && row.cells[end].width == 0
                insertionPoint = inWideCell ? previousGlyphOffset : utf16Count
            }
        }

        self.value = value
        self.insertionPoint = insertionPoint
        lineStarts =
            [0]
            + value.utf16.enumerated().compactMap { offset, unit in
                unit == 10 ? offset + 1 : nil
            }
    }

    func line(for offset: Int) -> Int? {
        guard (0...value.utf16.count).contains(offset) else { return nil }
        return lineStarts.lastIndex { $0 <= offset }
    }

    func range(forLine line: Int) -> NSRange? {
        guard lineStarts.indices.contains(line) else { return nil }
        let start = lineStarts[line]
        let end = line + 1 < lineStarts.count ? lineStarts[line + 1] : value.utf16.count
        return NSRange(location: start, length: end - start)
    }
}
