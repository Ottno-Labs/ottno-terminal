import AppKit
import Foundation
import PaneNavigator
import SwiftTerm
import TerminalKit
import Testing
import ThemeKit

@testable import OttnoTerminal

@MainActor
@Test func settingsWindowProvidesAllSectionsAndRemembersTheSelection() throws {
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
    #expect(
        SettingsSection.allCases.map(\.title) == [
            "General", "Appearance", "Keyboard", "Notifications", "Accessibility", "Navigator",
        ])
    #expect(!window.styleMask.contains(.miniaturizable))
    #expect(!window.styleMask.contains(.resizable))
    #expect(window.contentView?.bounds.width == SettingsWindowController.defaultSize.width)
    #expect(window.contentView?.bounds.height == SettingsWindowController.defaultSize.height)

    for section in SettingsSection.allCases {
        settings.model.selectedSection = section
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(window.title == section.title)
    }
    #expect(defaults.integer(forKey: SettingsModel.selectedPaneKey) == 5)
    #expect(window.title == "Navigator")
    window.close()
    #expect(delegate.settingsController().window === window)

    let reopenedDelegate = AppDelegate.forTesting(settingsDefaults: defaults)
    let reopened = reopenedDelegate.settingsController()
    defer { reopened.window?.close() }
    #expect(reopened.model.selectedSection == .navigator)
    #expect(reopened.window?.title == "Navigator")

    defaults.set(3, forKey: SettingsModel.selectedPaneKey)
    let previousVersionDelegate = AppDelegate.forTesting(settingsDefaults: defaults)
    let previousVersionSettings = previousVersionDelegate.settingsController()
    defer { previousVersionSettings.window?.close() }
    #expect(previousVersionSettings.model.selectedSection == .notifications)
    #expect(previousVersionSettings.window?.title == "Notifications")
}

