import AppKit
import Observation
import PaneNavigator
import TileLayout

/// Everything the sidebar shows for one window, derived from what each pane reports. The
/// model only reads: the grid stays the single owner of panes and their focus.
@MainActor
@Observable
final class NavigatorModel {
    private(set) var entries: [NavigatorEntry] = []
    var filter: NavigatorFilter {
        didSet {
            guard filter != oldValue else { return }
            preferences.filter = filter
        }
    }
    var density: NavigatorDensity {
        didSet {
            guard density != oldValue else { return }
            preferences.density = density
        }
    }
    /// Results the operator is looking at count as seen, so only an active window does that.
    var isWindowActive = false {
        didSet {
            guard isWindowActive != oldValue else { return }
            rebuild()
        }
    }
    var soundsEnabled = true

    @ObservationIgnored var onFocusRequested: ((PaneID) -> Void)?
    @ObservationIgnored var onCloseRequested: ((PaneID) -> Void)?
    @ObservationIgnored var onLabelsEdited: ((PaneID, String?, String?) -> Void)?
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onSoundTransitions: (([PaneSoundTransition]) -> Void)?
    @ObservationIgnored var onNewPaneRequested: (() -> Void)?
    @ObservationIgnored var onToggleSoundsRequested: (() -> Void)?
    @ObservationIgnored var onShowSettingsRequested: (() -> Void)?

    @ObservationIgnored private let preferences: NavigatorPreferences
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var panes: [NavigatorPane] = []
    @ObservationIgnored private var statuses: [PaneID: PaneStatus] = [:]
    @ObservationIgnored private var sessions: [Int32: SessionRecord] = [:]
    @ObservationIgnored private var branches: [String: BranchRecord] = [:]
    @ObservationIgnored private var defaultModeRecords: [AgentKind: DefaultModeRecord] = [:]
    @ObservationIgnored private var readers: [AgentKind: (any AgentSessionReader)?] = [:]
    @ObservationIgnored private let makeSessionReader: (AgentKind) -> (any AgentSessionReader)?
    @ObservationIgnored private let lookupDelays: [Duration]
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    private struct SessionRecord {
        var reader: any AgentSessionReader
        var location: URL?
        var details: AgentSessionDetails?
        var lastLookupAt: Date
        var lookupInFlight = true
    }

    private struct BranchRecord {
        var branch: String?
        var resolvedAt: Date
    }

    private struct DefaultModeRecord {
        var mode: AgentMode?
        var readAt: Date
    }

    private static let branchLifetime: TimeInterval = 5
    private static let defaultModeLifetime: TimeInterval = 30
    private static let pollInterval: Duration = .seconds(4)
    /// Some sessions appear only after the first prompt, so look again a few times soon after
    /// the agent starts.
    static let defaultLookupDelays: [Duration] = [
        .zero, .seconds(1), .seconds(3), .seconds(8), .seconds(20),
    ]
    /// After those, an agent that still has no session is looked up again at this pace for as
    /// long as it runs, so a prompt typed much later is still picked up.
    private static let lookupRetryInterval: TimeInterval = 15

    init(
        preferences: NavigatorPreferences, now: @escaping () -> Date = Date.init,
        lookupDelays: [Duration] = NavigatorModel.defaultLookupDelays,
        sessionReader: @escaping (AgentKind) -> (any AgentSessionReader)? = {
            $0.adapter.makeSessionReader()
        }
    ) {
        self.preferences = preferences
        self.now = now
        self.lookupDelays = lookupDelays.isEmpty ? [.zero] : lookupDelays
        makeSessionReader = sessionReader
        filter = preferences.filter
        density = preferences.density
    }

    isolated deinit {
        pollTask?.cancel()
    }

    var summary: NavigatorSummary { NavigatorSummary(entries: entries) }

    var showsFilters: Bool {
        entries.count > 1
            && entries.contains { $0.attentionLevel != .none || $0.status.phase == .working }
    }

    var effectiveFilter: NavigatorFilter { showsFilters ? filter : .all }

    var arrangement: NavigatorArrangement {
        NavigatorArrangement.make(entries: entries, filter: effectiveFilter)
    }

    var readsSessionFiles: Bool { preferences.readsSessionFiles }

