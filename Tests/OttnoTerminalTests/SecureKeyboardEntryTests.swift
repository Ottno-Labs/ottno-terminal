import AppKit
import Testing

@testable import OttnoTerminal

@MainActor
@Test func secureKeyboardPreferencePersistsAndPairsCallsWithFocus() throws {
    let suite = "ai.ottno.test.secure-keyboard.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var enables = 0
    var disables = 0
    let entry = SecureKeyboardEntry(
        defaults: defaults,
        enableInput: {
            enables += 1
            return 0
        },
        disableInput: {
            disables += 1
            return 0
        })

    #expect(!entry.isRequested && !entry.isEngaged)
    entry.toggle()
    #expect(entry.isRequested && !entry.isEngaged)
    #expect(enables == 0 && disables == 0)
    let restored = SecureKeyboardEntry(
        defaults: defaults, enableInput: { 0 }, disableInput: { 0 })
    #expect(restored.isRequested && !restored.isEngaged)

    entry.setEligible(true)
    entry.setEligible(true)
    #expect(entry.isEngaged && enables == 1)
    entry.setEligible(false)
    entry.setEligible(false)
    #expect(entry.isRequested && !entry.isEngaged && disables == 1)
    entry.setEligible(true)
    #expect(entry.isEngaged && enables == 2)
    entry.toggle()
    #expect(!entry.isRequested && !entry.isEngaged && disables == 2)
    #expect(!defaults.bool(forKey: SecureKeyboardEntry.preferenceKey))

    entry.toggle()
    entry.shutdown()
    #expect(entry.isRequested && !entry.isEngaged)
    #expect(enables == 3 && disables == 3)
    #expect(defaults.bool(forKey: SecureKeyboardEntry.preferenceKey))
}

@MainActor
@Test func secureKeyboardEnableFailureDoesNotLeaveAFalseCheckedState() throws {
    let suite = "ai.ottno.test.secure-keyboard.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: SecureKeyboardEntry.preferenceKey)
    var calls = 0
    var failures: [SecureKeyboardFailure] = []
    let entry = SecureKeyboardEntry(
        defaults: defaults,
        enableInput: {
            calls += 1
            return calls == 1 ? -50 : 0
        },
        disableInput: { 0 })
    entry.onFailure = { failures.append($0) }

    entry.setEligible(true)
    #expect(!entry.isRequested && !entry.isEngaged)
    #expect(!defaults.bool(forKey: SecureKeyboardEntry.preferenceKey))
    #expect(failures == [SecureKeyboardFailure(operation: .enable, status: -50)])
    entry.toggle()
    #expect(entry.isRequested && entry.isEngaged)
    #expect(calls == 2)
    entry.shutdown()
}

@MainActor
@Test func secureKeyboardDisableFailureRetainsStateAndCanBeRetried() throws {
    let suite = "ai.ottno.test.secure-keyboard.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var enables = 0
    var disables = 0
    var failures: [SecureKeyboardFailure] = []
    let entry = SecureKeyboardEntry(
        defaults: defaults,
        enableInput: {
            enables += 1
            return 0
        },
        disableInput: {
            disables += 1
            if disables == 1 { return -51 }
            if disables == 3 { return -52 }
            return 0
        })
    entry.onFailure = { failures.append($0) }

    entry.setEligible(true)
    entry.toggle()
    entry.toggle()
    #expect(entry.isRequested && entry.isEngaged)
    #expect(failures == [SecureKeyboardFailure(operation: .disable, status: -51)])
    entry.setEligible(false)
    #expect(entry.isRequested && !entry.isEngaged && disables == 2)
    entry.setEligible(true)
    #expect(entry.isEngaged && enables == 2)
    entry.setEligible(false)
    #expect(entry.isRequested && entry.isEngaged && disables == 3)
    #expect(failures.last == SecureKeyboardFailure(operation: .disable, status: -52))
    entry.setEligible(true)
    #expect(entry.isEngaged && enables == 2)
    entry.shutdown()
    #expect(entry.isRequested && !entry.isEngaged && disables == 4)
}

@MainActor
@Test func appLifecycleReleasesSecureKeyboardInputWithoutChangingThePreference() throws {
    _ = NSApplication.shared
    let suite = "ai.ottno.test.secure-keyboard.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var enables = 0
    var disables = 0
    let entry = SecureKeyboardEntry(
        defaults: defaults,
        enableInput: {
            enables += 1
            return 0
        },
        disableInput: {
            disables += 1
            return 0
        })
    let delegate = AppDelegate.forTesting(secureKeyboardEntry: entry)

    entry.setEligible(true)
    entry.toggle()
    delegate.applicationDidResignActive(
        Notification(name: NSApplication.didResignActiveNotification))
    #expect(entry.isRequested && !entry.isEngaged)
    #expect(enables == 1 && disables == 1)
    entry.setEligible(true)
    delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(entry.isRequested && !entry.isEngaged)
    #expect(enables == 2 && disables == 2)
}

@MainActor
@Test func secureKeyboardMenuShowsTheSavedPreference() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    let suite = "ai.ottno.test.secure-keyboard.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        application.mainMenu = previousMenu
        defaults.removePersistentDomain(forName: suite)
    }
    let entry = SecureKeyboardEntry(defaults: defaults, enableInput: { 0 }, disableInput: { 0 })
    let delegate = AppDelegate.forTesting(secureKeyboardEntry: entry)
    delegate.makeMainMenu()
    let menu = try #require(application.mainMenu?.items.first?.submenu)
    let item = try #require(menu.item(withTitle: "Secure Keyboard Entry"))
    #expect(item.action == NSSelectorFromString("toggleSecureKeyboardEntry:"))
    #expect(delegate.validateMenuItem(item))
    #expect(item.state == .off)
    entry.toggle()
    #expect(delegate.validateMenuItem(item))
    #expect(item.state == .on)
    entry.toggle()
    #expect(delegate.validateMenuItem(item))
    #expect(item.state == .off)
}

@MainActor
@Test func secureKeyboardFocusRequiresATerminalResponder() throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer {
        controller.grid.terminateSessions()
        window.close()
    }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    #expect(controller.grid.containsTerminalResponder(pane.session.terminalView))
    #expect(!controller.grid.containsTerminalResponder(pane.header))
    #expect(!controller.grid.containsTerminalResponder(nil))
    var focusChanges: [Bool] = []
    controller.onKeyboardFocusChanged = {
        focusChanges.append(controller.grid.containsTerminalResponder(window.firstResponder))
    }
    #expect(window.makeFirstResponder(pane.session.terminalView))
    #expect(window.makeFirstResponder(nil))
    #expect(focusChanges == [true, false])
}
