import AppKit
import Darwin
import Testing
import ThemeKit
import TileLayout
import Workspace

@testable import OttnoTerminal
@testable import TerminalKit

@MainActor
@Test func focusRingFollowsHeaderAndNavigatorSelectionWithoutMovingTerminalContent() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    defer {
        controller.grid.terminateSessions()
        controller.window?.close()
    }
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    controller.grid.layoutSubtreeIfNeeded()
    let viewports = panes.map { $0.session.terminalView.frame }
    for (index, selected) in panes.enumerated() {
        if index == 0 {
            selected.header.onFocus?()
        } else {
            controller.navigator.focus(selected.pane.id)
        }
        controller.grid.layoutSubtreeIfNeeded()
        #expect(controller.navigator.entries.filter(\.isFocused).map(\.id) == [selected.pane.id])
        for pane in panes {
            let focused = pane === selected
            #expect(pane.layer?.borderWidth == (focused ? 3 : 1))
            let rule = try #require(pane.header.subviews.compactMap { $0 as? NSBox }.first)
            #expect(rule.frame.height == (focused ? 2 : 1))
        }
        #expect(panes.map { $0.session.terminalView.frame } == viewports)
    }
}

@MainActor
@Test func onlyMultiPaneWindowsReserveSpaceForPaneHeaders() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    defer {
        controller.grid.terminateSessions()
        controller.window?.close()
    }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.layoutSubtreeIfNeeded()
    #expect(pane.header.isHidden)
    #expect(pane.session.terminalView.frame == pane.bounds)
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    #expect(!pane.header.isHidden)
    #expect(pane.session.terminalView.frame.maxY == pane.header.frame.minY)
    controller.grid.closeFocusedPane()
    controller.grid.layoutSubtreeIfNeeded()
    #expect(pane.header.isHidden)
    #expect(pane.session.terminalView.frame == pane.bounds)
}

@MainActor
final class TestDraggingInfo: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingSource: Any?
    var draggingLocation: NSPoint
    var draggingSourceOperationMask: NSDragOperation = .move
    var draggedImageLocation: NSPoint = .zero
    nonisolated var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard(
        name: NSPasteboard.Name("ai.ottno.test.drag.\(UUID().uuidString)"))
    let draggingSequenceNumber = 1
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(window: NSWindow?, source: Any? = nil, location: NSPoint = .zero) {
        draggingDestinationWindow = window
        draggingSource = source
        draggingLocation = location
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}

    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions,
        for view: NSView?,
        classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}

    func resetSpringLoading() {}
}

@MainActor
@Test func terminalWindowReportsSubmittedKeyboardInput() throws {
    _ = NSApplication.shared
    let window = TerminalWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let input = NSTextView(frame: window.contentView?.bounds ?? .zero)
    window.contentView = input
    defer { window.close() }
    try #require(window.makeFirstResponder(input))
    var submitted: [NSResponder] = []
    window.onTerminalInputSubmitted = { responder in
        if let responder { submitted.append(responder) }
    }
    let letter = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
    window.sendEvent(letter)
    #expect(submitted.isEmpty)
    let event = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\r",
            charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    window.sendEvent(event)
    #expect(submitted.count == 1 && submitted.first === input)
}

@MainActor
@Test func fileDropFocusesAndPastesIntoItsTargetPane() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    let view = try #require(panes[0].session.terminalView as? GuardedTerminalView)
    let drag = TestDraggingInfo(window: window)
    drag.draggingSourceOperationMask = .copy
    defer {
        drag.draggingPasteboard.releaseGlobally()
        controller.grid.terminateSessions()
        window.close()
    }
    var pasted: String?
    view.pasteTextHandler = { pasted = $0 }
    #expect(window.firstResponder === panes[1].session.terminalView)
    #expect(drag.draggingPasteboard.writeObjects([URL(fileURLWithPath: "/tmp/target") as NSURL]))
    #expect(panes[0].draggingEntered(drag) == .copy)
    #expect(panes[0].prepareForDragOperation(drag))
    #expect(panes[0].performDragOperation(drag))
    #expect(window.firstResponder === view)
    #expect(panes[0].accessibilityLabel() == "Pane 1, focused")
    #expect(pasted == "'/tmp/target'")
}

@MainActor
@Test func clipboardWritePermissionIsPerWindowAndRequiresConfirmation() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let otherController = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let otherWindow = try #require(otherController.window)
    let first = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let other = try #require(
        otherController.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    var windowClosed = false
    var otherWindowClosed = false
    defer {
        controller.grid.terminateSessions()
        otherController.grid.terminateSessions()
        if !windowClosed { window.close() }
        if !otherWindowClosed { otherWindow.close() }
    }
    var pending: ((Bool) -> Void)?
    controller.clipboardConfirmationHandler = { pending = $0 }
    #expect(!first.session.allowsTerminalClipboardWrites)
    controller.toggleTerminalClipboardWrites()
    #expect(controller.hasPendingClipboardConfirmation)
    #expect(!first.session.allowsTerminalClipboardWrites)
    pending?(false)
    #expect(!controller.hasPendingClipboardConfirmation)
    #expect(!first.session.allowsTerminalClipboardWrites)

    pending = nil
    controller.toggleTerminalClipboardWrites()
    try #require(pending != nil)
    let appDelegate = AppDelegate.forTesting()
    appDelegate.windows = [controller]
    #expect(appDelegate.applicationShouldTerminate(NSApp) == .terminateCancel)
    pending?(true)
    #expect(first.session.allowsTerminalClipboardWrites)
    #expect(!other.session.allowsTerminalClipboardWrites)
    controller.grid.addPane()
    let second = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.last)
    #expect(second.session.allowsTerminalClipboardWrites)
    controller.toggleTerminalClipboardWrites()
    #expect(!first.session.allowsTerminalClipboardWrites)
    #expect(!second.session.allowsTerminalClipboardWrites)

    pending = nil
    controller.toggleTerminalClipboardWrites()
    try #require(pending != nil)
    window.close()
    windowClosed = true
    pending?(true)
    #expect(!controller.grid.allowsTerminalClipboardWrites)

    otherController.grid.allowsTerminalClipboardWrites = true
    #expect(other.session.allowsTerminalClipboardWrites)
    otherWindow.close()
    otherWindowClosed = true
    #expect(!other.session.allowsTerminalClipboardWrites)
}

@MainActor
@Test func fontChangesReachExistingNewAndReopenedPanes() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    controller.grid.layoutSubtreeIfNeeded()
    let first = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let originalColumns = try #require(
        first.session.terminalView.terminalInputStateSnapshot()?.dimensions.cols)
    let larger = NSFont.monospacedSystemFont(ofSize: 18, weight: .regular)
    #expect(controller.grid.setTerminalFont(larger))
    controller.grid.layoutSubtreeIfNeeded()
    #expect(first.session.terminalView.font == larger)
    let resizedColumns = try #require(
        first.session.terminalView.terminalInputStateSnapshot()?.dimensions.cols)
    #expect(resizedColumns < originalColumns)

    #expect(!controller.grid.setTerminalFont(.systemFont(ofSize: 18)))
    #expect(!controller.grid.setTerminalFont(.monospacedSystemFont(ofSize: 9, weight: .regular)))
    #expect(controller.grid.terminalFont == larger)
    #expect(first.session.terminalView.font == larger)

    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    #expect(panes.allSatisfy { $0.session.terminalView.font == larger })
    controller.grid.closeFocusedPane()
    controller.grid.reopenLastClosedPane()
    let reopened = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(reopened.count == 2)
    #expect(reopened.allSatisfy { $0.session.terminalView.font == larger })
}

