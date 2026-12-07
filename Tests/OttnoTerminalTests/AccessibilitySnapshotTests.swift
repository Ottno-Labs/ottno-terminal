import AppKit
import SwiftTerm
import Testing

@testable import OttnoTerminal
@testable import TerminalKit

@MainActor
private func accessibleText(_ text: String) throws -> AccessibleTerminalText {
    let view = LocalProcessTerminalView(frame: .zero)
    view.feed(text: text)
    return AccessibleTerminalText(
        try #require(view.terminalContentSnapshot(region: .viewport))
    )
}

@MainActor
@Test func accessibleTextMapsWideAndCombiningTextToUTF16() throws {
    let text = try accessibleText("界x\r\ny")
    #expect(text.value.hasPrefix("界x\ny\n"))
    #expect(text.insertionPoint == 4)

    let unicode = try accessibleText("a\u{0301}😃")
    #expect(unicode.value.hasPrefix("a\u{0301}😃\n"))
    #expect(unicode.insertionPoint == 4)
}

@MainActor
@Test func accessibleTextKeepsCursorInUnwrittenCellsAndWideContinuations() throws {
    let blank = try accessibleText("\u{1b}[10C")
    #expect(blank.value.hasPrefix(String(repeating: " ", count: 10) + "\n"))
    #expect(blank.insertionPoint == 10)

    let continuation = try accessibleText("界\u{1b}[1;2H")
    #expect(continuation.value.hasPrefix("界\n"))
    #expect(continuation.insertionPoint == 0)
}

@MainActor
@Test func accessibleTextJoinsSoftWrappedRows() throws {
    let wrapped = try accessibleText(String(repeating: "x", count: 81))
    #expect(wrapped.value.hasPrefix(String(repeating: "x", count: 81) + "\n"))
    #expect(wrapped.insertionPoint == 81)
}

