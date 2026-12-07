import AppKit
import Foundation
import PaneNavigator
import TerminalKit
import Testing
import ThemeKit

@testable import OttnoTerminal

@MainActor
@Test func settingsMenuProvidesNativePanesAndRemembersTheSelection() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    let suite = "ai.ottno.test.settings-panes.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        application.mainMenu = previousMenu
        defaults.removePersistentDomain(forName: suite)
    }
    let delegate = AppDelegate.forTesting(settingsDefaults: defaults)
    delegate.makeMainMenu()
    let menu = try #require(application.mainMenu?.items.first?.submenu)
    let item = try #require(menu.item(withTitle: "Settings…"))
    #expect(item.action == NSSelectorFromString("showSettings:"))
    #expect(item.keyEquivalent == ",")
    #expect(item.keyEquivalentModifierMask == .command)

    let settings = delegate.settingsController()
    let window = try #require(settings.window)
    defer { window.close() }
    #expect(delegate.settingsController() === settings)
    #expect(settings.tabs.tabStyle == .toolbar)
    #expect(
        settings.tabs.tabViewItems.map(\.label) == [
            "General", "Appearance", "Keyboard", "Notifications", "Accessibility", "Navigator",
        ])
    let toolbar = try #require(window.toolbar)
    #expect(!toolbar.allowsUserCustomization)
    #expect(toolbar.items.count == 6)
    #expect(!window.styleMask.contains(.miniaturizable))
    #expect(!window.styleMask.contains(.resizable))
    for (index, item) in settings.tabs.tabViewItems.enumerated() {
        settings.tabs.selectedTabViewItemIndex = index
        let content = try #require(item.viewController?.view)
        window.contentView?.layoutSubtreeIfNeeded()
        content.layoutSubtreeIfNeeded()
        let stack = try #require(content.subviews.first as? NSStackView)
        for child in stack.arrangedSubviews {
            #expect(
                content.bounds.insetBy(dx: -1, dy: -1).contains(
                    child.convert(child.bounds, to: content)))
            if let label = child as? NSTextField, let cell = label.cell {
                let required = cell.cellSize(
                    forBounds: NSRect(x: 0, y: 0, width: label.bounds.width, height: 10_000))
                #expect(required.height <= label.bounds.height + 1)
            }
        }
    }
    #expect(defaults.integer(forKey: SettingsTabsController.selectedPaneKey) == 5)
    #expect(window.title == "Navigator")
    window.close()
    #expect(delegate.settingsController().window === window)

    let reopenedDelegate = AppDelegate.forTesting(settingsDefaults: defaults)
    let reopened = reopenedDelegate.settingsController()
    defer { reopened.window?.close() }
    #expect(reopened.tabs.selectedTabViewItemIndex == 5)
    #expect(reopened.window?.title == "Navigator")

    defaults.set(3, forKey: SettingsTabsController.selectedPaneKey)
    let previousVersionDelegate = AppDelegate.forTesting(settingsDefaults: defaults)
    let previousVersionSettings = previousVersionDelegate.settingsController()
    defer { previousVersionSettings.window?.close() }
    #expect(previousVersionSettings.tabs.selectedTabViewItemIndex == 3)
    #expect(previousVersionSettings.window?.title == "Notifications")
}