@MainActor
@Test func translucencyIsOptInAndRespectsReducedTransparency() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    var reduceTransparency = false
    controller.reduceTransparency = { reduceTransparency }
    let first = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    #expect(!controller.usesTranslucentBackground)
    #expect(first.session.terminalView.backgroundOpacity == 1)

    controller.toggleTranslucentBackground()
    #expect(controller.usesTranslucentBackground)
    #expect(!window.isOpaque)
    #expect(window.backgroundColor?.alphaComponent == 0)
    #expect(first.session.terminalView.backgroundOpacity == 0.9)
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    #expect(panes.allSatisfy { $0.session.terminalView.backgroundOpacity == 0.9 })

    reduceTransparency = true
    controller.accessibilityDisplayOptionsChanged()
    #expect(controller.usesTranslucentBackground)
    #expect(window.isOpaque)
    #expect(panes.allSatisfy { $0.session.terminalView.backgroundOpacity == 1 })
    reduceTransparency = false
    controller.accessibilityDisplayOptionsChanged()
    #expect(!window.isOpaque)
    #expect(panes.allSatisfy { $0.session.terminalView.backgroundOpacity == 0.9 })
    controller.toggleTranslucentBackground()
    #expect(window.isOpaque)
    #expect(panes.allSatisfy { $0.session.terminalView.backgroundOpacity == 1 })
}

@MainActor
@Test func paneHeaderColorsFollowTheWindowAppearance() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.terminateSessions()
    try await Task.sleep(for: .milliseconds(50))
    window.appearance = NSAppearance(named: .aqua)
    pane.viewDidChangeEffectiveAppearance()
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let light = try #require(pane.header.layer?.backgroundColor)
    let lightTerminal = try #require(pane.session.terminalView.layer?.backgroundColor)
    let lightText = try #require(
        pane.session.terminalView.nativeForegroundColor.usingColorSpace(.sRGB))
    window.appearance = NSAppearance(named: .darkAqua)
    pane.viewDidChangeEffectiveAppearance()
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let dark = try #require(pane.header.layer?.backgroundColor)
    let darkTerminal = try #require(pane.session.terminalView.layer?.backgroundColor)
    let darkText = try #require(
        pane.session.terminalView.nativeForegroundColor.usingColorSpace(.sRGB))
    #expect(light != dark)
    #expect(lightTerminal != darkTerminal)
    #expect(lightText != darkText)

    controller.reduceTransparency = { false }
    controller.toggleTranslucentBackground()
    try await Task.sleep(for: .milliseconds(50))
    window.appearance = NSAppearance(named: .aqua)
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let translucentLight = try #require(pane.session.terminalView.layer?.backgroundColor)
    window.appearance = NSAppearance(named: .darkAqua)
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let translucentDark = try #require(pane.session.terminalView.layer?.backgroundColor)
    #expect(translucentLight != translucentDark)
    #expect(translucentLight.alpha == 0.9)
    #expect(translucentDark.alpha == 0.9)
    controller.toggleTranslucentBackground()
    try await Task.sleep(for: .milliseconds(50))
    window.appearance = NSAppearance(named: .aqua)
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let opaqueLight = try #require(pane.session.terminalView.layer?.backgroundColor)
    window.appearance = NSAppearance(named: .darkAqua)
    pane.session.terminalView.viewDidChangeEffectiveAppearance()
    let opaqueDark = try #require(pane.session.terminalView.layer?.backgroundColor)
    #expect(opaqueLight != opaqueDark)
    #expect(opaqueLight.alpha == 1)
    #expect(opaqueDark.alpha == 1)
}

@MainActor
@Test func windowChromeMatchesTheProfileBackground() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    try controller.applyTheme(
        TerminalTheme(background: ThemeColor(red: 0.12, green: 0.12, blue: 0.14)))
    #expect(window.appearance?.name == .darkAqua)
    try controller.applyTheme(
        TerminalTheme(background: ThemeColor(red: 0.98, green: 0.97, blue: 0.94)))
    #expect(window.appearance?.name == .aqua)
    try controller.applyTheme(TerminalTheme())
    #expect(window.appearance == nil)
}

@MainActor
@Test func defaultPaneTextHasReadableContrastInBothAppearances() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let labels = pane.header.subviews.compactMap { $0 as? NSTextField }
    try #require(labels.count == 1)

    func contrast(_ foreground: NSColor, _ background: NSColor) -> Double {
        let alpha = foreground.alphaComponent
        let text = [
            foreground.redComponent * alpha + background.redComponent * (1 - alpha),
            foreground.greenComponent * alpha + background.greenComponent * (1 - alpha),
            foreground.blueComponent * alpha + background.blueComponent * (1 - alpha),
        ]
        let surface = [
            background.redComponent, background.greenComponent, background.blueComponent,
        ]
        func luminance(_ components: [CGFloat]) -> Double {
            let linear = components.map { component in
                let value = Double(component)
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        let first = luminance(text)
        let second = luminance(surface)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    for appearanceName in [
        NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
        .accessibilityHighContrastDarkAqua,
    ] {
        window.appearance = NSAppearance(named: appearanceName)
        pane.viewDidChangeEffectiveAppearance()
        pane.session.terminalView.viewDidChangeEffectiveAppearance()
        let headerColor = try #require(pane.header.layer?.backgroundColor)
        let headerBackground = try #require(NSColor(cgColor: headerColor)?.usingColorSpace(.sRGB))
        #expect(headerBackground.alphaComponent == 1)
        for focused in [false, true] {
            pane.setFocused(focused)
            for label in labels {
                var foreground: NSColor?
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    foreground = label.textColor?.usingColorSpace(.sRGB)
                }
                let fill = label.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }
                let rgbFill = fill?.usingColorSpace(.sRGB)
                let surface = rgbFill.flatMap {
                    headerBackground.blended(
                        withFraction: $0.alphaComponent,
                        of: $0.withAlphaComponent(1))
                }
                #expect(contrast(try #require(foreground), surface ?? headerBackground) >= 4.5)
            }
        }

        let terminal = pane.session.terminalView
        let terminalForeground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
        let terminalBackground = try #require(terminal.nativeBackgroundColor.usingColorSpace(.sRGB))
        #expect(terminalBackground.alphaComponent == 1)
        #expect(contrast(terminalForeground, terminalBackground) >= 4.5)
    }
}

