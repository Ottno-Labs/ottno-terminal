import AppKit
import OSLog
import SwiftTerm

@MainActor
final class GuardedTerminalView: LocalProcessTerminalView {
    private static let logger = Logger(subsystem: "ai.ottno.terminal", category: "Appearance")
    private static let fileDropLogger = Logger(subsystem: "ai.ottno.terminal", category: "FileDrop")
    var clipboardReader: () -> String? = {
        NSPasteboard.general.string(forType: .string)
    }
    var pasteTextHandler: ((String) -> Void)?
    var confirmationHandler: ((NSWindow, @escaping (Bool) -> Void) -> Void)?
    private var isConfirmingPaste = false
    private var systemForeground: NSColor?
    private var systemBackground: NSColor?
    private var profileForeground: NSColor?
    private var profileBackground: NSColor?
    private var defaultSelectionBackground: NSColor?
    private var defaultSelectionForeground: NSColor?
    private var windowBackgroundOpacity: CGFloat = 1
    private var colorResetObservation: TerminalOscObservation?
    private(set) var emulationSettings: TerminalEmulationSettings

    init(
        frame: NSRect,
        emulationSettings: TerminalEmulationSettings = TerminalEmulationSettings()
    ) {
        self.emulationSettings = emulationSettings
        super.init(frame: frame, font: nil, options: emulationSettings.terminalOptions)
        registerForDraggedTypes([.fileURL])
        defaultSelectionBackground = selectedTextBackgroundColor
        defaultSelectionForeground = selectedTextForegroundColor
        applyLiveEmulationSettings(emulationSettings)
        applySystemColors(initial: true)
        observeColorResets()
    }

    override convenience init(frame: NSRect) {
        self.init(frame: frame, emulationSettings: TerminalEmulationSettings())
    }

    required init?(coder: NSCoder) {
        emulationSettings = TerminalEmulationSettings()
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
        defaultSelectionBackground = selectedTextBackgroundColor
        defaultSelectionForeground = selectedTextForegroundColor
        applyLiveEmulationSettings(emulationSettings)
        applySystemColors(initial: true)
        observeColorResets()
    }

    func applyLiveEmulationSettings(_ settings: TerminalEmulationSettings) {
        let cursorChanged = emulationSettings.cursorStyle != settings.cursorStyle
        emulationSettings = settings
        optionAsMetaKey = settings.optionKey.optionAsMetaKey
        optionAsMetaKeyForFunctionalKeys = settings.optionKey.optionAsMetaKeyForFunctionalKeys
        bellStyle = settings.bellMode.bellStyle
        if cursorChanged {
            setCursorStyle(settings.cursorStyle)
        }
    }

    private var accessibleText: AccessibleTerminalText? {
        terminalContentSnapshot(region: .viewport).map(AccessibleTerminalText.init)
    }

