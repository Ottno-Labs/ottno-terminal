import AppKit
import Foundation
import Testing
import ThemeKit

@testable import OttnoTerminal

private let clearDarkPath =
    "/System/Applications/Utilities/Terminal.app/Contents/Resources/Initial Settings/Clear Dark.terminal"

@MainActor
private func archived(_ value: Any) throws -> Data {
    try NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true)
}

@MainActor
private func syntheticProfile() throws -> [String: Any] {
    [
        "Font": try archived(NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)),
        "TextColor": try archived(NSColor(srgbRed: 0.8, green: 0.7, blue: 0.6, alpha: 1)),
        "BackgroundColor": try archived(NSColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 0.7)),
        "SelectionColor": try archived(NSColor(srgbRed: 0.3, green: 0.4, blue: 0.5, alpha: 1)),
        "ANSIBlackColor": try archived(NSColor(srgbRed: 0.2, green: 0.3, blue: 0.4, alpha: 1)),
        "CommandString": "must-not-be-imported",
    ]
}

@MainActor
@Test func profileFileImportsOnlySupportedAppearanceFields() throws {
    let profile = try syntheticProfile()
    let data = try PropertyListSerialization.data(
        fromPropertyList: profile, format: .xml, options: 0)
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ottno-profile-\(UUID().uuidString).terminal")
    try data.write(to: url, options: .atomic)
    defer {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Could not remove the test profile.")
        }
    }

    let result = try TerminalProfileImporter.readFile(at: url)
    #expect(result.warnings.isEmpty)
    #expect(result.theme.fontSize == 14)
    #expect(abs(result.theme.backgroundOpacity - 0.7) < 0.001)
    #expect(abs(try #require(result.theme.foreground).red - 0.8) < 0.001)
    #expect(abs(try #require(result.theme.selection).blue - 0.5) < 0.001)
    #expect(abs(try #require(result.theme.ansiColors[0]).green - 0.3) < 0.001)
    #expect(result.theme.ansiColors[1] == nil)
    let encoded = try JSONEncoder().encode(result.theme)
    #expect(!String(decoding: encoded, as: UTF8.self).contains("must-not-be-imported"))

    try Data(repeating: 0, count: TerminalProfileImporter.maximumFileBytes + 1)
        .write(to: url, options: .atomic)
    #expect(throws: TerminalProfileImportError.self) {
        try TerminalProfileImporter.readFile(at: url)
    }
}

@MainActor
@Test func profileImporterRejectsInvalidFieldsAndReportsFontSubstitution() throws {
    #expect(throws: TerminalProfileImportError.self) {
        try TerminalProfileImporter.readProfile(["CommandString": "ignored"])
    }
    #expect(throws: TerminalProfileImportError.self) {
        try TerminalProfileImporter.readProfile(["TextColor": "not an archive"])
    }
    #expect(throws: TerminalProfileImportError.self) {
        try TerminalProfileImporter.readProfile(["TextColor": try archived("not a color")])
    }
    #expect(throws: TerminalProfileImportError.self) {
        try TerminalProfileImporter.readProfile(["Font": Data(repeating: 0, count: 1024 * 1024 + 1)]
        )
    }
    let proportional = NSFont.systemFont(ofSize: 8)
    let result = try TerminalProfileImporter.readProfile(["Font": try archived(proportional)])
    let font = try #require(NSFont(name: result.theme.fontName, size: result.theme.fontSize))
    #expect(font.isFixedPitch)
    #expect(font.pointSize == 10)
    #expect(result.warnings.count == 2)
}

@MainActor
@Test func terminalPreferencesExposeOnlyTheSelectedProfileToTheImporter() throws {
    let profile = try syntheticProfile()
    let profiles = try savedTerminalProfiles {
        ["Selected": profile, "Other": ["secret": "unused"]]
    }
    let selected = try #require(profiles["Selected"] as? [String: Any])
    let result = try TerminalProfileImporter.readProfile(selected)
    let encoded = try JSONEncoder().encode(result.theme)
    #expect(!String(decoding: encoded, as: UTF8.self).contains("unused"))
    #expect(throws: TerminalProfileSourceError.self) {
        try savedTerminalProfiles { nil }
    }
}

@MainActor
@Test(.enabled(if: FileManager.default.fileExists(atPath: clearDarkPath)))
func factoryClearDarkProfileDecodesWithoutCopyingItsSource() throws {
    let result = try TerminalProfileImporter.readFile(at: URL(fileURLWithPath: clearDarkPath))
    #expect(result.theme.isValid)
    #expect(result.theme.foreground != nil)
    #expect(result.theme.background != nil)
    #expect(result.theme.selection != nil)
    #expect(result.theme.ansiColors.allSatisfy { $0 != nil })
    let font = try #require(NSFont(name: result.theme.fontName, size: result.theme.fontSize))
    #expect(font.isFixedPitch)
}

