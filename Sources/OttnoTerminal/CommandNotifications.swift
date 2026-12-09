import AppKit
import Foundation
import OSLog
import PaneNavigator
import TerminalKit
import UserNotifications

struct CommandCompletionTracker {
    private struct Observation {
        let start: TimeInterval
        var lastSeen: TimeInterval
    }

    private var observations: [TerminalProcessGroup: Observation] = [:]

    mutating func update(
        _ snapshot: TerminalProcessSnapshot, at time: TimeInterval, appIsActive: Bool
    ) -> Int {
        let completed = observations.filter { group, observation in
            snapshot.validTargets.contains(group.targetID)
                && !snapshot.groups.contains(group)
                && observation.lastSeen - observation.start >= CommandNotifications.minimumDuration
        }.count
        observations = observations.filter { snapshot.groups.contains($0.key) }
        for group in snapshot.groups {
            if observations[group] == nil {
                observations[group] = Observation(start: time, lastSeen: time)
            } else {
                observations[group]?.lastSeen = time
            }
        }
        return appIsActive ? 0 : completed
    }

    mutating func reset() {
        observations.removeAll()
    }
}

enum CommandNotificationFailure: Equatable {
    case denied
    case authorization
    case inspection
    case delivery
}

private final class SoundDeliveryFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = true

    func set(_ value: Bool) {
        lock.withLock { enabled = value }
    }

    func get() -> Bool {
        lock.withLock { enabled }
    }
}

@MainActor
final class CommandNotifications {
    static let preferenceKey = "commandCompletionNotifications"
    nonisolated static let minimumDuration: TimeInterval = 10
    private static let logger = Logger(
        subsystem: "ai.ottno.terminal", category: "CommandNotifications")

    private let defaults: UserDefaults
    private let soundFlag: SoundDeliveryFlag
    private let requestPermission: @Sendable () async throws -> Bool
    private let checkPermission: @Sendable () async -> Bool
    private let sample: @Sendable (Set<TerminalProcessTarget>) throws -> TerminalProcessSnapshot
    private let deliver: @Sendable (Int) async throws -> Void
    private var authorizationTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var tracker = CommandCompletionTracker()
    private(set) var isEnabled: Bool
    private(set) var isCheckingPermission = false
    var targets: () -> Set<TerminalProcessTarget> = { [] }
    var appIsActive: () -> Bool = { NSApp.isActive }
    var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var onFailure: ((CommandNotificationFailure) -> Void)?
    var onStateChanged: (() -> Void)?

    init(
        defaults: UserDefaults = .standard,
        requestPermission: @escaping @Sendable () async throws -> Bool = {
            try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound])
        },
        checkPermission: @escaping @Sendable () async -> Bool = {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            return settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
        },
        sample: @escaping @Sendable (Set<TerminalProcessTarget>) throws -> TerminalProcessSnapshot =
            TerminalProcessMonitor.sample,
        deliver: (@Sendable (Int) async throws -> Void)? = nil
    ) {
        let flag = SoundDeliveryFlag()
        self.soundFlag = flag
        self.defaults = defaults
        self.requestPermission = requestPermission
        self.checkPermission = checkPermission
        self.sample = sample
        self.deliver =
            deliver ?? { @Sendable count in
                let content = UNMutableNotificationContent()
                content.title = count == 1 ? "Command completed" : "Commands completed"
                content.body =
                    count == 1
                    ? "A long-running command finished."
                    : "\(count) long-running commands finished."
                if flag.get() {
                    content.sound = UNNotificationSound(
                        named: UNNotificationSoundName(SoundCue.commandCompleted.fileName))
                }
                let request = UNNotificationRequest(
                    identifier: UUID().uuidString, content: content, trigger: nil)
                try await UNUserNotificationCenter.current().add(request)
            }
        isEnabled = defaults.bool(forKey: Self.preferenceKey)
    }

    func start() {
        guard isEnabled, !isCheckingPermission, monitorTask == nil else { return }
        checkAuthorization(prompt: false)
    }

    func toggle() {
        guard !isCheckingPermission else { return }
        if isEnabled {
            disable()
        } else {
            checkAuthorization(prompt: true)
        }
    }

    func externalCommandFinished(after duration: TimeInterval) {
        guard isEnabled, monitorTask != nil, !isCheckingPermission, !appIsActive(),
            duration >= Self.minimumDuration
        else { return }
        let expectedGeneration = generation
        Task { @MainActor [weak self] in
            guard let self, self.isEnabled, self.generation == expectedGeneration else { return }
            await self.send(count: 1, generation: expectedGeneration)
        }
    }

    func shutdown() {
        generation &+= 1
        authorizationTask?.cancel()
        monitorTask?.cancel()
        authorizationTask = nil
        monitorTask = nil
        isCheckingPermission = false
        tracker.reset()
        onStateChanged?()
    }

    private func checkAuthorization(prompt: Bool) {
        isCheckingPermission = true
        onStateChanged?()
        let expectedGeneration = generation
        authorizationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let granted: Bool
                if prompt {
                    granted = try await self.requestPermission()
                } else {
                    granted = await self.checkPermission()
                }
                guard !Task.isCancelled, self.generation == expectedGeneration else { return }
                self.isCheckingPermission = false
                self.authorizationTask = nil
                guard granted else {
                    self.fail(.denied)
                    return
                }
                self.isEnabled = true
                self.defaults.set(true, forKey: Self.preferenceKey)
                self.startMonitoring()
                self.onStateChanged?()
            } catch {
                guard !Task.isCancelled, self.generation == expectedGeneration else { return }
                Self.logger.error("Could not check notification authorization.")
                self.fail(.authorization)
            }
        }
    }

    private func startMonitoring() {
        tracker.reset()
        let expectedGeneration = generation
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.isEnabled, self.generation == expectedGeneration else {
                    return
                }
                let targets = self.targets()
                let sample = self.sample
                do {
                    let snapshot = try await Task.detached(priority: .utility) {
                        try sample(targets)
                    }.value
                    guard !Task.isCancelled, self.isEnabled,
                        self.generation == expectedGeneration
                    else { return }
                    let stillOpen = Set(self.targets().map(\.id))
                    let validTargets = snapshot.validTargets.intersection(stillOpen)
                    let current = TerminalProcessSnapshot(
                        validTargets: validTargets,
                        groups: snapshot.groups.filter { validTargets.contains($0.targetID) })
                    let completed = self.tracker.update(
                        current, at: self.uptime(),
                        appIsActive: self.appIsActive())
                    if completed > 0 {
                        await self.send(count: completed, generation: expectedGeneration)
                    }
                    try await Task.sleep(for: .seconds(1))
                } catch is CancellationError {
                    return
                } catch {
                    guard self.isEnabled, self.generation == expectedGeneration else { return }
                    Self.logger.error("Could not inspect terminal command processes.")
                    self.fail(.inspection)
                    return
                }
            }
        }
    }

    private func send(count: Int, generation expectedGeneration: UInt64) async {
        let soundPrefs = SoundPreferences(defaults: defaults)
        soundFlag.set(soundPrefs.isEnabled && soundPrefs.completionEnabled)
        do {
            try await deliver(count)
        } catch {
            guard !Task.isCancelled, isEnabled, generation == expectedGeneration else { return }
            Self.logger.error("Could not deliver a command completion notification.")
            fail(.delivery)
        }
    }

    private func disable() {
        isEnabled = false
        defaults.set(false, forKey: Self.preferenceKey)
        shutdown()
    }

    private func fail(_ failure: CommandNotificationFailure) {
        disable()
        onFailure?(failure)
    }
}
