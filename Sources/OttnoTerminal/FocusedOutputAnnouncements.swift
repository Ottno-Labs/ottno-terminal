import AppKit
import Foundation
import OSLog
import SwiftTerm

struct TerminalOutputFrame {
    struct Row {
        let number: Int
        let text: String
        let isWrapped: Bool
    }

    let buffer: Terminal.BufferKind
    let dimensions: TerminalDimensions
    let range: Range<Int>
    let rows: [Row]

    init(_ snapshot: TerminalContentSnapshot) {
        buffer = snapshot.bufferKind
        dimensions = snapshot.dimensions
        range = snapshot.capturedRange
        rows = snapshot.rows.map {
            Row(number: $0.absoluteRow, text: $0.text, isWrapped: $0.isWrapped)
        }
    }
}

enum TerminalOutputDifference {
    private static let utf16Limit = 300
    private static let omissionMessage = "Some terminal output was omitted."

    static func message(from previous: TerminalOutputFrame, to current: TerminalOutputFrame)
        -> String?
    {
        guard previous.buffer == current.buffer, previous.dimensions == current.dimensions,
            current.range.upperBound >= previous.range.upperBound
        else { return omissionMessage }

        let previousRows = Dictionary(
            uniqueKeysWithValues: previous.rows.map { ($0.number, $0.text) })
        var result = ""
        var remaining = utf16Limit
        var lastRow: Int?
        var omitted = current.range.lowerBound > previous.range.upperBound
        rowLoop: for row in current.rows {
            let change: String
            if let old = previousRows[row.number] {
                guard old != row.text else { continue }
                change = replacement(from: old, to: row.text)
            } else if row.number >= previous.range.upperBound {
                change = row.text
            } else {
                continue
            }
            guard !change.isEmpty else { continue }
            if let lastRow, lastRow != row.number, !row.isWrapped {
                guard remaining > 0 else {
                    omitted = true
                    break
                }
                result.append("\n")
                remaining -= 1
            }
            for character in change {
                let length = String(character).utf16.count
                guard length <= remaining else {
                    omitted = true
                    break rowLoop
                }
                result.append(character)
                remaining -= length
            }
            lastRow = row.number
        }
        if result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return omitted ? omissionMessage : nil
        }
        return omitted ? result + "\n" + omissionMessage : result
    }

    private static func replacement(from old: String, to new: String) -> String {
        let oldCharacters = Array(old)
        let newCharacters = Array(new)
        var start = 0
        while start < oldCharacters.count, start < newCharacters.count,
            oldCharacters[start] == newCharacters[start]
        {
            start += 1
        }
        var oldEnd = oldCharacters.count
        var newEnd = newCharacters.count
        while oldEnd > start, newEnd > start,
            oldCharacters[oldEnd - 1] == newCharacters[newEnd - 1]
        {
            oldEnd -= 1
            newEnd -= 1
        }
        return String(newCharacters[start..<newEnd])
    }
}

private final class OutputSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var valid = true
    private var pending = false
    private var dirty = false
    private let handler: @MainActor @Sendable () -> Void

    init(handler: @escaping @MainActor @Sendable () -> Void) {
        self.handler = handler
    }

    func signal() {
        lock.lock()
        guard valid else {
            lock.unlock()
            return
        }
        if pending {
            dirty = true
            lock.unlock()
            return
        }
        pending = true
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isValid() else { return }
            self.handler()
        }
    }

    func finishCapture() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard valid else { return false }
        if dirty {
            dirty = false
            return true
        }
        pending = false
        return false
    }

    func invalidate() {
        lock.lock()
        valid = false
        pending = false
        dirty = false
        lock.unlock()
    }

    private func isValid() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return valid
    }
}

@MainActor
final class FocusedOutputAnnouncements {
    static let preferenceKey = "announceFocusedOutput"
    private static let logger = Logger(
        subsystem: "ai.ottno.terminal", category: "FocusedOutputAnnouncements")
    private let defaults: UserDefaults
    private let delay: Duration
    private let announce: (TerminalPaneView, String) -> Void
    var isCurrentPane: (TerminalPaneView) -> Bool = { _ in false }
    private weak var pane: TerminalPaneView?
    private var previous: TerminalOutputFrame?
    private var signal: OutputSignal?
    private var captureTask: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        delay: Duration = .milliseconds(750),
        announce: @escaping (TerminalPaneView, String) -> Void = { pane, message in
            NSAccessibility.post(
                element: pane,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: message,
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ])
        }
    ) {
        self.defaults = defaults
        self.delay = delay
        self.announce = announce
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Self.preferenceKey) }
        set {
            defaults.set(newValue, forKey: Self.preferenceKey)
            if !newValue { shutdown() }
        }
    }

    func update(pane: TerminalPaneView?) {
        guard isEnabled, let pane, isCurrentPane(pane) else {
            shutdown()
            return
        }
        guard self.pane !== pane else { return }
        shutdown()
        guard
            let snapshot = pane.session.terminalView.terminalContentSnapshot(
                region: .history(maximumScrollbackRows: 100))
        else {
            Self.logger.error("Could not capture the focused terminal output.")
            return
        }
        previous = TerminalOutputFrame(snapshot)
        self.pane = pane
        let signal = OutputSignal { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.scheduleCapture(for: pane)
        }
        self.signal = signal
        pane.session.setOutputHandler { [weak signal] in
            signal?.signal()
        }
        // Cover output parsed between the baseline snapshot and handler registration.
        signal.signal()
    }

    func shutdown() {
        signal?.invalidate()
        pane?.session.setOutputHandler(nil)
        captureTask?.cancel()
        captureTask = nil
        signal = nil
        previous = nil
        pane = nil
    }

    private func scheduleCapture(for pane: TerminalPaneView) {
        guard isEnabled, self.pane === pane, isCurrentPane(pane) else {
            shutdown()
            return
        }
        guard captureTask == nil else { return }
        let delay = delay
        captureTask = Task { @MainActor [weak self, weak pane] in
            do {
                try await Task.sleep(for: delay)
            } catch is CancellationError {
                return
            } catch {
                Self.logger.error("Could not schedule a terminal output announcement.")
                self?.shutdown()
                return
            }
            guard !Task.isCancelled else { return }
            guard let self, let pane else {
                self?.shutdown()
                return
            }
            self.captureTask = nil
            self.capture(for: pane)
        }
    }

    private func capture(for pane: TerminalPaneView) {
        guard isEnabled, self.pane === pane, isCurrentPane(pane),
            let previous, let signal
        else {
            shutdown()
            return
        }
        guard
            let snapshot = pane.session.terminalView.terminalContentSnapshot(
                region: .history(maximumScrollbackRows: 100))
        else {
            Self.logger.error("Could not capture new terminal output.")
            shutdown()
            return
        }
        let current = TerminalOutputFrame(snapshot)
        self.previous = current
        if let message = TerminalOutputDifference.message(from: previous, to: current) {
            announce(pane, message)
        }
        guard self.signal === signal else { return }
        if signal.finishCapture() {
            scheduleCapture(for: pane)
        }
    }
}
