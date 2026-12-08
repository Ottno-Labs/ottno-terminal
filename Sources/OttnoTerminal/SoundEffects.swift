import AppKit
import Foundation
import OSLog
import Observation
import PaneNavigator
import TileLayout

/// Preferences for Ottno Terminal's bundled audio cues.
struct SoundPreferences {
    static let enabledKey = "ai.ottno.terminal.sounds.enabled"
    static let urgentKey = "ai.ottno.terminal.sounds.urgent"
    static let completionKey = "ai.ottno.terminal.sounds.completion"
    static let activityKey = "ai.ottno.terminal.sounds.activity"
    static let muteFocusedSubtleKey = "ai.ottno.terminal.sounds.muteFocusedSubtle"
    static let volumeKey = "ai.ottno.terminal.sounds.volume"
    static let defaultVolume: Double = 0.85

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { bool(forKey: Self.enabledKey, defaultValue: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var urgentEnabled: Bool {
        get { bool(forKey: Self.urgentKey, defaultValue: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.urgentKey) }
    }

    var completionEnabled: Bool {
        get { bool(forKey: Self.completionKey, defaultValue: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.completionKey) }
    }

    var activityEnabled: Bool {
        get { bool(forKey: Self.activityKey, defaultValue: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.activityKey) }
    }

    var muteSubtleWhenFocused: Bool {
        get { bool(forKey: Self.muteFocusedSubtleKey, defaultValue: true) }
        nonmutating set { defaults.set(newValue, forKey: Self.muteFocusedSubtleKey) }
    }

    var volume: Double {
        get {
            guard let stored = defaults.object(forKey: Self.volumeKey) as? Double, stored.isFinite
            else { return Self.defaultVolume }
            return Self.clampVolume(stored)
        }
        nonmutating set { defaults.set(Self.clampVolume(newValue), forKey: Self.volumeKey) }
    }

    func isCategoryEnabled(_ category: SoundCategory) -> Bool {
        switch category {
        case .urgent: urgentEnabled
        case .completion: completionEnabled
        case .activity: activityEnabled
        case .bell: true
        }
    }

    static func clampVolume(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    private func bool(forKey key: String, defaultValue: Bool) -> Bool {
        defaults.object(forKey: key) == nil ? defaultValue : defaults.bool(forKey: key)
    }
}

/// Abstract audio output so tests never touch hardware audio devices.
@MainActor
protocol SoundPlaying: AnyObject {
    @discardableResult
    func play(_ cue: SoundCue, volume: Float) -> Bool
    func stop()
    func beepFallback()
}

/// Loads and plays the mastered WAV files bundled in `Contents/Resources/Sounds/`.
@MainActor
final class SystemSoundPlayer: SoundPlaying {
    private static let logger = Logger(subsystem: "ai.ottno.terminal", category: "SoundEffects")
    private var templates: [SoundCue: NSSound] = [:]
    private var activeSounds: [NSSound] = []
    private let resourceDirectory: URL?

    init(bundle: Bundle = .main, fallbackDirectory: URL? = SystemSoundPlayer.developmentSoundsURL) {
        if let bundled = bundle.resourceURL?.appendingPathComponent("Sounds", isDirectory: true),
            FileManager.default.fileExists(atPath: bundled.path)
        {
            resourceDirectory = bundled
        } else {
            resourceDirectory = fallbackDirectory
        }
    }

    static var developmentSoundsURL: URL? {
        let sourceFile = URL(fileURLWithPath: #filePath)
        let candidate =
            sourceFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/Sounds", isDirectory: true)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    func soundURL(for cue: SoundCue) -> URL? {
        guard let resourceDirectory else { return nil }
        let url = resourceDirectory.appendingPathComponent(cue.fileName)
        return FileManager.default.isReadableFile(atPath: url.path) ? url : nil
    }

    @discardableResult
    func play(_ cue: SoundCue, volume: Float) -> Bool {
        pruneFinished()
        guard let template = template(for: cue), let instance = template.copy() as? NSSound else {
            Self.logger.error("Could not load bundled sound \(cue.fileName, privacy: .public).")
            return false
        }
        instance.volume = min(max(volume, 0), 1)
        guard instance.play() else { return false }
        activeSounds.append(instance)
        return true
    }

    func stop() {
        for sound in activeSounds { sound.stop() }
        activeSounds.removeAll()
    }

    func beepFallback() {
        NSSound.beep()
    }

    private func template(for cue: SoundCue) -> NSSound? {
        if let cached = templates[cue] { return cached }
        guard let url = soundURL(for: cue), let sound = NSSound(contentsOf: url, byReference: false)
        else { return nil }
        templates[cue] = sound
        return sound
    }

    private func pruneFinished() {
        activeSounds.removeAll { !$0.isPlaying }
    }
}

/// Silent player used by `forTesting()` helpers so automated checks never make sound.
@MainActor
final class SilentSoundPlayer: SoundPlaying {
    private(set) var played: [(cue: SoundCue, volume: Float)] = []
    private(set) var beeps = 0
    private(set) var stops = 0

    @discardableResult
    func play(_ cue: SoundCue, volume: Float) -> Bool {
        played.append((cue, volume))
        return true
    }

    func stop() {
        stops += 1
    }

    func beepFallback() {
        beeps += 1
    }
}

/// Coordinates anti-fatigue cooldowns, same-tick burst coalescing, focus awareness, and previews.
@MainActor
@Observable
final class SoundEffects {
    static let cooldown: TimeInterval = 0.30
    static let bellSuppressionAfterStateCue: TimeInterval = 0.45
    static let unrestrictedPermissionGrace: Duration = .milliseconds(320)

    private(set) var previewingCue: SoundCue?

    @ObservationIgnored let preferences: SoundPreferences
    @ObservationIgnored let player: any SoundPlaying
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var lastPlayedAt: [SoundCue: TimeInterval] = [:]
    @ObservationIgnored private var lastStateCueAt: TimeInterval?
    @ObservationIgnored private var previewClearTask: Task<Void, Never>?
    @ObservationIgnored private var pendingUnrestrictedTasks: [PaneID: Task<Void, Never>] = [:]
    @ObservationIgnored var isPaneStillWaiting: ((PaneID) -> Bool)?

    init(
        defaults: UserDefaults = .standard,
        player: any SoundPlaying = SystemSoundPlayer(),
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        preferences = SoundPreferences(defaults: defaults)
        self.player = player
        self.now = now
    }

    static func forTesting(defaults: UserDefaults = .standard) -> SoundEffects {
        SoundEffects(defaults: defaults, player: SilentSoundPlayer())
    }

    isolated deinit {
        previewClearTask?.cancel()
        for task in pendingUnrestrictedTasks.values { task.cancel() }
    }

    func handleTransitions(_ transitions: [PaneSoundTransition]) {
        guard preferences.isEnabled, !transitions.isEmpty else { return }

        var immediate: [SoundCue] = []
        for transition in transitions {
            // Cancel any pending deferred check if the pane already moved out of waiting.
            if transition.status.phase != .needsInput,
                let task = pendingUnrestrictedTasks.removeValue(forKey: transition.paneID)
            {
                task.cancel()
            }
            guard
                isAllowed(transition.cue, focusedInActiveWindow: transition.isFocusedInActiveWindow)
            else { continue }

            // In Auto Accept / unrestricted modes, OpenCode briefly reports `blocked` for ~100ms
            // before auto-approving. Confirm the pane is still waiting before chiming.
            if transition.status.phase == .needsInput,
                transition.status.mode?.level == .unrestricted
            {
                scheduleUnrestrictedWaitingCue(transition)
                continue
            }
            immediate.append(transition.cue)
        }

        guard let winner = SoundCue.highestPriority(in: immediate) else { return }
        playIfCooledDown(winner, isStateCue: true)
    }

    func playBell() {
        guard preferences.isEnabled else { return }
        let timestamp = now()
        if let lastState = lastStateCueAt,
            timestamp - lastState < Self.bellSuppressionAfterStateCue
        {
            return
        }
        playIfCooledDown(.terminalBell, isStateCue: false)
    }

    func playCommandCompleted() {
        guard preferences.isEnabled, preferences.completionEnabled else { return }
        playIfCooledDown(.commandCompleted, isStateCue: true)
    }

    /// Soft boundary nudge replacing harsh `NSSound.beep()` when sound effects are on.
    func nudge() {
        if preferences.isEnabled {
            playIfCooledDown(.terminalBell, isStateCue: false)
        } else {
            player.beepFallback()
        }
    }

    func preview(_ cue: SoundCue) {
        previewClearTask?.cancel()
        player.stop()
        let volume = Float(max(preferences.volume, 0.2))
        guard player.play(cue, volume: volume) else {
            previewingCue = nil
            return
        }
        previewingCue = cue
        previewClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1400))
            guard let self, !Task.isCancelled, self.previewingCue == cue else { return }
            self.previewingCue = nil
        }
    }

    func stopPreview() {
        previewClearTask?.cancel()
        previewClearTask = nil
        previewingCue = nil
        player.stop()
    }

    func shutdown() {
        stopPreview()
        for task in pendingUnrestrictedTasks.values { task.cancel() }
        pendingUnrestrictedTasks.removeAll()
    }

    private func isAllowed(_ cue: SoundCue, focusedInActiveWindow: Bool) -> Bool {
        guard preferences.isCategoryEnabled(cue.category) else { return false }
        if focusedInActiveWindow, preferences.muteSubtleWhenFocused, cue.isSubtleFocusCue {
            return false
        }
        return true
    }

    private func scheduleUnrestrictedWaitingCue(_ transition: PaneSoundTransition) {
        pendingUnrestrictedTasks[transition.paneID]?.cancel()
        let paneID = transition.paneID
        let cue = transition.cue
        pendingUnrestrictedTasks[paneID] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.unrestrictedPermissionGrace)
            guard let self, !Task.isCancelled else { return }
            self.pendingUnrestrictedTasks[paneID] = nil
            guard self.preferences.isEnabled,
                self.preferences.isCategoryEnabled(cue.category),
                self.isPaneStillWaiting?(paneID) ?? true
            else { return }
            self.playIfCooledDown(cue, isStateCue: true)
        }
    }

    private func playIfCooledDown(_ cue: SoundCue, isStateCue: Bool) {
        let timestamp = now()
        if let last = lastPlayedAt[cue], timestamp - last < Self.cooldown {
            return
        }
        let volume = Float(preferences.volume)
        guard volume > 0 else { return }
        if player.play(cue, volume: volume) {
            lastPlayedAt[cue] = timestamp
            if isStateCue { lastStateCueAt = timestamp }
        }
    }
}