@MainActor
@Test func terminalColorOverridesSurviveAppearanceAndOpacityChanges() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let terminal = pane.session.terminalView
    controller.grid.terminateSessions()
    window.appearance = NSAppearance(named: .aqua)
    terminal.viewDidChangeEffectiveAppearance()
    try await Task.sleep(for: .milliseconds(50))
    terminal.feed(text: "\u{1b}]10;#112233\u{7}\u{1b}]11;#445566\u{7}")
    try await Task.sleep(for: .milliseconds(50))
    let foreground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
    let background = try #require(terminal.nativeBackgroundColor.usingColorSpace(.sRGB))
    #expect(abs(foreground.redComponent - 17.0 / 255) < 0.001)
    #expect(abs(background.redComponent - 68.0 / 255) < 0.001)

    window.appearance = NSAppearance(named: .darkAqua)
    terminal.viewDidChangeEffectiveAppearance()
    controller.reduceTransparency = { false }
    controller.toggleTranslucentBackground()
    try await Task.sleep(for: .milliseconds(50))
    let changedForeground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
    let changedBackground = try #require(terminal.nativeBackgroundColor.usingColorSpace(.sRGB))
    #expect(abs(changedForeground.redComponent - foreground.redComponent) < 0.001)
    #expect(abs(changedBackground.redComponent - background.redComponent) < 0.001)
    #expect(changedBackground.alphaComponent == 0.9)

    var darkForeground: NSColor?
    var darkBackground: NSColor?
    try #require(window.appearance).performAsCurrentDrawingAppearance {
        darkForeground = NSColor.textColor.usingColorSpace(.sRGB)
        darkBackground = NSColor.textBackgroundColor.usingColorSpace(.sRGB)
    }
    let expectedForeground = try #require(darkForeground).redComponent
    let expectedBackground = try #require(darkBackground).redComponent
    terminal.feed(text: "\u{1b}]110\u{7}\u{1b}]111\u{7}")
    // Both the parser and the theme restoration enqueue main-thread color updates.
    for _ in 0..<200 {
        let foreground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
        let background = try #require(terminal.nativeBackgroundColor.usingColorSpace(.sRGB))
        if abs(foreground.redComponent - expectedForeground) < 0.001,
            abs(background.redComponent - expectedBackground) < 0.001
        {
            #expect(foreground.redComponent > background.redComponent)
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("The terminal did not restore its dark appearance after both OSC color resets.")
}

@MainActor
@Test func swappingPanesPreservesSessionsNumbersAndKeyboardFocus() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    let first = panes[0]
    let second = panes[1]
    let firstFrame = first.frame
    let secondFrame = second.frame
    let firstSession = first.session
    let secondSession = second.session
    defer {
        controller.grid.terminateSessions()
        window.close()
    }

    let direction: PaneFocusDirection
    let reverse: PaneFocusDirection
    if abs(firstFrame.midX - secondFrame.midX) > abs(firstFrame.midY - secondFrame.midY) {
        direction = firstFrame.midX < secondFrame.midX ? .left : .right
        reverse = direction == .left ? .right : .left
    } else {
        direction = firstFrame.midY > secondFrame.midY ? .up : .down
        reverse = direction == .up ? .down : .up
    }
    try #require(controller.grid.canSwapPane(in: direction))
    controller.grid.toggleZoom()
    controller.grid.swapFocusedPane(in: direction)
    #expect(first.frame == secondFrame)
    #expect(second.frame == firstFrame)
    #expect(!first.isHidden && !second.isHidden)
    #expect(first.session === firstSession && second.session === secondSession)
    #expect(first.pane.number == 1 && second.pane.number == 2)
    #expect(window.firstResponder === second.session.terminalView)
    #expect(second.accessibilityLabel() == "Pane 2, focused")

    controller.grid.swapFocusedPane(in: reverse)
    #expect(first.frame == firstFrame && second.frame == secondFrame)
    #expect(!controller.grid.swapPanes(first.pane.id, first.pane.id))
}

@MainActor
@Test func accessibilityTraversalTracksTheVisibleGridAfterSwapAndZoom() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.resizeWindow(toGridSize: NSSize(width: 700, height: 700))
    controller.grid.layoutSubtreeIfNeeded()
    for _ in 0..<3 { controller.grid.addPane() }
    controller.grid.layoutSubtreeIfNeeded()

    let grid = controller.grid
    let rows = grid.snapshot().layout.rows
    try #require(rows.count == 2 && rows.allSatisfy { $0.count == 2 })
    let panes = grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 4)
    let first = try #require(panes.first { $0.pane.id == rows[0][0] })
    let last = try #require(panes.first { $0.pane.id == rows[1][1] })
    #expect(grid.isAccessibilityElement())
    #expect(grid.accessibilityRole() == .group)
    #expect(first.isAccessibilityElement())
    #expect(first.accessibilityRole() == .group)
    #expect(first.header.isAccessibilityElement())
    #expect(first.header.accessibilityRole() == .group)
    #expect(first.header.accessibilityLabel() == "Pane \(first.pane.number) header")
    let paneChildren = try #require(first.accessibilityChildren())
    #expect(paneChildren.contains { $0 as? PaneHeaderView === first.header })
    #expect(paneChildren.contains { $0 as? NSView === first.session.terminalView })
    #expect(first.session.terminalView.accessibilityRole() == .textArea)
    #expect(
        first.session.terminalView.accessibilityLabel() == "Terminal pane \(first.pane.number)")
    let headerChildren = try #require(first.header.accessibilityChildren())
    let closeCell = try #require(headerChildren.compactMap { $0 as? NSButtonCell }.first)
    #expect(closeCell.accessibilityLabel() == "Close pane \(first.pane.number)")
    let textLabels = headerChildren.compactMap { ($0 as? NSTextFieldCell)?.accessibilityLabel() }
    #expect(textLabels.contains("Pane title"))

    func order() throws -> [PaneID] {
        try #require(grid.accessibilityChildren())
            .compactMap { ($0 as? TerminalPaneView)?.pane.id }
    }
    let original = try order()
    #expect(original == rows.flatMap { $0 })
    let children = try #require(grid.accessibilityChildren())
    #expect(children.count == 7)
    #expect(children[0] as? TerminalPaneView === first)
    #expect((children[1] as? TileDividerView)?.divider == .column(row: 0, after: 0))
    #expect((children[3] as? TileDividerView)?.divider == .row(after: 0))
    #expect((children[5] as? TileDividerView)?.divider == .column(row: 1, after: 0))

    #expect(grid.swapPanes(first.pane.id, last.pane.id))
    let swapped = try order()
    #expect(swapped == [last.pane.id, rows[0][1], rows[1][0], first.pane.id])
    grid.toggleZoom()
    let zoomedChildren = try #require(grid.accessibilityChildren())
    #expect(zoomedChildren.count == 1)
    #expect(zoomedChildren.first as? TerminalPaneView === first)
    grid.toggleZoom()
    #expect(try order() == swapped)
    let closeButton = try #require(first.header.subviews.compactMap { $0 as? NSButton }.first)
    closeButton.performClick(nil)
    #expect(try !order().contains(first.pane.id))
    #expect(try order().count == 3)
}