@MainActor
@Test func profileLibraryPreservesMultipleImportsAndRejectsCorruptState() throws {
    let suite = "ai.ottno.test.profile-library.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = TerminalProfileStore(defaults: defaults)
    #expect(store.shouldOfferClearDark)
    #expect(try store.load().profiles.isEmpty)
    let theme = try TerminalProfileImporter.readProfile(syntheticProfile()).theme
    let first = SavedTerminalProfile(id: UUID(), name: "First", theme: theme)
    let second = SavedTerminalProfile(id: UUID(), name: "Second", theme: theme)
    let library = TerminalProfileLibrary(profiles: [first, second], activeID: second.id)
    store.savePrepared(try store.prepare(library))
    #expect(try store.load() == library)
    let invalidLibrary = TerminalProfileLibrary(profiles: [first], activeID: UUID())
    #expect(throws: TerminalThemeError.self) { try store.prepare(invalidLibrary) }
    #expect(try store.load() == library)
    store.finishClearDarkOffer()
    #expect(!store.shouldOfferClearDark)

    let invalid = Data("invalid".utf8)
    defaults.set(invalid, forKey: TerminalProfileStore.libraryKey)
    #expect(throws: TerminalThemeError.self) { try store.load() }
    #expect(defaults.data(forKey: TerminalProfileStore.libraryKey) == invalid)
}

@MainActor
@Test func firstRunOfferCanBeDismissedWithoutInterruptingTheTerminal() throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.profile-offer.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = TerminalProfileStore(defaults: defaults)
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    let terminal = try #require(
        controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first?.session.terminalView)
    var used = false
    controller.showClearDarkOffer(
        onUse: { used = true },
        onDismiss: {
            store.finishClearDarkOffer()
            controller.dismissClearDarkOffer()
        })
    let offer = try #require(controller.clearDarkOffer)
    let buttons = offer.view.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }
    let dismiss = try #require(buttons.first { $0.title == "Not Now" })
    dismiss.performClick(nil)
    #expect(!used)
    #expect(controller.clearDarkOffer == nil)
    #expect(!store.shouldOfferClearDark)
    #expect(window.firstResponder === terminal)
}

@MainActor
@Test func importedProfilesApplyToTheCurrentAndFutureWindows() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    defer { application.mainMenu = previousMenu }
    let suite = "ai.ottno.test.profile-apply.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = TerminalProfileStore(defaults: defaults)
    let delegate = AppDelegate.forTesting(profileStore: store)
    let first = TerminalWindowController.forTesting()
    let second = TerminalWindowController.forTesting()
    let firstWindow = try #require(first.window)
    let secondWindow = try #require(second.window)
    defer {
        firstWindow.close()
        secondWindow.close()
    }
    first.reduceTransparency = { false }
    second.reduceTransparency = { false }
    delegate.windows = [first, second]
    delegate.makeMainMenu()
    first.showClearDarkOffer(onUse: {}, onDismiss: {})

    let result = try TerminalProfileImporter.readProfile(syntheticProfile())
    try delegate.importProfile(result, named: "One", into: second)
    #expect(first.clearDarkOffer == nil)
    try delegate.importProfile(result, named: "Two", into: first)
    #expect(delegate.profileLibrary.profiles.map(\.name) == ["One", "Two"])
    #expect(try store.load() == delegate.profileLibrary)
    #expect(!store.shouldOfferClearDark)
    let restoredDelegate = AppDelegate.forTesting(profileStore: store)
    try restoredDelegate.loadProfileLibrary()
    try restoredDelegate.configureWindow(second)
    #expect(second.grid.terminalTheme == result.theme)
    #expect(second.grid.terminalFont.pointSize == 14)
    #expect(!second.usesTranslucentBackground)
    #expect(secondWindow.isOpaque)
    #expect(second.grid.terminalBackgroundOpacity == 1)
    second.toggleTranslucentBackground()
    #expect(second.usesTranslucentBackground)
    #expect(second.grid.terminalBackgroundOpacity == 0.7)
    let restored = TerminalWindowController.forTesting(startInitialPane: false)
    let restoredWindow = try #require(restored.window)
    defer { restoredWindow.close() }
    restored.reduceTransparency = { false }
    try restoredDelegate.configureWindow(restored)
    try restored.grid.restoreWorkspace(first.grid.snapshot())
    let restoredPanes = restored.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(!restoredPanes.isEmpty)
    #expect(restoredWindow.isOpaque)
    #expect(restoredPanes.allSatisfy { $0.session.terminalView.backgroundOpacity == 1 })
    restored.toggleTranslucentBackground()
    #expect(restoredPanes.allSatisfy { $0.session.terminalView.backgroundOpacity == 0.7 })

    let fileMenu = try #require(application.mainMenu?.item(withTitle: "File")?.submenu)
    #expect(fileMenu.item(withTitle: "Import Terminal.app Profile…") != nil)
    #expect(fileMenu.item(withTitle: "Import .terminal File…") != nil)
    #expect(fileMenu.item(withTitle: "Import Clear Dark") != nil)
    let profiles = try #require(
        application.mainMenu?.item(withTitle: "View")?.submenu?
            .item(withTitle: "Profiles")?.submenu)
    #expect(profiles.item(withTitle: "One") != nil)
    let selected = try #require(profiles.item(withTitle: "Two"))
    #expect(delegate.profileMenuItem(selected, isSelectedIn: first))
    #expect(delegate.profileMenuItem(selected, isSelectedIn: second))

    let originalID = try #require(delegate.profileLibrary.profiles.first?.id)
    try delegate.activateProfile(id: originalID, in: first)
    #expect(try store.load().activeID == originalID)
    #expect(!delegate.profileMenuItem(selected, isSelectedIn: first))
    #expect(delegate.profileMenuItem(selected, isSelectedIn: second))
    try delegate.activateProfile(id: nil, in: first)
    #expect(try store.load().activeID == nil)
    #expect(try store.load().profiles.count == 2)
    #expect(first.grid.terminalTheme?.foreground == nil)
    #expect(!first.usesTranslucentBackground)
    #expect(throws: TerminalProfileSourceError.self) {
        try delegate.activateProfile(id: UUID(), in: first)
    }
}