    func nextNeedingAttention(after current: PaneID?) -> PaneID? {
        NavigatorArrangement.nextNeedingAttention(in: entries, after: current)
    }

    func invalidate() {
        pollTask?.cancel()
        pollTask = nil
        onFocusRequested = nil
        onCloseRequested = nil
        onLabelsEdited = nil
        onChange = nil
        onSoundTransitions = nil
        onNewPaneRequested = nil
        onToggleSoundsRequested = nil
        onShowSettingsRequested = nil
    }

    /// Takes the grid's current panes and recomputes every status.
    func update(panes: [NavigatorPane]) {
        self.panes = panes
        let live = Set(panes.compactMap { $0.signals.foregroundPID })
        sessions = sessions.filter { live.contains($0.key) }
        statuses = statuses.filter { id, _ in panes.contains { $0.id == id } }
        rebuild()
        startPollingIfNeeded()
    }

    private func rebuild() {
        let timestamp = now()
        var built: [NavigatorEntry] = []
        var soundTransitions: [PaneSoundTransition] = []
        for pane in panes {
            var signals = pane.signals
            if preferences.readsSessionFiles,
                let kind = AgentKind(
                    executable: signals.foregroundExecutable, arguments: signals.foregroundArguments
                ), let pid = signals.foregroundPID, let reader = reader(for: kind)
            {
                signals.session = sessions[pid]?.details
                ensureSessionLookup(pid: pid, reader: reader)
                signals.defaultMode = defaultMode(for: kind, reader: reader)
            }
            let previousStatus = statuses[pane.id]
            var status = PaneStatus.resolve(signals, previous: previousStatus, now: timestamp)
            let focusedInActiveWindow = isWindowActive && pane.isFocused
            if let cue = SoundCue.transition(from: previousStatus, to: status) {
                soundTransitions.append(
                    PaneSoundTransition(
                        paneID: pane.id, cue: cue, status: status,
                        isFocusedInActiveWindow: focusedInActiveWindow))
            }
            if focusedInActiveWindow, !status.acknowledged,
                status.phase == .done || status.phase == .error
            {
                status = status.marked(acknowledged: true)
            }
            statuses[pane.id] = status
            built.append(
                NavigatorEntry(
                    id: pane.id, number: pane.number, operatorName: pane.name,
                    operatorNote: pane.note, workingDirectory: pane.workingDirectory,
                    gitBranch: branch(for: pane.workingDirectory, at: timestamp),
                    status: status, isFocused: pane.isFocused))
        }
        if !soundTransitions.isEmpty {
            onSoundTransitions?(soundTransitions)
        }
        guard built != entries else { return }
        entries = built
        onChange?()
    }

    private func branch(for directory: String, at timestamp: Date) -> String? {
        if let cached = branches[directory],
            timestamp.timeIntervalSince(cached.resolvedAt) < Self.branchLifetime
        {
            return cached.branch
        }
        let resolved = GitBranchResolver.branch(forDirectory: directory)
        branches[directory] = BranchRecord(branch: resolved, resolvedAt: timestamp)
        if branches.count > 256 {
            branches = branches.filter { directories.contains($0.key) }
        }
        return resolved
    }

    private var directories: Set<String> { Set(panes.map(\.workingDirectory)) }

    private func defaultMode(for kind: AgentKind, reader: any AgentSessionReader) -> AgentMode? {
        let timestamp = now()
        if let record = defaultModeRecords[kind],
            timestamp.timeIntervalSince(record.readAt) < Self.defaultModeLifetime
        {
            return record.mode
        }
        let mode = reader.defaultMode()
        defaultModeRecords[kind] = DefaultModeRecord(mode: mode, readAt: timestamp)
        return mode
    }

    // MARK: Session files

    /// One reader per agent, made the first time a pane runs that agent. Agents without
    /// session files have none.
    private func reader(for kind: AgentKind) -> (any AgentSessionReader)? {
        if let known = readers[kind] { return known }
        let reader = makeSessionReader(kind)
        readers[kind] = reader
        return reader
    }

    private func ensureSessionLookup(pid: Int32, reader: any AgentSessionReader) {
        guard sessions[pid] == nil else { return }
        sessions[pid] = SessionRecord(
            reader: reader, location: nil, details: nil, lastLookupAt: now())
        lookUpSession(pid: pid, reader: reader, delays: lookupDelays)
    }