@MainActor
@Test func dividerInteractionsPreserveSessionsFocusAndSupportAccessibleActions() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.resizeWindow(toGridSize: NSSize(width: 700, height: 700))
    controller.grid.layoutSubtreeIfNeeded()
    controller.grid.addPane()
    controller.grid.addPane()
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    let dividers = controller.grid.subviews.compactMap { $0 as? TileDividerView }
    try #require(panes.count == 4)
    let column = try #require(
        dividers.first { if case .column = $0.divider { true } else { false } })
    let row = try #require(dividers.first { if case .row = $0.divider { true } else { false } })
    let adjacent = panes.filter {
        abs($0.frame.midY - column.frame.midY) < 1
    }.sorted { $0.frame.minX < $1.frame.minX }
    try #require(adjacent.count == 2)
    let originalLeft = adjacent[0].frame
    let originalRight = adjacent[1].frame
    let focused = try #require(window.firstResponder as? NSView)

    func mouseEvent(_ type: NSEvent.EventType, point: NSPoint, clicks: Int = 1) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: controller.grid.convert(point, to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: clicks, pressure: 1))
    }
    let start = NSPoint(x: column.frame.midX, y: column.frame.midY)
    #expect(
        controller.grid.hitTest(controller.grid.convert(start, to: controller.grid.superview))
            === column)
    column.mouseDown(with: try mouseEvent(.leftMouseDown, point: start))
    column.mouseDragged(
        with: try mouseEvent(.leftMouseDragged, point: NSPoint(x: start.x + 20, y: start.y)))
    column.mouseUp(
        with: try mouseEvent(.leftMouseUp, point: NSPoint(x: start.x + 20, y: start.y)))
    #expect(adjacent[0].frame.width > originalLeft.width)
    #expect(adjacent[1].frame.width < originalRight.width)
    #expect(window.firstResponder === focused)
    #expect(controller.grid.subviews.contains { $0 === column })
    #expect(column.accessibilityRole() == .splitter)
    #expect(column.accessibilityOrientation() == .vertical)
    #expect(column.accessibilityLabel()?.contains("pane") == true)

    let movedWidth = adjacent[0].frame.width
    let key = try #require(
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil,
            characters: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            charactersIgnoringModifiers: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            isARepeat: false, keyCode: 123))
    #expect(window.makeFirstResponder(column))
    column.keyDown(with: key)
    #expect(adjacent[0].frame.width < movedWidth)
    let beforeIncrement = adjacent[0].frame.width
    #expect(column.accessibilityPerformIncrement())
    #expect(adjacent[0].frame.width > beforeIncrement)
    let doubleClick = NSPoint(x: column.frame.midX, y: column.frame.midY)
    column.mouseDown(with: try mouseEvent(.leftMouseDown, point: doubleClick, clicks: 2))
    #expect(adjacent[0].frame == originalLeft)
    #expect(adjacent[1].frame == originalRight)

    let boundary = NSPoint(x: column.frame.midX, y: column.frame.midY)
    column.mouseDown(with: try mouseEvent(.leftMouseDown, point: boundary))
    column.mouseDragged(
        with: try mouseEvent(.leftMouseDragged, point: NSPoint(x: boundary.x + 300, y: boundary.y)))
    let clampedWidth = adjacent[0].frame.width
    column.mouseDragged(
        with: try mouseEvent(.leftMouseDragged, point: NSPoint(x: boundary.x + 100, y: boundary.y)))
    #expect(adjacent[0].frame.width == clampedWidth)
    column.mouseDragged(
        with: try mouseEvent(.leftMouseDragged, point: NSPoint(x: boundary.x + 10, y: boundary.y)))
    #expect(adjacent[0].frame.width < clampedWidth)
    column.mouseUp(
        with: try mouseEvent(.leftMouseUp, point: NSPoint(x: boundary.x + 10, y: boundary.y)))
    #expect(column.accessibilityPerformPress())

    let rowFrame = row.frame
    #expect(row.accessibilityOrientation() == .horizontal)
    #expect(row.accessibilityPerformIncrement())
    #expect(row.frame.midY < rowFrame.midY)
    #expect(row.accessibilityPerformPress())
    #expect(row.frame == rowFrame)
    #expect(panes.allSatisfy { $0.superview === controller.grid })

    controller.grid.toggleZoom()
    #expect(dividers.allSatisfy { $0.isHidden })
    #expect(!controller.grid.canBalanceLayout)
    #expect(window.firstResponder === focused)
    controller.grid.toggleZoom()
    #expect(dividers.allSatisfy { !$0.isHidden })
    #expect(controller.grid.canBalanceLayout)
}

@MainActor
@Test func paneDragTargetsOnlyOtherPanesInTheSameVisibleGrid() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let otherController = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let otherWindow = try #require(otherController.window)
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    let other = try #require(
        otherController.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    try #require(panes.count == 2)
    let first = panes[0]
    let second = panes[1]
    defer {
        controller.grid.terminateSessions()
        otherController.grid.terminateSessions()
        window.close()
        otherWindow.close()
    }
    let target = NSPoint(x: second.frame.midX, y: second.frame.midY)
    #expect(controller.grid.dragTarget(for: first.header, at: target) == second.pane.id)
    #expect(
        controller.grid.dragTarget(
            for: first.header, at: NSPoint(x: first.frame.midX, y: first.frame.midY)) == nil)
    #expect(controller.grid.dragTarget(for: other.header, at: target) == nil)
    #expect(controller.grid.dragTarget(for: first.header, at: NSPoint(x: -10, y: -10)) == nil)

    let drag = TestDraggingInfo(
        window: window, source: first.header, location: controller.grid.convert(target, to: nil))
    defer { drag.draggingPasteboard.releaseGlobally() }
    let firstFrame = first.frame
    let secondFrame = second.frame
    #expect(controller.grid.draggingEntered(drag) == .move)
    #expect(second.layer?.borderWidth == 4)
    controller.grid.draggingExited(drag)
    #expect(second.layer?.borderWidth == 3)
    #expect(controller.grid.draggingUpdated(drag) == .move)
    #expect(controller.grid.prepareForDragOperation(drag))
    #expect(controller.grid.performDragOperation(drag))
    #expect(first.frame == secondFrame && second.frame == firstFrame)
    #expect(first.layer?.borderWidth == 3 && second.layer?.borderWidth == 1)

    first.layoutSubtreeIfNeeded()
    let header = first.header
    let labelPoint = NSPoint(x: header.frame.minX + 40, y: header.frame.midY)
    #expect(header.hitTest(labelPoint) === header)
    let close = try #require(header.subviews.compactMap { $0 as? NSButton }.first)
    let closePoint = NSPoint(
        x: header.frame.minX + close.frame.midX, y: header.frame.minY + close.frame.midY)
    #expect(header.hitTest(closePoint) === close)

    controller.grid.toggleZoom()
    #expect(controller.grid.dragTarget(for: first.header, at: target) == nil)
}

@MainActor
@Test func changingTheTerminalResponderLeavesZoom() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }

    controller.grid.toggleZoom()
    #expect(panes[0].isHidden)
    controller.grid.focusResponder(panes[0].session.terminalView)
    #expect(panes.allSatisfy { !$0.isHidden })
    #expect(panes[0].accessibilityLabel() == "Pane 1, focused")
}

@MainActor
@Test func zoomRetainsHiddenOutputAndRestoresTheGrid() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.grid.layoutSubtreeIfNeeded()
    let originalFrames = panes.map(\.frame)
    let hiddenSession = panes[0].session
    hiddenSession.terminate()
    hiddenSession.terminalView.startProcess(
        executable: "/bin/sh",
        args: ["-c", "sleep 0.1; printf 'output while hidden'; sleep 2"]
    )
    try #require(hiddenSession.terminalView.process?.running == true)

    controller.grid.toggleZoom()
    #expect(panes[0].isHidden)
    #expect(!panes[1].isHidden)
    #expect(panes[1].frame == controller.grid.bounds)
    var receivedOutput = false
    for _ in 0..<100 {
        let snapshot = hiddenSession.terminalView.terminalContentSnapshot(region: .viewport)
        if snapshot?.rows.map(\.text).joined().contains("output while hidden") == true {
            receivedOutput = true
            break
        }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(receivedOutput)

    controller.grid.toggleZoom()
    #expect(panes.allSatisfy { !$0.isHidden })
    #expect(panes.map(\.frame) == originalFrames)
    #expect(window.firstResponder === panes[1].session.terminalView)
}

@MainActor
@Test func fullGridRequestsANewWindowInTheFocusedDirectory() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(workingDirectory: "/private/tmp")
    let window = try #require(controller.window)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        pane.session.terminate()
        window.close()
    }
    controller.grid.setFrameSize(NSSize(width: 350, height: 180))
    var overflowDirectory: String?
    controller.grid.onOverflow = {
        overflowDirectory = $0
        return true
    }

    controller.grid.addPane()

    let directory = try #require(overflowDirectory)
    #expect(
        URL(fileURLWithPath: directory).resolvingSymlinksInPath().path
            == URL(fileURLWithPath: "/private/tmp").resolvingSymlinksInPath().path)
    #expect(directory == pane.session.workingDirectory)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)
    #expect(window.firstResponder === pane.session.terminalView)

    let newController = TerminalWindowController.forTesting(workingDirectory: directory)
    let newWindow = try #require(newController.window)
    let newPane = try #require(
        newController.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        newPane.session.terminate()
        newWindow.close()
    }
    #expect(newPane.session.workingDirectory == pane.session.workingDirectory)
    #expect(newWindow.firstResponder === newPane.session.terminalView)
}