@MainActor
@Test func terminalTextAreaExposesUnicodeCaretAndNavigation() throws {
    let view = GuardedTerminalView(frame: .zero)
    view.feed(text: "界a\u{0301}😃\r\nβ")

    let value = try #require(view.accessibilityValue() as? String)
    #expect(view.isAccessibilityElement())
    #expect(view.accessibilityRole() == .textArea)
    #expect(value.hasPrefix("界a\u{0301}😃\nβ\n"))
    #expect(view.accessibilityNumberOfCharacters() == value.utf16.count)
    #expect(
        view.accessibilityVisibleCharacterRange()
            == NSRange(location: 0, length: value.utf16.count))
    #expect(view.accessibilitySelectedTextRange() == NSRange(location: 7, length: 0))
    #expect(view.accessibilityInsertionPointLineNumber() == 1)
    #expect(
        view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.accessibilityValue)))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilitySelectedTextRange(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilitySelectedText(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilityValue(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilitySelectedTextRanges(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilityVisibleCharacterRange(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilityInsertionPointLineNumber(_:))))
    #expect(
        !view.isAccessibilitySelectorAllowed(
            #selector(NSAccessibilityProtocol.setAccessibilityNumberOfCharacters(_:))))
    #expect(view.accessibilityString(for: NSRange(location: 1, length: 2)) == "a\u{0301}")
    #expect(view.accessibilityRange(for: 4) == NSRange(location: 3, length: 2))
    #expect(view.accessibilityLine(for: 6) == 1)
    #expect(view.accessibilityRange(forLine: 0) == NSRange(location: 0, length: 6))
    #expect(view.accessibilityRange(forLine: 1) == NSRange(location: 6, length: 2))
}

@MainActor
@Test func terminalTextAreaRejectsInvalidNavigationRanges() {
    let view = GuardedTerminalView(frame: .zero)
    view.feed(text: "test")

    #expect(view.accessibilityString(for: NSRange(location: NSNotFound, length: 1)) == nil)
    #expect(view.accessibilityString(for: NSRange(location: 0, length: Int.max)) == nil)
    #expect(view.accessibilityRange(for: -1).location == NSNotFound)
    #expect(view.accessibilityLine(for: Int.max) == NSNotFound)
    #expect(view.accessibilityRange(forLine: -1).location == NSNotFound)
}

@MainActor
@Test func terminalTextAreaDoesNotReportTheCaretAsAnActiveSelection() {
    let view = GuardedTerminalView(frame: .zero)
    view.feed(text: "selected text")
    view.selectAll()

    #expect(view.selectionActive)
    #expect(view.accessibilitySelectedTextRange().location == NSNotFound)
    #expect(view.accessibilityInsertionPointLineNumber() == NSNotFound)
    #expect(view.accessibilitySelectedText()?.contains("selected text") == true)

    view.selectNone()
    #expect(view.accessibilitySelectedTextRange() == NSRange(location: 13, length: 0))
    #expect(view.accessibilitySelectedText() == nil)
}

@MainActor
@Test func terminalTextAreaTracksTheViewportWithoutAnOffscreenCaret() throws {
    let view = GuardedTerminalView(frame: .zero)
    view.feed(text: (0..<40).map { "row\($0)\r\n" }.joined())

    let liveValue = try #require(view.accessibilityValue() as? String)
    #expect(!liveValue.contains("row0\n"))
    #expect(view.accessibilitySelectedTextRange().location != NSNotFound)

    view.scrollTo(row: 0)
    let scrolledValue = try #require(view.accessibilityValue() as? String)
    #expect(scrolledValue.hasPrefix("row0\n"))
    #expect(view.accessibilitySelectedTextRange().location == NSNotFound)
    #expect(view.accessibilityInsertionPointLineNumber() == NSNotFound)

    view.scrollTo(row: Int.max)
    #expect(view.accessibilityValue() as? String == liveValue)
    #expect(view.accessibilitySelectedTextRange().location != NSNotFound)
}

@MainActor
@Test func terminalTextAreaKeepsMixedDirectionTextInLogicalOrder() throws {
    let view = GuardedTerminalView(frame: .zero)
    let line = "abc אבג 123"
    view.feed(text: line)

    let value = try #require(view.accessibilityValue() as? String)
    #expect(value.hasPrefix(line + "\n"))
    #expect(view.accessibilitySelectedTextRange() == NSRange(location: line.utf16.count, length: 0))
    #expect(view.accessibilityString(for: NSRange(location: 4, length: 3)) == "אבג")
}

@MainActor
@Test func terminalTextAreaCanBeQueriedDuringConcurrentOutput() async throws {
    let view = GuardedTerminalView(frame: .zero)
    let sender = view.feedSender
    let writer = Task.detached {
        for index in 0..<500 {
            guard !Task.isCancelled else { return }
            sender.feed(text: "row \(index) 界\r\n")
        }
    }
    defer { writer.cancel() }

    for _ in 0..<100 {
        let value = try #require(view.accessibilityValue() as? String)
        #expect(!value.contains("\0"))
        _ = view.accessibilitySelectedTextRange()
        _ = view.accessibilityRange(forLine: 0)
    }
    await writer.value
    let value = try #require(view.accessibilityValue() as? String)
    #expect(value.contains("row 499 界"))
}

@MainActor
@Test func focusedOutputDifferenceReportsNewTextWithoutReplayingExistingContent() throws {
    let view = LocalProcessTerminalView(frame: .zero)
    view.feed(text: "previous content\r\n")
    let before = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    view.feed(text: "界a\u{0301}😃")
    let after = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    #expect(TerminalOutputDifference.message(from: before, to: after) == "界a\u{0301}😃")

    view.feed(text: "\u{1b}[31m")
    let stylingOnly = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    #expect(TerminalOutputDifference.message(from: after, to: stylingOnly) == nil)

    let replacementView = LocalProcessTerminalView(frame: .zero)
    replacementView.feed(text: "before")
    let replacementBefore = TerminalOutputFrame(
        try #require(
            replacementView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    replacementView.feed(text: "\rxy")
    let replacementAfter = TerminalOutputFrame(
        try #require(
            replacementView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    #expect(
        TerminalOutputDifference.message(from: replacementBefore, to: replacementAfter) == "xy")
}

@MainActor
@Test func focusedOutputDifferenceBoundsLargeAndDiscontinuousOutput() throws {
    let view = LocalProcessTerminalView(frame: .zero)
    let before = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    view.feed(text: String(repeating: "界", count: 400))
    let after = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    let message = try #require(TerminalOutputDifference.message(from: before, to: after))
    #expect(message.hasPrefix(String(repeating: "界", count: 300)))
    #expect(message.hasSuffix("Some terminal output was omitted."))

    let emptyView = LocalProcessTerminalView(frame: .zero)
    let emptySnapshot = try #require(
        emptyView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100)))
    let originalCell = try #require(emptySnapshot.rows.first?.cells.first)
    let oversizedCell = TerminalCellSnapshot(
        text: "a" + String(repeating: "\u{0301}", count: 400),
        width: 1, attribute: originalCell.attribute)
    let oversizedRow = TerminalContentRowSnapshot(
        absoluteRow: emptySnapshot.capturedRange.lowerBound, cells: [oversizedCell])
    let oversizedSnapshot = TerminalContentSnapshot(
        inputState: emptySnapshot.inputState, bufferKind: emptySnapshot.bufferKind,
        dimensions: emptySnapshot.dimensions, capturedRange: emptySnapshot.capturedRange,
        liveTopRow: emptySnapshot.liveTopRow, rows: [oversizedRow])
    #expect(
        TerminalOutputDifference.message(
            from: TerminalOutputFrame(emptySnapshot), to: TerminalOutputFrame(oversizedSnapshot))
            == "Some terminal output was omitted.")

    view.feed(text: "\u{1b}[?1049hprevious alternate content")
    let alternate = TerminalOutputFrame(
        try #require(view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100))))
    #expect(
        TerminalOutputDifference.message(from: after, to: alternate)
            == "Some terminal output was omitted.")

    let scrollingView = LocalProcessTerminalView(frame: .zero)
    let scrollBefore = TerminalOutputFrame(
        try #require(
            scrollingView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 3))))
    scrollingView.feed(text: (0..<80).map { "line\($0)\r\n" }.joined())
    let scrollAfter = TerminalOutputFrame(
        try #require(
            scrollingView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 3))))
    let scrollMessage = try #require(
        TerminalOutputDifference.message(from: scrollBefore, to: scrollAfter))
    #expect(scrollMessage.hasSuffix("Some terminal output was omitted."))
}
