import AppKit
import Foundation
import TerminalKit
import Testing

@testable import OttnoTerminal

private actor NotificationRecorder {
    var requests = 0
    var sent: [Int] = []
    let grantsPermission: Bool

    init(grantsPermission: Bool = true) {
        self.grantsPermission = grantsPermission
    }

    func request() -> Bool {
        requests += 1
        return grantsPermission
    }

    func deliver(_ count: Int) {
        sent.append(count)
    }
}

private final class JobSamples: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    let target: TerminalProcessTarget
    let group: TerminalProcessGroup

    init() {
        let targetID = UUID()
        target = TerminalProcessTarget(id: targetID, sessionID: 123)
        group = TerminalProcessGroup(targetID: targetID, groupID: 456)
    }

    func next() -> TerminalProcessSnapshot {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return TerminalProcessSnapshot(
            validTargets: [target.id], groups: count <= 2 ? [group] : [])
    }
}

@Test func completedJobsRespectThresholdFocusAndClosedPanes() {
    let firstTarget = UUID()
    let secondTarget = UUID()
    let first = TerminalProcessGroup(targetID: firstTarget, groupID: 11)
    let second = TerminalProcessGroup(targetID: firstTarget, groupID: 12)
    let closed = TerminalProcessGroup(targetID: secondTarget, groupID: 21)
    let targets: Set<UUID> = [firstTarget, secondTarget]
    var tracker = CommandCompletionTracker()
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: targets, groups: [first, second, closed]),
            at: 0, appIsActive: false) == 0)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: targets, groups: [first, second, closed]),
            at: 10, appIsActive: false) == 0)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: [second]),
            at: 11, appIsActive: false) == 1)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: []),
            at: 12, appIsActive: true) == 0)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: []),
            at: 20, appIsActive: false) == 0)

    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: [first]),
            at: 21, appIsActive: false) == 0)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: [first]),
            at: 30, appIsActive: false) == 0)
    #expect(
        tracker.update(
            TerminalProcessSnapshot(validTargets: [firstTarget], groups: []),
            at: 31, appIsActive: false) == 0)
}

@MainActor
@Test func notificationOptInAndThresholdDoNotRequestSystemPermissionInTests() async throws {
    let suite = "ai.ottno.test.notifications.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let recorder = NotificationRecorder()
    let service = CommandNotifications(
        defaults: defaults, requestPermission: { await recorder.request() },
        checkPermission: { true },
        sample: { _ in TerminalProcessSnapshot(validTargets: [], groups: []) },
        deliver: { await recorder.deliver($0) })
    defer { service.shutdown() }
    service.appIsActive = { false }
    service.externalCommandFinished(after: 60)
    #expect(await recorder.requests == 0)
    #expect(await recorder.sent.isEmpty)
    service.toggle()
    for _ in 0..<200 where !service.isEnabled {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(service.isEnabled)
    #expect(defaults.bool(forKey: CommandNotifications.preferenceKey))
    #expect(await recorder.requests == 1)
    service.externalCommandFinished(after: 9.9)
    service.externalCommandFinished(after: 10)
    for _ in 0..<200 {
        if await recorder.sent.count == 1 { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(await recorder.sent == [1])
    service.appIsActive = { true }
    service.externalCommandFinished(after: 60)
    service.shutdown()
    service.appIsActive = { false }
    service.externalCommandFinished(after: 60)
    service.toggle()
    service.externalCommandFinished(after: 60)
    try await Task.sleep(for: .milliseconds(50))
    #expect(!service.isEnabled)
    #expect(!defaults.bool(forKey: CommandNotifications.preferenceKey))
    #expect(await recorder.sent == [1])
}

@MainActor
@Test func deniedNotificationPermissionAndInspectionErrorsDisableTheFeature() async throws {
    let suite = "ai.ottno.test.notifications-errors.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let recorder = NotificationRecorder(grantsPermission: false)
    var failures: [CommandNotificationFailure] = []
    let denied = CommandNotifications(
        defaults: defaults, requestPermission: { await recorder.request() },
        checkPermission: { false },
        sample: { _ in TerminalProcessSnapshot(validTargets: [], groups: []) },
        deliver: { await recorder.deliver($0) })
    denied.onFailure = { failures.append($0) }
    denied.toggle()
    for _ in 0..<200 where failures.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(failures == [.denied])
    #expect(!denied.isEnabled)
    #expect(!defaults.bool(forKey: CommandNotifications.preferenceKey))
    denied.shutdown()

    let unavailable = CommandNotifications(
        defaults: defaults, requestPermission: { true }, checkPermission: { true },
        sample: { _ in throw TerminalProcessInspectionError.unavailable },
        deliver: { await recorder.deliver($0) })
    unavailable.onFailure = { failures.append($0) }
    unavailable.toggle()
    for _ in 0..<200 where failures.count < 2 {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(failures == [.denied, .inspection])
    #expect(!unavailable.isEnabled)
    #expect(!defaults.bool(forKey: CommandNotifications.preferenceKey))
    unavailable.shutdown()
}

@MainActor
@Test func sampledBackgroundJobProducesACompletionNotification() async throws {
    let suite = "ai.ottno.test.notifications-sampling.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let recorder = NotificationRecorder()
    let samples = JobSamples()
    let service = CommandNotifications(
        defaults: defaults, requestPermission: { true }, checkPermission: { true },
        sample: { _ in samples.next() }, deliver: { await recorder.deliver($0) })
    defer { service.shutdown() }
    var clockReads = 0
    service.targets = { [samples.target] }
    service.uptime = {
        defer { clockReads += 1 }
        return clockReads == 0 ? 0 : clockReads == 1 ? 10 : 11
    }
    service.appIsActive = { false }
    service.toggle()
    for _ in 0..<1000 {
        if await recorder.sent == [1] { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(await recorder.sent == [1])
}

@MainActor
@Test func notificationMenuReflectsThePreference() async throws {
    let application = NSApplication.shared
    let oldMenu = application.mainMenu
    let suite = "ai.ottno.test.notification-menu.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        application.mainMenu = oldMenu
        defaults.removePersistentDomain(forName: suite)
    }
    let service = CommandNotifications(
        defaults: defaults, requestPermission: { true }, checkPermission: { true },
        sample: { _ in TerminalProcessSnapshot(validTargets: [], groups: []) },
        deliver: { _ in })
    defer { service.shutdown() }
    let delegate = AppDelegate.forTesting(commandNotifications: service)
    delegate.makeMainMenu()
    let menu = try #require(application.mainMenu?.items.first?.submenu)
    let item = try #require(menu.item(withTitle: "Command Completion Notifications"))
    #expect(delegate.validateMenuItem(item))
    #expect(item.state == .off)
    service.toggle()
    for _ in 0..<200 where !service.isEnabled {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(delegate.validateMenuItem(item))
    #expect(item.state == .on)
}

@MainActor
@Test func directCommandExitReportsItsRunningTime() async throws {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(launch: .commandFile("/usr/bin/true"))
    let window = try #require(controller.window)
    defer { window.close() }
    var duration: TimeInterval?
    controller.grid.onExternalCommandFinished = { duration = $0 }
    for _ in 0..<200 where duration == nil {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(duration != nil)
    #expect(duration.map { $0 >= 0 } == true)
}