@MainActor
@Test func windowResizeHonorsPaneMinimumsAndStillReflows() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.resizeWindow(toGridSize: NSSize(width: 900, height: 400))
    controller.grid.layoutSubtreeIfNeeded()
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    try #require(controller.grid.snapshot().layout.rows.count == 1)

    func expectMinimums() throws {
        controller.grid.layoutSubtreeIfNeeded()
        for pane in panes {
            let dimensions = try #require(
                pane.session.terminalView.terminalInputStateSnapshot()?.dimensions)
            #expect(dimensions.cols >= 40)
            #expect(dimensions.rows >= 8)
        }
    }

    func resizeAsUser(to gridSize: NSSize) {
        let chrome = controller.chromeSize
        let contentSize = NSSize(
            width: gridSize.width + chrome.width, height: gridSize.height + chrome.height)
        let frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize))
        let constrained = controller.windowWillResize(window, to: frame.size)
        let content = window.contentRect(forFrameRect: NSRect(origin: .zero, size: constrained))
        window.setContentSize(content.size)
        controller.grid.layoutSubtreeIfNeeded()
    }

    for _ in 0..<8 { controller.grid.moveFocusedDivider(in: .left) }
    let minimumWidth = window.contentMinSize.width - controller.chromeSize.width
    let requestedWidth = 2 * minimumWidth + 2
    resizeAsUser(to: NSSize(width: requestedWidth, height: 400))
    #expect(controller.grid.bounds.width > requestedWidth)
    try expectMinimums()

    resizeAsUser(to: NSSize(width: minimumWidth + 10, height: 700))
    #expect(abs(controller.grid.bounds.width - minimumWidth - 10) < 1)
    #expect(controller.grid.snapshot().layout.rows.count == 2)
    try expectMinimums()
    controller.grid.toggleZoom()
    resizeAsUser(to: NSSize(width: 100, height: 100))
    controller.grid.toggleZoom()
    try expectMinimums()

    controller.resizeWindow(toGridSize: NSSize(width: 1200, height: 700))
    let originalMinimum = window.contentMinSize
    #expect(controller.grid.setTerminalFont(.monospacedSystemFont(ofSize: 18, weight: .regular)))
    #expect(window.contentMinSize.width > originalMinimum.width)
    #expect(window.contentMinSize.height > originalMinimum.height)
    try expectMinimums()
}

@MainActor
@Test func overflowUsesTheActualTerminalCellSizeAtTheMinimumBoundary() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    let dimensions = try #require(
        pane.session.terminalView.terminalInputStateSnapshot()?.dimensions)
    let optimal = pane.session.terminalView.getOptimalFrameSize()
    let cellWidth = optimal.width / CGFloat(dimensions.cols)
    let cellHeight = optimal.height / CGFloat(dimensions.rows)
    let width = 2 * 40 * cellWidth + 1
    let height = 8 * cellHeight + 22
    var overflowCount = 0
    controller.grid.onOverflow = { _ in
        overflowCount += 1
        return true
    }

    controller.grid.setFrameSize(NSSize(width: width, height: height - 1))
    controller.grid.addPane()
    #expect(overflowCount == 1)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)

    controller.grid.setFrameSize(NSSize(width: width, height: height))
    controller.grid.addPane()
    #expect(overflowCount == 1)
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(panes.count == 2)
    controller.grid.layoutSubtreeIfNeeded()
    for pane in panes {
        let actual = try #require(
            pane.session.terminalView.terminalInputStateSnapshot()?.dimensions)
        #expect(actual.cols >= 40)
        #expect(actual.rows >= 8)
    }
}

@MainActor
@Test func overflowAccountsForLegacyScrollerWidth() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    let terminal = pane.session.terminalView
    terminal.scrollerStyle = .legacy
    let dimensions = try #require(terminal.terminalInputStateSnapshot()?.dimensions)
    let optimal = terminal.getOptimalFrameSize()
    let scrollerWidth = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    let cellWidth = (optimal.width - scrollerWidth) / CGFloat(dimensions.cols)
    let cellHeight = optimal.height / CGFloat(dimensions.rows)
    let width = 2 * (40 * cellWidth + scrollerWidth) + 1
    let height = 8 * cellHeight + 22
    var overflowCount = 0
    controller.grid.onOverflow = { _ in
        overflowCount += 1
        return true
    }

    controller.grid.setFrameSize(NSSize(width: width - 4, height: height))
    controller.grid.addPane()
    #expect(overflowCount == 1)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)

    controller.grid.setFrameSize(NSSize(width: width + 2, height: height))
    controller.grid.addPane()
    #expect(overflowCount == 1)
    controller.grid.layoutSubtreeIfNeeded()
    let actual = try #require(terminal.terminalInputStateSnapshot()?.dimensions)
    #expect(actual.cols >= 40)
}

@MainActor
@Test func windowTitleTracksTheFocusedPaneAndPermanentNumbers() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(workingDirectory: "/private/tmp")
    let otherController = TerminalWindowController.forTesting(workingDirectory: "/")
    let window = try #require(controller.window)
    let otherWindow = try #require(otherController.window)
    defer {
        controller.grid.terminateSessions()
        otherController.grid.terminateSessions()
        window.close()
        otherWindow.close()
    }
    let first = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let temporaryDirectory = URL(fileURLWithPath: "/private/tmp").standardizedFileURL.path
    #expect(window.tabbingMode == .disallowed)
    #expect(window.title == temporaryDirectory)
    #expect(window.subtitle.isEmpty)
    first.session.setTerminalTitle(source: first.session.terminalView, title: "First")
    #expect(window.title == "First")
    #expect(otherWindow.title == "/")

    controller.grid.addPane()
    let second = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
            .first { $0.pane.number == 2 })
    second.session.setTerminalTitle(source: second.session.terminalView, title: "Second")
    #expect(window.title == "Second")
    #expect(window.subtitle == "2 panes")
    first.session.setTerminalTitle(source: first.session.terminalView, title: "First updated")
    #expect(window.title == "Second")
    controller.grid.focusNumberedPane(1)
    #expect(window.title == "First updated")
    #expect(window.subtitle == "2 panes")
    controller.grid.toggleZoom()
    #expect(window.title == "First updated")
    controller.grid.focusNumberedPane(2)
    #expect(window.title == "Second")

    controller.grid.addPane()
    let third = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
            .first { $0.pane.number == 3 })
    third.session.setTerminalTitle(source: third.session.terminalView, title: "Third")
    #expect(window.subtitle == "3 panes")
    controller.grid.focusNumberedPane(1)
    controller.grid.closeFocusedPane()
    controller.grid.focusNumberedPane(3)
    #expect(window.title == "Third")
    #expect(window.subtitle == "2 panes")
    first.session.setTerminalTitle(source: first.session.terminalView, title: "Closed")
    #expect(window.title == "Third")

    controller.grid.reopenLastClosedPane()
    #expect(window.title == temporaryDirectory)
    #expect(window.subtitle == "3 panes")
    #expect(otherWindow.title == "/")
}

@MainActor
@Test func addingAndClosingPanesKeepsKeyboardFocusInSync() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let first = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.addPane()
    let second = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.last)
    defer {
        first.session.terminate()
        second.session.terminate()
        window.close()
    }

    #expect(first !== second)
    let newPaneFocused = window.firstResponder === second.session.terminalView
    #expect(newPaneFocused)
    controller.grid.closeFocusedPane()
    let previousPaneFocused = window.firstResponder === first.session.terminalView
    #expect(previousPaneFocused)
}