    private func lookUpSession(pid: Int32, reader: any AgentSessionReader, delays: [Duration]) {
        sessions[pid]?.lookupInFlight = true
        sessions[pid]?.lastLookupAt = now()
        Task { [weak self] in
            for delay in delays {
                if delay != .zero { try? await Task.sleep(for: delay) }
                if Task.isCancelled { return }
                let found = await Task.detached(priority: .utility) {
                    () -> (URL, AgentSessionDetails?)? in
                    guard let location = reader.sessionLocation(forPID: pid) else { return nil }
                    return (location, reader.details(at: location))
                }.value
                guard let self else { return }
                if let found {
                    self.receive(location: found.0, details: found.1, pid: pid)
                    return
                }
                if self.sessions[pid] == nil { return }
            }
            self?.finishLookup(pid: pid)
        }
    }

    private func finishLookup(pid: Int32) {
        sessions[pid]?.lookupInFlight = false
    }

    /// Agents still running without a session are looked up again, one attempt at a time and
    /// at most once per retry interval (measured from when the last lookup started), until
    /// their session appears or they leave the panes.
    private func retryMissingSessions() {
        guard preferences.readsSessionFiles else { return }
        let timestamp = now()
        for (pid, record) in sessions
        where record.location == nil && !record.lookupInFlight
            && timestamp.timeIntervalSince(record.lastLookupAt) >= Self.lookupRetryInterval
        {
            lookUpSession(pid: pid, reader: record.reader, delays: [.zero])
        }
    }

    private func receive(location: URL, details: AgentSessionDetails?, pid: Int32) {
        guard var record = sessions[pid] else { return }
        let latest = Self.merge(details, after: record.details)
        let changed = record.details != latest
        record.location = location
        record.details = latest
        record.lookupInFlight = false
        sessions[pid] = record
        if changed { rebuild() }
    }

    /// The first prompt is kept for the life of the agent process, so a later read that misses
    /// it (a briefly unreadable file, or a log that no longer starts with it) does not clear the
    /// intent. The mode is kept while the session stays the same and a later read does not
    /// reach the record of it, as when a long turn pushes that record past the part of the log
    /// that is read. Every other field follows the latest read.
    static func merge(
        _ read: AgentSessionDetails?, after previous: AgentSessionDetails?
    ) -> AgentSessionDetails? {
        guard let previous, previous.initialPrompt != nil || previous.mode != nil else {
            return read
        }
        var latest = read ?? AgentSessionDetails(sessionID: previous.sessionID)
        if latest.initialPrompt == nil { latest.initialPrompt = previous.initialPrompt }
        if latest.mode == nil, !latest.recordsNoMode, latest.sessionID == previous.sessionID {
            latest.mode = previous.mode
        }
        return latest
    }

    /// Mode and turn state change inside the session file while the pane is quiet, so read
    /// it again on a slow timer for panes that already have a session. A session whose files
    /// record nothing after its first prompt is not read again once that prompt is known.
    private func refreshKnownSessions() {
        guard preferences.readsSessionFiles else { return }
        for (pid, record) in sessions {
            guard let location = record.location else { continue }
            let reader = record.reader
            if !reader.followsChanges, record.details?.initialPrompt != nil { continue }
            Task { [weak self] in
                let details = await Task.detached(priority: .utility) {
                    reader.details(at: location)
                }.value
                self?.receive(location: location, details: details, pid: pid)
            }
        }
    }

    private func startPollingIfNeeded() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pollInterval)
                guard let self, !Task.isCancelled else { return }
                self.pollOnce()
            }
        }
    }

    /// One tick of the slow timer. Internal so tests can drive it without waiting.
    func pollOnce() {
        retryMissingSessions()
        refreshKnownSessions()
        rebuild()
    }

    // MARK: Actions

    func focus(_ id: PaneID) {
        onFocusRequested?(id)
    }

    func close(_ id: PaneID) {
        onCloseRequested?(id)
    }

    func setLabels(name: String?, note: String?, for id: PaneID) {
        onLabelsEdited?(id, name, note)
    }

    func requestNewPane() {
        onNewPaneRequested?()
    }

    func requestToggleSounds() {
        onToggleSoundsRequested?()
    }

    func requestSettings() {
        onShowSettingsRequested?()
    }
}