@MainActor
@Test func settingsControlsSyncPreferencesMenusLivePanesAndSoundPreviews() async throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    let suite = "ai.ottno.test.settings-controls.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        defaults.removePersistentDomain(forName: suite)
    }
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
    let player = SilentSoundPlayer()
    let sounds = SoundEffects(defaults: defaults, player: player)
    defer {
        notifications.shutdown()
        sounds.shutdown()
    }
    let delegate = AppDelegate.forTesting(
        secureKeyboardEntry: secure, profileStore: store,
        commandNotifications: notifications, focusedOutputAnnouncements: focusedOutputAnnouncements,
        soundEffects: sounds, settingsDefaults: defaults)
    delegate.makeMainMenu()
    let mainMenu = try #require(application.mainMenu)
    defer {
        if application.mainMenu === mainMenu {
            application.mainMenu = previousMenu
        }
    }
    try delegate.loadProfileLibrary()
    let existing = TerminalWindowController.forTesting(navigatorDefaults: defaults)
    delegate.trackWindow(existing)
    let fresh = TerminalWindowController.forTesting(
        startInitialPane: false, navigatorDefaults: defaults)
    defer {
        existing.grid.terminateSessions()
        existing.window?.close()
        fresh.window?.close()
    }
    let settings = delegate.settingsController()
    defer { settings.window?.close() }

    // Default profile affects new windows without altering existing windows.
    settings.model.selectDefaultProfile(profile.id)
    #expect(try store.load().activeID == profile.id)
    #expect(existing.profileID == nil)
    try delegate.configureWindow(fresh)
    #expect(fresh.profileID == profile.id)
    settings.model.selectDefaultProfile(nil)
    #expect(try store.load().activeID == nil)

    // Cursor, Option-as-Meta, Bell mode, and Scrollback sync to preferences and live panes.
    let livePane = try #require(existing.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    #expect(livePane.session.terminalView.optionAsMetaKey)
    #expect(!livePane.session.terminalView.optionAsMetaKeyForFunctionalKeys)
    settings.model.updateOptionKey(.functionalKeys)
    #expect(TerminalEmulationPreferences(defaults: defaults).optionKey == .functionalKeys)
    #expect(!livePane.session.terminalView.optionAsMetaKey)
    #expect(livePane.session.terminalView.optionAsMetaKeyForFunctionalKeys)

    settings.model.updateCursorStyle(.steadyBar)
    #expect(TerminalEmulationPreferences(defaults: defaults).cursorStyle == .steadyBar)
    #expect(livePane.session.emulationSettings.cursorStyle == .steadyBar)

    settings.model.updateBellMode(.soundAndVisual)
    #expect(TerminalEmulationPreferences(defaults: defaults).bellMode == .soundAndVisual)
    #expect(livePane.session.terminalView.bellStyle == .soundAndVisual)

    settings.model.updateScrollbackLines(ScrollbackPreset.deep.lines)
    #expect(
        TerminalEmulationPreferences(defaults: defaults).scrollbackLines
            == ScrollbackPreset.deep.lines)
    #expect(existing.grid.emulationSettings.scrollbackLines == ScrollbackPreset.deep.lines)

    // Secure Keyboard Entry syncs with the app menu.
    settings.model.updateSecureKeyboard(true)
    #expect(secure.isRequested)
    #expect(defaults.bool(forKey: SecureKeyboardEntry.preferenceKey))
    #expect(secureCalls == 0)
    let secureAction = NSSelectorFromString("toggleSecureKeyboardEntry:")
    #expect(NSApp.sendAction(secureAction, to: delegate, from: nil))
    #expect(!secure.isRequested)
    #expect(!settings.model.secureKeyboard)

    // Command completion notifications sync with async permission state.
    settings.model.updateNotifications(true)
    #expect(notifications.isCheckingPermission)
    #expect(settings.model.checkingNotifications)
    for _ in 0..<200 where !notifications.isEnabled {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(notifications.isEnabled)
    #expect(settings.model.notifications)
    #expect(!settings.model.checkingNotifications)
    notifications.toggle()
    #expect(!notifications.isEnabled)
    #expect(!settings.model.notifications)

    // Sound effects master toggle, categories, volume, menu item, and preview auditioning.
    let appMenu = try #require(mainMenu.items.first?.submenu)
    let soundMenuItem = try #require(appMenu.item(withTitle: "Sound Effects"))
    #expect(delegate.validateMenuItem(soundMenuItem))
    #expect(soundMenuItem.state == .on)

    settings.model.updateSoundVolume(0.6)
    #expect(abs(SoundPreferences(defaults: defaults).volume - 0.6) < 0.001)
    settings.model.togglePreview(.needsPermission)
    #expect(sounds.previewingCue == .needsPermission)
    #expect(player.played.last?.cue == .needsPermission)
    settings.model.togglePreview(.needsPermission)
    #expect(sounds.previewingCue == nil)
    #expect(player.stops >= 2)

    settings.model.updateSoundCategory(.activity, enabled: false)
    #expect(!SoundPreferences(defaults: defaults).activityEnabled)
    #expect(!settings.model.activitySoundsEnabled)

    settings.model.updateMuteSubtleWhenFocused(false)
    #expect(!SoundPreferences(defaults: defaults).muteSubtleWhenFocused)

    settings.model.updateSoundsEnabled(false)
    #expect(!SoundPreferences(defaults: defaults).isEnabled)
    #expect(!existing.navigator.soundsEnabled)
    #expect(delegate.validateMenuItem(soundMenuItem))
    #expect(soundMenuItem.state == .off)
    existing.navigator.requestToggleSounds()
    #expect(SoundPreferences(defaults: defaults).isEnabled)
    #expect(existing.navigator.soundsEnabled)
    #expect(settings.model.soundsEnabled)

    // Accessibility output announcements.
    #expect(!settings.model.focusedOutputAnnouncements)
    settings.model.updateFocusedOutputAnnouncements(true)
    #expect(focusedOutputAnnouncements.isEnabled)
    #expect(defaults.bool(forKey: FocusedOutputAnnouncements.preferenceKey))
    settings.model.updateFocusedOutputAnnouncements(false)
    #expect(!focusedOutputAnnouncements.isEnabled)

    // Navigator density and session-file switch.
    let preferences = NavigatorPreferences(defaults: defaults)
    #expect(settings.model.navigatorReadsSessionFiles)
    settings.model.updateNavigatorReadsSessionFiles(false)
    #expect(!preferences.readsSessionFiles)
    #expect(!settings.model.navigatorReadsSessionFiles)
    settings.model.updateNavigatorReadsSessionFiles(true)
    #expect(preferences.readsSessionFiles)

    #expect(settings.model.navigatorDensity == .rich)
    settings.model.updateNavigatorDensity(.compact)
    #expect(preferences.density == .compact)
    #expect(existing.navigator.density == .compact)

    // Edit > Find submenu exposes standard NSTextFinder shortcuts for terminal scrollback search.
    let editMenu = try #require(mainMenu.item(withTitle: "Edit")?.submenu)
    let findMenu = try #require(editMenu.item(withTitle: "Find")?.submenu)
    let findShow = try #require(findMenu.item(withTitle: "Find…"))
    #expect(findShow.action == #selector(NSResponder.performTextFinderAction(_:)))
    #expect(findShow.tag == NSTextFinder.Action.showFindInterface.rawValue)
    #expect(findShow.keyEquivalent == "f")
}