@MainActor
@Test func focusedOutputAnnouncementsFollowActiveTerminalFocus() async throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.output-announcements.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let controller = TerminalWindowController.forTesting(launch: .commandFile("/bin/cat"))
    let window = try #require(controller.window)
    controller.grid.addPane(launch: .commandFile("/bin/cat"))
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    defer {
        controller.grid.terminateSessions()
        window.close()
        defaults.removePersistentDomain(forName: suite)
    }

    var messages: [(Int, String)] = []
    let announcements = FocusedOutputAnnouncements(defaults: defaults, delay: .milliseconds(150)) {
        pane, message in
        messages.append((pane.pane.number, message))
    }
    let secure = SecureKeyboardEntry(defaults: defaults, enableInput: { 0 }, disableInput: { 0 })
    let delegate = AppDelegate.forTesting(
        secureKeyboardEntry: secure, focusedOutputAnnouncements: announcements,
        settingsDefaults: defaults)
    var keyWindow: NSWindow? = window
    var applicationIsActive = true
    var windowIsKey = true
    delegate.focusedPaneContext = { (keyWindow, applicationIsActive, windowIsKey) }
    delegate.trackWindow(controller)
    controller.grid.focusNumberedPane(1)
    for pane in panes {
        for _ in 0..<200 where !pane.session.terminalView.process.running {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(pane.session.terminalView.process.running)
    }

    func send(_ text: String, to pane: TerminalPaneView) {
        pane.session.terminalView.process.send(data: Array((text + "\n").utf8)[...])
    }
    func waitForOutput(_ text: String, in pane: TerminalPaneView) async throws {
        for _ in 0..<200 {
            let output = String(
                decoding: pane.session.terminalView.getBufferAsData(), as: UTF8.self)
            if output.contains(text) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for synthetic terminal output.")
    }
    func waitForMessage(_ text: String, from number: Int) async throws {
        for _ in 0..<200 {
            if messages.contains(where: { $0.0 == number && $0.1.contains(text) }) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for a synthetic announcement.")
    }

    send("DISABLED_OUTPUT", to: panes[0])
    try await waitForOutput("DISABLED_OUTPUT", in: panes[0])
    try await Task.sleep(for: .milliseconds(200))
    #expect(messages.isEmpty)
    announcements.isEnabled = true
    controller.grid.focusNumberedPane(1)
    send("BACKGROUND_OUTPUT", to: panes[1])
    try await waitForOutput("BACKGROUND_OUTPUT", in: panes[1])
    send("FIRST_OUTPUT", to: panes[0])
    try await waitForMessage("FIRST_OUTPUT", from: 1)
    #expect(!messages.contains { $0.1.contains("DISABLED_OUTPUT") })
    #expect(!messages.contains { $0.1.contains("BACKGROUND_OUTPUT") })

    controller.grid.focusNumberedPane(2)
    let countBeforeFocus = messages.count
    try await Task.sleep(for: .milliseconds(200))
    #expect(messages.count == countBeforeFocus)
    send("SECOND_OUTPUT", to: panes[1])
    try await waitForMessage("SECOND_OUTPUT", from: 2)
    #expect(!messages.contains { $0.1.contains("BACKGROUND_OUTPUT") })

    try await Task.sleep(for: .milliseconds(350))
    send("CANCELLED_OUTPUT", to: panes[1])
    try await waitForOutput("CANCELLED_OUTPUT", in: panes[1])
    try await Task.sleep(for: .milliseconds(10))
    // Let the sleep deadline pass before changing focus, while its main-actor task is queued.
    usleep(220_000)
    controller.grid.focusNumberedPane(1)
    send("AFTER_SWITCH_OUTPUT", to: panes[0])
    try await waitForMessage("AFTER_SWITCH_OUTPUT", from: 1)
    #expect(!messages.contains { $0.1.contains("CANCELLED_OUTPUT") })

    applicationIsActive = false
    delegate.applicationDidResignActive(
        Notification(name: NSApplication.didResignActiveNotification))
    send("INACTIVE_OUTPUT", to: panes[0])
    try await waitForOutput("INACTIVE_OUTPUT", in: panes[0])
    applicationIsActive = true
    delegate.applicationDidBecomeActive(
        Notification(name: NSApplication.didBecomeActiveNotification))
    try await Task.sleep(for: .milliseconds(200))
    #expect(!messages.contains { $0.1.contains("INACTIVE_OUTPUT") })
    send("ACTIVE_OUTPUT", to: panes[0])
    try await waitForMessage("ACTIVE_OUTPUT", from: 1)

    let otherController = TerminalWindowController.forTesting(launch: .commandFile("/bin/cat"))
    let otherWindow = try #require(otherController.window)
    let otherPane = try #require(
        otherController.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        otherController.grid.terminateSessions()
        otherWindow.close()
    }
    delegate.trackWindow(otherController)
    for _ in 0..<200 where !otherPane.session.terminalView.process.running {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(otherPane.session.terminalView.process.running)
    keyWindow = otherWindow
    otherController.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    send("OTHER_WINDOW_OUTPUT", to: otherPane)
    try await waitForMessage("OTHER_WINDOW_OUTPUT", from: 1)

    windowIsKey = false
    send("NOT_KEY_OUTPUT", to: otherPane)
    try await waitForOutput("NOT_KEY_OUTPUT", in: otherPane)
    try await Task.sleep(for: .milliseconds(250))
    #expect(!messages.contains { $0.1.contains("NOT_KEY_OUTPUT") })

    announcements.isEnabled = false
    windowIsKey = true
    otherController.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    send("DISABLED_AGAIN", to: otherPane)
    try await waitForOutput("DISABLED_AGAIN", in: otherPane)
    try await Task.sleep(for: .milliseconds(200))
    #expect(!messages.contains { $0.1.contains("DISABLED_AGAIN") })
}

@MainActor
@Test func focusedOutputAnnouncementsIncludeAppGeneratedExitNotices() async throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.output-notices.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    let controller = TerminalWindowController.forTesting(launch: .commandFile("/bin/cat"))
    let window = try #require(controller.window)
    controller.grid.addPane(launch: .commandFile("/bin/cat"))
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)

    var messages: [String] = []
    let announcements = FocusedOutputAnnouncements(defaults: defaults, delay: .milliseconds(50)) {
        _, message in
        messages.append(message)
    }
    let delegate = AppDelegate.forTesting(
        focusedOutputAnnouncements: announcements, settingsDefaults: defaults)
    delegate.focusedPaneContext = { (window, true, true) }
    delegate.trackWindow(controller)
    defer {
        announcements.shutdown()
        controller.grid.terminateSessions()
        window.close()
        defaults.removePersistentDomain(forName: suite)
    }

    for pane in panes {
        for _ in 0..<200 where !pane.session.terminalView.process.running {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(pane.session.terminalView.process.running)
    }
    controller.grid.focusNumberedPane(1)
    panes[0].session.processTerminated(source: panes[0].session.terminalView, exitCode: 17)
    try await Task.sleep(for: .milliseconds(100))
    #expect(messages.isEmpty)
    announcements.isEnabled = true
    controller.grid.focusNumberedPane(1)
    try await Task.sleep(for: .milliseconds(200))
    #expect(messages.isEmpty)

    panes[1].session.processTerminated(source: panes[1].session.terminalView, exitCode: 23)
    panes[0].session.processTerminated(source: panes[0].session.terminalView, exitCode: 42)
    for _ in 0..<100 {
        if messages.contains(where: { $0.contains("Command exited with status 42") }) { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(messages.contains { $0.contains("Command exited with status 42") })
    #expect(!messages.contains { $0.contains("Command exited with status 23") })
    #expect(!messages.contains { $0.contains("Command exited with status 17") })
}

@MainActor
@Test func shellFailureNoticeSignalsOutput() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let pane = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }

    let onExit = try #require(pane.session.onProcessTerminated)
    pane.session.terminate()
    let signals = OutputSignalCount()
    pane.session.setOutputHandler {
        Task { @MainActor in signals.value += 1 }
    }
    onExit(42)
    let snapshot = try #require(
        pane.session.terminalView.terminalContentSnapshot(
            region: .history(maximumScrollbackRows: 100)))
    #expect(
        snapshot.rows.map(\.text).joined(separator: "\n").contains("Shell exited with status 42"))
    for _ in 0..<100 where signals.value == 0 {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(signals.value > 0)
}