@MainActor
@Test func importedColorsReachExistingNewAndReopenedPanes() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    controller.reduceTransparency = { false }
    controller.grid.addPane()
    let result = try TerminalProfileImporter.readProfile(syntheticProfile())
    try controller.applyTheme(result.theme)
    var invalid = result.theme
    invalid.ansiColors[0] = ThemeColor(red: 2, green: 0, blue: 0)
    #expect(throws: TerminalThemeError.self) { try controller.applyTheme(invalid) }
    #expect(controller.grid.terminalTheme == result.theme)
    let panes = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    try #require(panes.count == 2)
    for pane in panes {
        let terminal = pane.session.terminalView
        #expect(terminal.font.pointSize == 14)
        #expect(abs(terminal.backgroundOpacity - 0.7) < 0.001)
        let foreground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
        #expect(abs(foreground.redComponent - 0.8) < 0.001)
        let selection = try #require(terminal.selectedTextBackgroundColor.usingColorSpace(.sRGB))
        #expect(abs(selection.greenComponent - 0.4) < 0.001)
        let snapshot = try #require(terminal.terminalContentSnapshot(region: .viewport))
        #expect(snapshot.palette[0].red == UInt16((0.2 * 65535).rounded()))
    }
    controller.grid.addPane()
    controller.grid.closeFocusedPane()
    controller.grid.reopenLastClosedPane()
    let reopened = controller.grid.subviews.compactMap { $0 as? TerminalPaneView }
    #expect(reopened.count == 3)
    #expect(reopened.allSatisfy { abs($0.session.terminalView.backgroundOpacity - 0.7) < 0.001 })

    controller.reduceTransparency = { true }
    controller.accessibilityDisplayOptionsChanged()
    #expect(window.isOpaque)
    #expect(reopened.allSatisfy { $0.session.terminalView.backgroundOpacity == 1 })
    controller.reduceTransparency = { false }
    controller.accessibilityDisplayOptionsChanged()
    #expect(!window.isOpaque)

    let terminal = try #require(reopened.first?.session.terminalView)
    controller.grid.terminateSessions()
    terminal.feed(text: "\u{1b}]10;#112233\u{7}\u{1b}]11;#445566\u{7}")
    try await Task.sleep(for: .milliseconds(50))
    terminal.feed(text: "\u{1b}]110\u{7}\u{1b}]111\u{7}")
    try await Task.sleep(for: .milliseconds(50))
    let restoredForeground = try #require(terminal.nativeForegroundColor.usingColorSpace(.sRGB))
    let restoredBackground = try #require(terminal.nativeBackgroundColor.usingColorSpace(.sRGB))
    #expect(abs(restoredForeground.redComponent - 0.8) < 0.001)
    #expect(abs(restoredBackground.redComponent - 0.1) < 0.001)
    #expect(abs(restoredBackground.alphaComponent - 0.7) < 0.001)
}