    private var accessibleCaret: (text: AccessibleTerminalText, offset: Int)? {
        guard !selectionActive, let text = accessibleText, !selectionActive,
            let insertionPoint = text.insertionPoint
        else { return nil }
        return (text, insertionPoint)
    }

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }

    override func accessibilityValue() -> Any? { accessibleText?.value }

    override func accessibilityNumberOfCharacters() -> Int {
        accessibleText?.value.utf16.count ?? NSNotFound
    }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        guard let value = accessibleText?.value else {
            return NSRange(location: NSNotFound, length: 0)
        }
        return NSRange(location: 0, length: value.utf16.count)
    }

    override func accessibilitySelectedText() -> String? { getSelection() }

    override func accessibilitySelectedTextRange() -> NSRange {
        guard let caret = accessibleCaret else {
            return NSRange(location: NSNotFound, length: 0)
        }
        return NSRange(location: caret.offset, length: 0)
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        guard let caret = accessibleCaret else { return NSNotFound }
        return caret.text.line(for: caret.offset) ?? NSNotFound
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(NSAccessibilityProtocol.setAccessibilityValue(_:))
            || selector == #selector(NSAccessibilityProtocol.setAccessibilitySelectedText(_:))
            || selector == #selector(NSAccessibilityProtocol.setAccessibilitySelectedTextRange(_:))
            || selector == #selector(NSAccessibilityProtocol.setAccessibilitySelectedTextRanges(_:))
            || selector == #selector(
                NSAccessibilityProtocol.setAccessibilityVisibleCharacterRange(_:))
            || selector
                == #selector(NSAccessibilityProtocol.setAccessibilityInsertionPointLineNumber(_:))
            || selector == #selector(NSAccessibilityProtocol.setAccessibilityNumberOfCharacters(_:))
        {
            return false
        }
        return super.isAccessibilitySelectorAllowed(selector)
    }

    override func accessibilityString(for range: NSRange) -> String? {
        guard let value = accessibleText?.value as NSString?,
            range.location >= 0, range.length >= 0,
            range.location <= value.length, range.length <= value.length - range.location
        else { return nil }
        return value.substring(with: range)
    }

    override func accessibilityRange(for index: Int) -> NSRange {
        guard let value = accessibleText?.value as NSString?,
            index >= 0, index < value.length
        else { return NSRange(location: NSNotFound, length: 0) }
        return value.rangeOfComposedCharacterSequence(at: index)
    }

    override func accessibilityLine(for index: Int) -> Int {
        accessibleText?.line(for: index) ?? NSNotFound
    }

    override func accessibilityRange(forLine line: Int) -> NSRange {
        accessibleText?.range(forLine: line) ?? NSRange(location: NSNotFound, length: 0)
    }

    override func viewDidChangeEffectiveAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if systemForeground != nil {
                applySystemColors(initial: false)
            }
            super.viewDidChangeEffectiveAppearance()
        }
    }

    func setWindowBackgroundOpacity(_ opacity: CGFloat) {
        guard opacity.isFinite, (0...1).contains(opacity) else {
            Self.logger.error("Cannot set an invalid terminal background opacity.")
            return
        }
        let wasSystemBackground =
            systemBackground.map {
                Self.sameRGB(nativeBackgroundColor, $0)
            } ?? false
        windowBackgroundOpacity = opacity
        nativeBackgroundColor = nativeBackgroundColor.withAlphaComponent(opacity)
        if wasSystemBackground {
            systemBackground = nativeBackgroundColor
        }
    }

    func setProfileColors(foreground: NSColor?, background: NSColor?, selection: NSColor?) {
        profileForeground = foreground
        profileBackground = background
        applySystemColors(initial: true)
        if let selection {
            selectedTextBackgroundColor = selection
            selectedTextForegroundColor = foreground ?? .textColor
        } else if let defaultSelectionBackground, let defaultSelectionForeground {
            selectedTextBackgroundColor = defaultSelectionBackground
            selectedTextForegroundColor = defaultSelectionForeground
        }
    }

    private func applySystemColors(initial: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if initial || systemForeground.map({ Self.sameRGB(nativeForegroundColor, $0) }) == true
            {
                let foreground =
                    profileForeground
                    ?? NSColor.textColor.usingColorSpace(.sRGB) ?? NSColor.textColor
                nativeForegroundColor = foreground
                systemForeground = foreground
            }
            if initial || systemBackground.map({ Self.sameRGB(nativeBackgroundColor, $0) }) == true
            {
                let background =
                    (profileBackground ?? NSColor.textBackgroundColor.usingColorSpace(.sRGB)
                    ?? NSColor.textBackgroundColor).withAlphaComponent(windowBackgroundOpacity)
                nativeBackgroundColor = background
                systemBackground = background
            }
        }
    }

    private func observeColorResets() {
        let refresh: @MainActor @Sendable () -> Void = { [weak self] in
            guard let self, self.terminalInputStateSnapshot() != nil else { return }
            // Wait for the parser's color callbacks to be enqueued before refreshing the theme.
            DispatchQueue.main.async { [weak self] in
                self?.applySystemColors(initial: false)
            }
        }
        colorResetObservation = observeOscEvents(codes: [110, 111]) { _ in
            Task { @MainActor in refresh() }
        }
    }

    private static func sameRGB(_ first: NSColor, _ second: NSColor) -> Bool {
        guard let first = first.usingColorSpace(.sRGB),
            let second = second.usingColorSpace(.sRGB)
        else {
            return false
        }
        let tolerance: CGFloat = 2 / 65535
        return abs(first.redComponent - second.redComponent) <= tolerance
            && abs(first.greenComponent - second.greenComponent) <= tolerance
            && abs(first.blueComponent - second.blueComponent) <= tolerance
    }

    nonisolated override func send(source: Terminal, data: ArraySlice<UInt8>) {
        // SwiftTerm emits empty OSC L/l replies for title queries; suppress those replies entirely.
        let bytes = Array(data)
        if bytes == [0x1b, 0x5d, 0x4c, 0x1b, 0x5c]
            || bytes == [0x1b, 0x5d, 0x6c, 0x1b, 0x5c]
            || bytes == [0x9d, 0x4c, 0x9c]
            || bytes == [0x9d, 0x6c, 0x9c]
        {
            return
        }
        super.send(source: source, data: data)
    }

    override func paste(_ sender: Any) {
        guard !isConfirmingPaste else {
            NSSound.beep()
            return
        }
        guard let text = clipboardReader() else {
            NSSound.beep()
            return
        }
        requestPaste(text)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedFileText(sender) == nil ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        droppedFileText(sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let text = droppedFileText(sender),
            let window, window.makeFirstResponder(self)
        else {
            Self.fileDropLogger.error("Could not paste the dropped files into this pane.")
            return false
        }
        requestPaste(text)
        return true
    }

    private func droppedFileText(_ sender: NSDraggingInfo) -> String? {
        guard !isConfirmingPaste, let window, sender.draggingDestinationWindow === window,
            window.attachedSheet == nil, sender.draggingSourceOperationMask.contains(.copy),
            let items = sender.draggingPasteboard.pasteboardItems, !items.isEmpty
        else {
            return nil
        }
        var paths: [String] = []
        for item in items {
            guard let value = item.string(forType: .fileURL),
                let url = URL(string: value), let path = LocalFileURL.path(url)
            else {
                return nil
            }
            paths.append("'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'")
        }
        return paths.joined(separator: " ")
    }

    private func requestPaste(_ text: String) {
        guard text.contains(where: \.isNewline) else {
            sendPaste(text)
            return
        }
        guard let window, window.attachedSheet == nil else {
            NSSound.beep()
            return
        }
        isConfirmingPaste = true
        let finish: (Bool) -> Void = { [weak self, weak window] confirmed in
            guard let self, self.isConfirmingPaste else {
                return
            }
            self.isConfirmingPaste = false
            guard confirmed, let window, self.window === window else {
                return
            }
            self.sendPaste(text)
        }
        if let confirmationHandler {
            confirmationHandler(window, finish)
        } else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Paste multiple lines?"
            alert.informativeText = "Pasting multiple lines may run commands."
            alert.addButton(withTitle: "Paste")
            let cancel = alert.addButton(withTitle: "Cancel")
            cancel.keyEquivalent = "\u{1b}"
            alert.beginSheetModal(for: window) { response in
                finish(response == .alertFirstButtonReturn)
            }
        }
    }

    private func sendPaste(_ text: String) {
        unmarkText()
        if let pasteTextHandler {
            pasteTextHandler(text)
        } else {
            pasteText(text)
        }
    }
}