@MainActor
@Test func changingFirstResponderChangesThePaneClosedByTheKeyboard() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let first = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.addPane()
    let second = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.last)
    defer {
        first.session.terminate()
        second.session.terminate()
        window.close()
    }

    #expect(window.makeFirstResponder(first.session.terminalView))
    controller.grid.closeFocusedPane()
    let remaining = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(remaining.count == 1)
    let correctPaneRemains = remaining.first === second
    let remainingPaneFocused = window.firstResponder === second.session.terminalView
    #expect(correctPaneRemains)
    #expect(remainingPaneFocused)
}

@MainActor
@Test func closingAnUnfocusedPanePreservesTheCurrentTerminalFocus() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 3)
    defer {
        for pane in panes {
            pane.session.terminate()
        }
        window.close()
    }

    controller.grid.focusNumberedPane(1)
    let button = try #require(
        panes[1].subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.first)
    controller.grid.focusResponder(button)
    button.performClick(nil)
    let remaining = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(remaining.count == 2)
    let firstStillFocused = window.firstResponder === panes[0].session.terminalView
    #expect(firstStillFocused)
}

@MainActor
@Test func keyboardNavigationFocusesPanesAndLeavesZoomWhenNecessary() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 3)
    defer {
        for pane in panes {
            pane.session.terminate()
        }
        window.close()
    }

    controller.grid.focusNumberedPane(1)
    let firstFocused = window.firstResponder === panes[0].session.terminalView
    #expect(firstFocused)
    #expect(panes[0].accessibilityLabel() == "Pane 1, focused")
    controller.grid.focusAdjacentPane(forward: false)
    let lastFocused = window.firstResponder === panes[2].session.terminalView
    #expect(lastFocused)

    controller.grid.toggleZoom()
    #expect(panes[0].isHidden)
    controller.grid.focusNumberedPane(2)
    let secondFocused = window.firstResponder === panes[1].session.terminalView
    #expect(secondFocused)
    #expect(panes.allSatisfy { !$0.isHidden })
}

@MainActor
@Test func shellExitClosesCleanPanesAndKeepsFailuresVisible() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let first = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    controller.grid.addPane()
    let second = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.last)
    defer {
        first.session.terminate()
        second.session.terminate()
        window.close()
    }

    first.session.processTerminated(source: first.session.terminalView, exitCode: 0)
    let remaining = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(remaining.count == 1)
    #expect(remaining.first === second)

    second.session.processTerminated(source: second.session.terminalView, exitCode: 42)
    let snapshot = try #require(second.session.terminalView.terminalContentSnapshot(region: .all))
    #expect(
        snapshot.rows.map(\.text).joined(separator: "\n").contains("Shell exited with status 42."))
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)
}

@MainActor
@Test func closingWindowTerminatesItsPaneSessions() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    defer { pane.session.terminate() }
    pane.session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    let process = try #require(pane.session.terminalView.process)
    try #require(process.running)

    window.close()
    for _ in 0..<100 {
        if !process.running {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(!process.running)
}

@MainActor
@Test func busyPaneCloseCanBeCancelledOrConfirmed() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    controller.grid.addPane()
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    let busy = panes[1]
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    busy.session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    let process = try #require(busy.session.terminalView.process)
    try #require(process.running)

    var actions: [CloseAction] = []
    controller.closeConfirmationHandler = { action, risk, reply in
        actions.append(action)
        #expect(risk != .idle)
        reply(false)
    }
    controller.grid.closeFocusedPane()
    #expect(actions == [.pane(2)])
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 2)
    #expect(process.running)

    controller.closeConfirmationHandler = { action, _, reply in
        actions.append(action)
        reply(true)
    }
    controller.grid.closeFocusedPane()
    #expect(actions == [.pane(2), .pane(2)])
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)
    for _ in 0..<100 where process.running {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(!process.running)
}

@MainActor
@Test func busyWindowAndQuitRespectCancellation() throws {
    let application = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    var didClose = false
    controller.onClose = { _ in didClose = true }
    defer {
        pane.session.terminate()
        if !didClose {
            window.close()
        }
    }
    pane.session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    let process = try #require(pane.session.terminalView.process)
    try #require(process.running)

    let delegate = AppDelegate.forTesting()
    delegate.windows = [controller]
    var pendingReply: ((Bool) -> Void)?
    controller.closeConfirmationHandler = { action, _, reply in
        #expect(action == .window)
        pendingReply = reply
    }
    #expect(!controller.windowShouldClose(window))
    #expect(controller.hasPendingCloseConfirmation)
    #expect(delegate.applicationShouldTerminate(application) == .terminateCancel)
    try #require(pendingReply != nil)
    pendingReply?(false)
    #expect(!controller.hasPendingCloseConfirmation)
    #expect(!didClose)
    #expect(process.running)

    delegate.quitConfirmationHandler = { risk in
        #expect(risk != .idle)
        return false
    }
    #expect(delegate.applicationShouldTerminate(application) == .terminateCancel)
    #expect(process.running)
    delegate.quitConfirmationHandler = { _ in true }
    #expect(delegate.applicationShouldTerminate(application) == .terminateNow)

    controller.closeConfirmationHandler = { _, _, reply in reply(true) }
    #expect(!controller.windowShouldClose(window))
    #expect(didClose)
}

@MainActor
@Test func stalePaneConfirmationDoesNotCloseAReopenedPane() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.grid.addPane()
    let original = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.last)
    original.session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    var pendingReply: ((Bool) -> Void)?
    controller.closeConfirmationHandler = { _, _, reply in pendingReply = reply }
    controller.grid.closeFocusedPane()
    try #require(pendingReply != nil)

    original.session.processTerminated(source: original.session.terminalView, exitCode: 0)
    controller.grid.reopenLastClosedPane()
    let reopened = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
            .first { $0.pane.id == original.pane.id })
    #expect(reopened !== original)
    pendingReply?(true)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 2)
    #expect(controller.grid.subviews.contains { $0 === reopened })
}