@MainActor
@Test func settingsControlsReuseExistingPreferencesAndServices() async throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.settings-controls.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = TerminalProfileStore(defaults: defaults)
    let profile = SavedTerminalProfile(id: UUID(), name: "Example", theme: TerminalTheme())
    store.savePrepared(try store.prepare(TerminalProfileLibrary(profiles: [profile])))
    var secureCalls = 0
    let secure = SecureKeyboardEntry(
        defaults: defaults,
        enableInput: {
            secureCalls += 1
            return 0
        },
        disableInput: {
            secureCalls += 1
            return 0
        })
    let notifications = CommandNotifications(
        defaults: defaults, requestPermission: { true }, checkPermission: { true },
        sample: { _ in TerminalProcessSnapshot(validTargets: [], groups: []) },
        deliver: { _ in })
    let focusedOutputAnnouncements = FocusedOutputAnnouncements(
        defaults: defaults, announce: { _, _ in Issue.record("Unexpected announcement") })
    defer { notifications.shutdown() }
    let delegate = AppDelegate.forTesting(
        secureKeyboardEntry: secure, profileStore: store,
        commandNotifications: notifications, focusedOutputAnnouncements: focusedOutputAnnouncements,
        settingsDefaults: defaults)
    try delegate.loadProfileLibrary()
    let existing = TerminalWindowController.forTesting(startInitialPane: false)
    let fresh = TerminalWindowController.forTesting(startInitialPane: false)
    defer {
        existing.window?.close()
        fresh.window?.close()
    }
    let settings = delegate.settingsController()
    defer { settings.window?.close() }

    settings.profilePopUp.selectItem(at: 1)
    let action = try #require(settings.profilePopUp.action)
    settings.profilePopUp.sendAction(action, to: settings.profilePopUp.target)
    #expect(try store.load().activeID == profile.id)
    #expect(existing.profileID == nil)
    try delegate.configureWindow(fresh)
    #expect(fresh.profileID == profile.id)
    settings.profilePopUp.selectItem(at: 0)
    settings.profilePopUp.sendAction(action, to: settings.profilePopUp.target)
    #expect(try store.load().activeID == nil)

    settings.secureKeyboardButton.performClick(nil)
    #expect(secure.isRequested)
    #expect(defaults.bool(forKey: SecureKeyboardEntry.preferenceKey))
    #expect(secureCalls == 0)
    let secureAction = NSSelectorFromString("toggleSecureKeyboardEntry:")
    #expect(NSApp.sendAction(secureAction, to: delegate, from: nil))
    #expect(!secure.isRequested)
    #expect(settings.secureKeyboardButton.state == .off)

    settings.notificationsButton.performClick(nil)
    #expect(notifications.isCheckingPermission)
    #expect(!settings.notificationsButton.isEnabled)
    for _ in 0..<200 where !notifications.isEnabled {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(notifications.isEnabled)
    #expect(settings.notificationsButton.state == .on)
    #expect(settings.notificationsButton.isEnabled)
    notifications.toggle()
    #expect(!notifications.isEnabled)
    #expect(settings.notificationsButton.state == .off)

    #expect(settings.focusedOutputAnnouncementsButton.state == .off)
    settings.focusedOutputAnnouncementsButton.performClick(nil)
    #expect(focusedOutputAnnouncements.isEnabled)
    #expect(defaults.bool(forKey: FocusedOutputAnnouncements.preferenceKey))
    let reopenedAnnouncements = FocusedOutputAnnouncements(
        defaults: defaults, announce: { _, _ in })
    #expect(reopenedAnnouncements.isEnabled)
    settings.focusedOutputAnnouncementsButton.performClick(nil)
    #expect(!focusedOutputAnnouncements.isEnabled)
    #expect(settings.focusedOutputAnnouncementsButton.state == .off)

    let preferences = NavigatorPreferences(defaults: defaults)
    #expect(settings.navigatorSessionFilesButton.state == .on)
    settings.navigatorSessionFilesButton.performClick(nil)
    #expect(!preferences.readsSessionFiles)
    #expect(settings.navigatorSessionFilesButton.state == .off)
    settings.navigatorSessionFilesButton.performClick(nil)
    #expect(preferences.readsSessionFiles)

    #expect(settings.navigatorDensityPopUp.titleOfSelectedItem == "Detailed")
    settings.navigatorDensityPopUp.selectItem(withTitle: "Compact")
    let densityAction = try #require(settings.navigatorDensityPopUp.action)
    settings.navigatorDensityPopUp.sendAction(
        densityAction, to: settings.navigatorDensityPopUp.target)
    #expect(preferences.density == .compact)
}