@MainActor
@Test func applicationTerminationStopsSessionsInEveryWindow() async throws {
    _ = NSApplication.shared
    let controllers = [
        TerminalWindowController.forTesting(), TerminalWindowController.forTesting(),
    ]
    defer {
        for controller in controllers {
            controller.grid.terminateSessions()
            controller.window?.close()
        }
    }
    let sessions = try controllers.map { controller in
        try #require(
            controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first?.session)
    }
    for session in sessions {
        session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    }
    let processes = try sessions.map { try #require($0.terminalView.process) }
    try #require(processes.allSatisfy { $0.running })

    let delegate = AppDelegate.forTesting()
    delegate.windows = controllers
    delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    for _ in 0..<100 {
        if processes.allSatisfy({ !$0.running }) {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(processes.allSatisfy { !$0.running })
}

@MainActor
@Test func closeAndReopenCommandsAreWiredToTheirShortcuts() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    defer { application.mainMenu = previousMenu }
    let delegate = AppDelegate.forTesting()
    delegate.makeMainMenu()
    let appMenu = try #require(application.mainMenu?.items.first?.submenu)
    let clipboardPermission = try #require(
        appMenu.item(withTitle: "Allow Terminal Clipboard Writes"))
    #expect(clipboardPermission.action == NSSelectorFromString("toggleTerminalClipboardWrites:"))
    #expect(!delegate.validateMenuItem(clipboardPermission))
    #expect(clipboardPermission.state == .off)
    let fileMenu = try #require(application.mainMenu?.item(withTitle: "File")?.submenu)
    let closeWindow = try #require(fileMenu.item(withTitle: "Close Window"))
    let reopen = try #require(fileMenu.item(withTitle: "Reopen Closed Pane"))

    #expect(closeWindow.action == #selector(NSWindow.performClose(_:)))
    #expect(closeWindow.target == nil)
    #expect(closeWindow.keyEquivalent == "w")
    #expect(closeWindow.keyEquivalentModifierMask == [.command, .shift])
    #expect(reopen.action == NSSelectorFromString("reopenClosedPane:"))
    #expect(reopen.target === delegate)
    #expect(reopen.keyEquivalent == "t")
    #expect(reopen.keyEquivalentModifierMask == [.command, .shift])

    let editMenu = try #require(application.mainMenu?.item(withTitle: "Edit")?.submenu)
    for (title, action, key) in [
        ("Copy", #selector(NSText.copy(_:)), "c"),
        ("Paste", #selector(NSText.paste(_:)), "v"),
        ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ] {
        let item = try #require(editMenu.item(withTitle: title))
        #expect(item.action == action)
        #expect(item.target == nil)
        #expect(item.keyEquivalent == key)
        #expect(item.keyEquivalentModifierMask == .command)
    }
    let viewMenu = try #require(application.mainMenu?.item(withTitle: "View")?.submenu)
    for (title, action, key) in [
        ("Show Fonts", "showFonts:", ""),
        ("Increase Font Size", "increaseFontSize:", "+"),
        ("Decrease Font Size", "decreaseFontSize:", "-"),
        ("Reset Font Size", "resetFontSize:", "0"),
        ("Translucent Background", "toggleTranslucentBackground:", ""),
    ] {
        let item = try #require(viewMenu.item(withTitle: title))
        #expect(item.action == NSSelectorFromString(action))
        #expect(item.target === delegate)
        #expect(item.keyEquivalent == key)
        #expect(!delegate.validateMenuItem(item))
    }
    let newPane = try #require(fileMenu.item(withTitle: "New Pane"))
    let newWindow = try #require(fileMenu.item(withTitle: "New Window"))
    #expect(!delegate.validateMenuItem(newPane))
    #expect(delegate.validateMenuItem(newWindow))
    let paneMenu = try #require(application.mainMenu?.item(withTitle: "Pane")?.submenu)
    let swap = try #require(paneMenu.item(withTitle: "Swap Pane Left"))
    #expect(swap.action == NSSelectorFromString("swapPaneLeft:"))
    #expect(swap.keyEquivalent == String(UnicodeScalar(NSLeftArrowFunctionKey)!))
    #expect(swap.keyEquivalentModifierMask == [.command, .option, .shift])
    #expect(!delegate.validateMenuItem(swap))
    for (title, action, key) in [
        ("Move Divider Left", "moveDividerLeft:", NSLeftArrowFunctionKey),
        ("Move Divider Right", "moveDividerRight:", NSRightArrowFunctionKey),
        ("Move Divider Up", "moveDividerUp:", NSUpArrowFunctionKey),
        ("Move Divider Down", "moveDividerDown:", NSDownArrowFunctionKey),
    ] {
        let resize = try #require(paneMenu.item(withTitle: title))
        #expect(resize.action == NSSelectorFromString(action))
        #expect(resize.keyEquivalent == String(UnicodeScalar(key)!))
        #expect(resize.keyEquivalentModifierMask == [.command, .control])
        #expect(!delegate.validateMenuItem(resize))
    }
    let balance = try #require(paneMenu.item(withTitle: "Balance Panes"))
    #expect(balance.action == NSSelectorFromString("balancePanes:"))
    #expect(balance.keyEquivalent == "0")
    #expect(balance.keyEquivalentModifierMask == [.command, .control])
    #expect(!delegate.validateMenuItem(balance))
}

@MainActor
@Test func dividerShortcutsDoNotConsumeVoiceOverRotorKeys() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    defer { application.mainMenu = previousMenu }
    let delegate = AppDelegate.forTesting()
    delegate.makeMainMenu()
    let paneMenu = try #require(application.mainMenu?.item(withTitle: "Pane")?.submenu)
    paneMenu.autoenablesItems = false

    for (key, keyCode) in [
        (NSLeftArrowFunctionKey, 123), (NSRightArrowFunctionKey, 124),
        (NSDownArrowFunctionKey, 125), (NSUpArrowFunctionKey, 126),
    ] {
        let character = String(UnicodeScalar(key)!)
        func event(_ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                    windowNumber: 0, context: nil, characters: character,
                    charactersIgnoringModifiers: character, isARepeat: false,
                    keyCode: UInt16(keyCode)))
        }
        #expect(paneMenu.performKeyEquivalent(with: try event([.command, .control])))
        #expect(
            !paneMenu.performKeyEquivalent(with: try event([.command, .control, .option])))
    }
}

@MainActor
@Test func reopeningRestoresLayoutDirectoryAndHandlesNumberReuse() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(workingDirectory: "/private/tmp")
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.grid.addPane()
    controller.grid.addPane()
    controller.grid.layoutSubtreeIfNeeded()
    let original = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(original.count == 3)
    let originalFrames = Dictionary(uniqueKeysWithValues: original.map { ($0.pane.id, $0.frame) })
    let closed = original[1]

    controller.grid.focusNumberedPane(2)
    controller.grid.closeFocusedPane()
    #expect(controller.grid.canReopen)
    controller.grid.reopenLastClosedPane()
    controller.grid.layoutSubtreeIfNeeded()
    let restored = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    let reopened = try #require(restored.first { $0.pane.id == closed.pane.id })
    #expect(reopened !== closed)
    #expect(reopened.pane.number == 2)
    #expect(
        URL(fileURLWithPath: reopened.session.workingDirectory).resolvingSymlinksInPath().path
            == URL(fileURLWithPath: "/private/tmp").resolvingSymlinksInPath().path)
    #expect(window.firstResponder === reopened.session.terminalView)
    #expect(
        Dictionary(uniqueKeysWithValues: restored.map { ($0.pane.id, $0.frame) }) == originalFrames)

    controller.grid.closeFocusedPane()
    controller.grid.addPane()
    controller.grid.reopenLastClosedPane()
    let afterChanges = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(afterChanges.count == 4)
    #expect(afterChanges.first { $0.pane.id == closed.pane.id }?.pane.number == 4)
    #expect(Set(afterChanges.map(\.pane.number)) == Set(1...4))
}

@MainActor
@Test func reopenOverflowPreservesHistoryUntilAWindowOpens() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(workingDirectory: "/private/tmp")
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    controller.grid.addPane()
    controller.grid.closeFocusedPane()
    try #require(controller.grid.canReopen)
    controller.grid.setFrameSize(NSSize(width: 350, height: 180))
    controller.grid.onOverflow = { _ in false }

    controller.grid.reopenLastClosedPane()
    #expect(controller.grid.canReopen)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)

    var directory: String?
    controller.grid.onOverflow = {
        directory = $0
        return true
    }
    controller.grid.reopenLastClosedPane()
    let restoredDirectory = try #require(directory)
    #expect(
        URL(fileURLWithPath: restoredDirectory).resolvingSymlinksInPath().path
            == URL(fileURLWithPath: "/private/tmp").resolvingSymlinksInPath().path)
    #expect(!controller.grid.canReopen)
    #expect(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.count == 1)
}
