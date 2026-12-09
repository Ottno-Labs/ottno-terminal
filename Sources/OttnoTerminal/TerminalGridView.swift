import AppKit
import OSLog
import PaneNavigator
import TerminalKit
import ThemeKit
import TileLayout
import Workspace

/// One pane as the navigator sees it.
struct NavigatorPane: Equatable {
    var id: PaneID
    var number: Int
    var workingDirectory: String
    var name: String?
    var note: String?
    var isFocused: Bool
    var signals: PaneSignals
}

@MainActor
final class PaneHeaderView: NSView, NSDraggingSource {
    static let pasteboardType = NSPasteboard.PasteboardType("ai.ottno.terminal.pane")
    let paneID: PaneID
    var onFocus: (() -> Void)?
    private var mouseDownEvent: NSEvent?

    init(paneID: PaneID, paneNumber: Int) {
        self.paneID = paneID
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Pane \(paneNumber) header")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else {
            return nil
        }
        return hit is NSButton ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        onFocus?()
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else {
            return
        }
        let distance = hypot(
            event.locationInWindow.x - start.locationInWindow.x,
            event.locationInWindow.y - start.locationInWindow.y
        )
        guard distance >= 3 else {
            return
        }
        mouseDownEvent = nil
        guard !bounds.isEmpty, let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else {
            NSSound.beep()
            return
        }
        cacheDisplay(in: bounds, to: bitmap)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(bitmap)
        let item = NSPasteboardItem()
        guard item.setString("pane", forType: Self.pasteboardType) else {
            NSSound.beep()
            return
        }
        let draggingItem = NSDraggingItem(pasteboardWriter: item)
        draggingItem.setDraggingFrame(bounds, contents: image)
        let session = beginDraggingSession(with: [draggingItem], event: start, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
}

@MainActor
final class TerminalPaneView: NSView {
    let pane: WorkspacePane
    let session: PaneSession
    var onClose: ((PaneID) -> Void)?
    var onFocus: ((PaneID) -> Void)?
    var onDirectoryChanged: ((String) -> Void)?
    var onTitleChanged: ((PaneID) -> Void)?
    static let headerHeight: CGFloat = 22
    private var contextTitle: String?

    let header: PaneHeaderView
    private let titleLabel = NSTextField(labelWithString: "")
    private let agentChip = PaneAgentChipView()
    private let statusChip = PaneStatusChipView()
    private let closeButton = NSButton(title: "", target: nil, action: nil)
    private let headerSeparator = NSBox()
    private var isFocused = false
    private var isDropTarget = false
    private(set) var navigatorStatus: PaneStatus?

    init(pane: WorkspacePane, session: PaneSession) {
        self.pane = pane
        self.session = session
        header = PaneHeaderView(paneID: pane.id, paneNumber: pane.number)
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor

        header.wantsLayer = true
        header.onFocus = { [weak self] in
            guard let self else { return }
            self.onFocus?(self.pane.id)
        }
        addSubview(header)

        titleLabel.stringValue = session.title
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.setAccessibilityLabel("Pane title")
        titleLabel.cell?.setAccessibilityLabel("Pane title")
        header.addSubview(titleLabel)
        header.addSubview(agentChip)
        header.addSubview(statusChip)
        closeButton.target = self
        closeButton.action = #selector(closePressed)
        closeButton.bezelStyle = .recessed
        closeButton.isBordered = true
        closeButton.showsBorderOnlyWhileMouseInside = true
        closeButton.image = NSImage(
            systemSymbolName: "xmark", accessibilityDescription: "Close pane \(pane.number)"
        )?.withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .tertiaryLabelColor
        closeButton.toolTip = "Close pane \(pane.number)"
        closeButton.setAccessibilityLabel("Close pane \(pane.number)")
        closeButton.cell?.setAccessibilityLabel("Close pane \(pane.number)")
        header.addSubview(closeButton)

        headerSeparator.boxType = .custom
        headerSeparator.titlePosition = .noTitle
        headerSeparator.borderWidth = 0
        headerSeparator.fillColor = .separatorColor
        headerSeparator.setAccessibilityElement(false)
        header.addSubview(headerSeparator)

        session.terminalView.setAccessibilityLabel("Terminal pane \(pane.number)")
        addSubview(session.terminalView)
        session.onTitleChanged = { [weak self] title in
            guard let self else { return }
            self.titleLabel.stringValue = self.contextTitle ?? title
            self.onTitleChanged?(self.pane.id)
        }
        session.onDirectoryChanged = { [weak self] directory in
            self?.onDirectoryChanged?(directory)
        }
        session.start()

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Pane \(pane.number)")
        updateChromeColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    override func layout() {
        super.layout()
        let headerHeight = header.isHidden ? 0 : min(Self.headerHeight, bounds.height)
        header.frame = CGRect(
            x: 0, y: bounds.height - headerHeight, width: bounds.width, height: headerHeight)
        headerSeparator.frame = CGRect(
            x: 0, y: 0, width: bounds.width, height: min(headerHeight, isFocused ? 2 : 1))
        let closeSize = min(20, max(0, headerHeight - 2))
        closeButton.frame = CGRect(
            x: max(0, bounds.width - closeSize - 4),
            y: (headerHeight - closeSize) / 2,
            width: closeSize,
            height: closeSize
        )
        titleLabel.sizeToFit()
        let titleHeight = min(titleLabel.frame.height, max(0, headerHeight - 4))
        let titleX: CGFloat = 8
        var titleRight = closeButton.frame.minX - 4
        agentChip.isHidden = true
        statusChip.isHidden = true
        if statusChip.style != nil, bounds.width > 0 {
            titleRight = layoutHeaderChips(
                right: titleRight, room: titleRight - titleX - 70, headerHeight: headerHeight)
        }
        titleLabel.frame = CGRect(
            x: titleX,
            y: (headerHeight - titleHeight) / 2,
            width: max(0, titleRight - titleX),
            height: titleHeight
        )
        session.terminalView.frame = CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: max(0, bounds.height - headerHeight)
        )
    }

    /// Places the state chip and then the agent chip leftward from `right`, using at most `room`.
    /// Words give way before chips do: the agent's words go first, then the state's, then the
    /// agent chip, then the state chip. Returns where the title must end.
    private func layoutHeaderChips(right: CGFloat, room: CGFloat, headerHeight: CGFloat)
        -> CGFloat
    {
        let gap: CGFloat = 6
        // Whether each chip shows only its glyphs; nil hides it.
        let choices: [(agent: Bool?, status: Bool?)] =
            agentChip.style == nil
            ? [(nil, false), (nil, true)]
            : [(false, false), (true, false), (true, true), (nil, true)]
        func width(of chip: PaneHeaderChipView, compact: Bool?) -> CGFloat {
            guard let compact else { return 0 }
            return (compact ? chip.compactWidth : chip.fullWidth) + gap
        }
        guard
            let choice = choices.first(where: {
                width(of: agentChip, compact: $0.agent)
                    + width(of: statusChip, compact: $0.status) <= room
            })
        else { return right }
        let chipHeight = min(PaneHeaderChipView.height, max(0, headerHeight - 4))
        var right = right
        let placements: [(PaneHeaderChipView, Bool?)] = [
            (statusChip, choice.status), (agentChip, choice.agent),
        ]
        for case (let chip, let compact?) in placements {
            chip.setCompact(compact)
            let chipWidth = compact ? chip.compactWidth : chip.fullWidth
            chip.frame = CGRect(
                x: right - chipWidth, y: (headerHeight - chipHeight) / 2, width: chipWidth,
                height: chipHeight)
            chip.isHidden = false
            right = chip.frame.minX - gap
        }
        return right
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateChromeColors()
    }

    func setFocused(_ focused: Bool) {
        guard isFocused != focused else { return }
        isFocused = focused
        headerSeparator.fillColor = focused ? .controlAccentColor : .separatorColor
        updateChromeColors()
        titleLabel.font = .systemFont(ofSize: 12, weight: focused ? .semibold : .regular)
        closeButton.contentTintColor = focused ? .secondaryLabelColor : .tertiaryLabelColor
        updateAccessibilityLabel()
        needsLayout = true
    }

    func setHeaderVisible(_ visible: Bool) {
        guard header.isHidden == visible else { return }
        header.isHidden = !visible
        updateChromeColors()
        needsLayout = true
    }

    func setNavigatorEntry(_ entry: NavigatorEntry) {
        contextTitle =
            entry.operatorName ?? entry.operatorNote
            ?? (entry.status.agent != nil ? entry.projectTitle : nil)
        let title = contextTitle ?? session.title
        if titleLabel.stringValue != title { titleLabel.stringValue = title }
        setNavigatorStatus(entry.status)
    }

    func setNavigatorStatus(_ status: PaneStatus?) {
        let agentStatus = status?.agent == nil ? nil : status
        guard agentStatus != navigatorStatus else { return }
        navigatorStatus = agentStatus
        agentChip.configure(status: agentStatus)
        statusChip.configure(status: agentStatus)
        updateChromeColors()
        updateAccessibilityLabel()
        needsLayout = true
    }

    private func updateAccessibilityLabel() {
        var parts = ["Pane \(pane.number)"]
        if isFocused { parts.append("focused") }
        if let status = navigatorStatus {
            if let agent = status.agentDetail { parts.append(agent) }
            parts.append(PaneStatusStyle(status).title)
        }
        setAccessibilityLabel(parts.joined(separator: ", "))
    }

    func setDropTarget(_ target: Bool) {
        isDropTarget = target
        updateChromeColors()
    }

    private var attentionTint: NSColor? {
        switch navigatorStatus?.attentionLevel {
        case .urgent: .systemOrange
        case .review: .systemGreen
        default: nil
        }
    }

    private func updateChromeColors() {
        let ring = !isDropTarget && !isFocused ? attentionTint : nil
        let accented = isFocused && !header.isHidden
        layer?.borderWidth = isDropTarget ? 4 : (accented ? 3 : (ring != nil ? 2 : 1))
        effectiveAppearance.performAsCurrentDrawingAppearance {
            header.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            titleLabel.textColor =
                isFocused ? .labelColor : NSColor.labelColor.withAlphaComponent(0.82)
            layer?.borderColor =
                isDropTarget || accented
                ? NSColor.controlAccentColor.cgColor
                : (ring ?? NSColor.separatorColor).cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        onFocus?(pane.id)
        super.mouseDown(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        session.terminalView.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        session.terminalView.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        session.terminalView.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        session.terminalView.performDragOperation(sender)
    }

    @objc private func closePressed() {
        onClose?(pane.id)
    }
}

@MainActor
final class TileDividerView: NSView {
    let divider: TileDivider
    var onMove: ((Double) -> Bool)?
    var onBalance: (() -> Bool)?
    private var adjacentPanes: [PaneID] = []
    private var dragOffset: CGFloat?
    private var step: Double = 1

    private var isVertical: Bool {
        if case .column = divider { return true }
        return false
    }

    init(divider: TileDivider) {
        self.divider = divider
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityOrientation(isVertical ? .vertical : .horizontal)
        setAccessibilityHelp("Use the arrow keys to move the divider, or press to balance.")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func configure(
        frame: CGRect,
        adjacentPanes: [PaneID],
        label: String,
        value: Double,
        step: Double
    ) {
        if self.adjacentPanes != adjacentPanes {
            dragOffset = nil
        }
        self.adjacentPanes = adjacentPanes
        self.frame = frame
        self.step = step
        setAccessibilityLabel(label)
        setAccessibilityValue(value)
        window?.invalidateCursorRects(for: self)
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: isVertical ? .columnResize : .rowResize)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        let line =
            isVertical
            ? CGRect(x: bounds.midX - 0.5, y: 0, width: 1, height: bounds.height)
            : CGRect(x: 0, y: bounds.midY - 0.5, width: bounds.width, height: 1)
        line.fill()
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let superview else { return }
        if event.clickCount > 1 {
            dragOffset = nil
            if onBalance?() != true { NSSound.beep() }
            return
        }
        let location = superview.convert(event.locationInWindow, from: nil)
        dragOffset = isVertical ? location.x - frame.midX : location.y - frame.midY
    }

    override func mouseDragged(with event: NSEvent) {
        guard let superview, let dragOffset else { return }
        let location = superview.convert(event.locationInWindow, from: nil)
        let target = isVertical ? location.x : location.y
        let current = isVertical ? frame.midX : frame.midY
        _ = onMove?(Double(target - dragOffset - current))
    }

    override func mouseUp(with event: NSEvent) {
        dragOffset = nil
    }

    override func keyDown(with event: NSEvent) {
        guard let character = event.charactersIgnoringModifiers?.unicodeScalars.first else {
            super.keyDown(with: event)
            return
        }
        let delta: Double
        switch Int(character.value) {
        case NSLeftArrowFunctionKey where isVertical,
            NSDownArrowFunctionKey where !isVertical:
            delta = -step
        case NSRightArrowFunctionKey where isVertical,
            NSUpArrowFunctionKey where !isVertical:
            delta = step
        default:
            super.keyDown(with: event)
            return
        }
        if onMove?(delta) != true { NSSound.beep() }
    }

    override func accessibilityPerformIncrement() -> Bool {
        onMove?(isVertical ? step : -step) == true
    }

    override func accessibilityPerformDecrement() -> Bool {
        onMove?(isVertical ? -step : step) == true
    }

    override func accessibilityPerformPress() -> Bool {
        onBalance?() == true
    }
}

@MainActor
final class TerminalGridView: NSView {
    private static let logger = Logger(subsystem: "ai.ottno.terminal", category: "TerminalGrid")
    static let minimumFontSize: CGFloat = 10
    static let maximumFontSize: CGFloat = 72

    var onOverflow: ((String) -> Bool)?
    var onConfirmClose: ((Int, PaneCloseRisk, @escaping (Bool) -> Void) -> Void)?
    var onWorkspaceChanged: (() -> Void)?
    var onWindowTitleChanged: (() -> Void)?
    var onPaneGeometryChanged: (() -> Void)?
    var onExternalCommandFinished: ((TimeInterval) -> Void)?
    var onTerminalBell: (() -> Void)?
    var onSoftNudge: () -> Void = { NSSound.beep() }
    /// A pane's process, title or reported agent status changed.
    var onNavigatorChanged: (() -> Void)?
    /// What new panes' processes inherit; nil means the app's own environment.
    var sessionEnvironment: [String: String]?
    private(set) var emulationSettings = TerminalEmulationSettings()
    private(set) var terminalFont = NSFont.monospacedSystemFont(
        ofSize: NSFont.systemFontSize, weight: .regular)
    private(set) var terminalTheme: TerminalTheme?
    var terminalBackgroundOpacity: CGFloat = 1 {
        didSet {
            guard terminalBackgroundOpacity != oldValue else { return }
            for pane in paneViews.values {
                pane.session.setBackgroundOpacity(terminalBackgroundOpacity)
            }
        }
    }
    var allowsTerminalClipboardWrites = false {
        didSet {
            for pane in paneViews.values {
                pane.session.allowsTerminalClipboardWrites = allowsTerminalClipboardWrites
            }
        }
    }

    private var workspace = Workspace()
    private var paneViews: [PaneID: TerminalPaneView] = [:]
    private var dividerViews: [TileDivider: TileDividerView] = [:]
    private var dropTarget: PaneID?
    private var accessibilityChildIdentities: [ObjectIdentifier] = []

    private struct TerminalGeometry {
        var cellWidth: CGFloat
        var cellHeight: CGFloat
        var scrollerWidth: CGFloat
    }

    private enum PaneFit {
        case fits
        case overflow
        case unavailable
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([PaneHeaderView.pasteboardType])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Terminal pane grid")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func addPane(workingDirectory: String? = nil, launch: PaneLaunch = .loginShell) {
        let cwd =
            workingDirectory
            ?? workspace.focusedPane.flatMap { paneViews[$0]?.session.refreshWorkingDirectory() }
            ?? FileManager.default.homeDirectoryForCurrentUser.path
        let session: PaneSession
        do {
            session = try makeSession(workingDirectory: cwd, launch: launch)
        } catch {
            Self.logger.error("Could not apply the saved theme to a new pane.")
            NSSound.beep()
            return
        }
        let layoutMetrics = metrics(forPaneCount: workspace.panes.count + 1)
        if !workspace.panes.isEmpty {
            switch paneFit(
                session, metrics: layoutMetrics,
                proposed: workspace.layoutForNewPane(metrics: layoutMetrics)
            ) {
            case .fits:
                break
            case .overflow:
                guard let onOverflow else {
                    Self.logger.error("Cannot open a pane in a new window: no overflow handler.")
                    NSSound.beep()
                    return
                }
                guard onOverflow(session.workingDirectory) else {
                    Self.logger.error("Could not open a pane in a new window.")
                    NSSound.beep()
                    return
                }
                return
            case .unavailable:
                NSSound.beep()
                return
            }
        }
        let pane = workspace.addPane(
            workingDirectory: session.workingDirectory, metrics: layoutMetrics)
        installPane(pane, session: session)
    }

    func snapshot() -> WorkspaceSnapshot {
        for (id, pane) in paneViews {
            workspace.updateWorkingDirectory(pane.session.refreshWorkingDirectory(), for: id)
        }
        return workspace.snapshot()
    }

    var processMonitoringTargets: Set<TerminalProcessTarget> {
        Set(paneViews.values.compactMap { $0.session.processMonitoringTarget })
    }

    var focusedPaneWindowInfo: (title: String, count: Int)? {
        guard let focused = workspace.focusedPane, let pane = paneViews[focused] else {
            return nil
        }
        return (pane.session.title, workspace.panes.count)
    }

    /// What the sidebar needs to know about each pane, in pane-number order.
    var navigatorPanes: [NavigatorPane] {
        workspace.panes.values.compactMap { pane in
            guard let view = paneViews[pane.id] else { return nil }
            return NavigatorPane(
                id: pane.id, number: pane.number, workingDirectory: pane.workingDirectory,
                name: pane.name, note: pane.note, isFocused: pane.id == workspace.focusedPane,
                signals: view.session.activitySignals)
        }.sorted { $0.number < $1.number }
    }

    var focusedPaneID: PaneID? { workspace.focusedPane }

    func applyNavigatorEntries(_ entries: [NavigatorEntry]) {
        for entry in entries {
            paneViews[entry.id]?.setNavigatorEntry(entry)
        }
    }

    func focusPane(id: PaneID) {
        guard paneViews[id] != nil else { return }
        focusPane(id)
    }

    func requestClosePane(id: PaneID) {
        requestClosePane(id)
    }

    /// Stores what the operator typed, cleaned and bounded, or nothing when it is blank.
    func setLabels(name: String?, note: String?, for id: PaneID) {
        guard paneViews[id] != nil else { return }
        workspace.setLabels(
            name: UntrustedText.sanitize(name, limit: UntrustedText.labelLimit),
            note: UntrustedText.sanitize(note, limit: UntrustedText.noteLimit), for: id)
        onWorkspaceChanged?()
    }

    func restoreWorkspace(_ snapshot: WorkspaceSnapshot) throws {
        guard workspace.panes.isEmpty, paneViews.isEmpty else {
            throw WorkspaceRestorationError.invalidSnapshot
        }
        var cleaned = snapshot
        for index in cleaned.panes.indices {
            cleaned.panes[index].name = UntrustedText.sanitize(
                cleaned.panes[index].name, limit: UntrustedText.labelLimit)
            cleaned.panes[index].note = UntrustedText.sanitize(
                cleaned.panes[index].note, limit: UntrustedText.noteLimit)
        }
        var restored = try Workspace(restoring: cleaned)
        var prepared: [(WorkspacePane, PaneSession)] = []
        for id in restored.layout.rows.flatMap({ $0 }) {
            guard let pane = restored.panes[id] else {
                throw WorkspaceRestorationError.invalidSnapshot
            }
            let session = try makeSession(workingDirectory: pane.workingDirectory)
            restored.updateWorkingDirectory(session.workingDirectory, for: id)
            guard let updated = restored.panes[id] else {
                throw WorkspaceRestorationError.invalidSnapshot
            }
            prepared.append((updated, session))
        }
        workspace = restored
        for (pane, session) in prepared {
            installPane(pane, session: session, focus: false)
        }
        applyLayout()
        if let focused = workspace.focusedPane, let pane = paneViews[focused] {
            window?.makeFirstResponder(pane.session.terminalView)
        }
    }

    var canReopen: Bool {
        workspace.canReopen
    }

    func reopenLastClosedPane() {
        let layoutMetrics = metrics(forPaneCount: workspace.panes.count + 1)
        var restored = workspace
        guard var pane = restored.reopenLastClosed(metrics: layoutMetrics) else {
            NSSound.beep()
            return
        }
        let session: PaneSession
        do {
            session = try makeSession(workingDirectory: pane.workingDirectory)
        } catch {
            Self.logger.error("Could not apply the saved theme to a reopened pane.")
            NSSound.beep()
            return
        }
        switch paneFit(
            session, metrics: layoutMetrics, proposed: (pane.id, restored.layout)
        ) {
        case .fits:
            break
        case .overflow:
            guard let onOverflow else {
                Self.logger.error("Cannot reopen a pane in a new window: no overflow handler.")
                NSSound.beep()
                return
            }
            guard onOverflow(pane.workingDirectory) else {
                Self.logger.error("Could not reopen a pane in a new window.")
                NSSound.beep()
                return
            }
            workspace.discardLastClosed()
            return
        case .unavailable:
            NSSound.beep()
            return
        }
        restored.updateWorkingDirectory(session.workingDirectory, for: pane.id)
        pane.workingDirectory = session.workingDirectory
        workspace = restored
        installPane(pane, session: session)
    }

    private func installPane(_ pane: WorkspacePane, session: PaneSession, focus: Bool = true) {
        session.allowsTerminalClipboardWrites = allowsTerminalClipboardWrites
        let paneView = TerminalPaneView(pane: pane, session: session)
        paneView.onClose = { [weak self] in self?.requestClosePane($0) }
        paneView.onFocus = { [weak self] in self?.focusPane($0) }
        paneView.onTitleChanged = { [weak self] id in
            guard let self, self.workspace.focusedPane == id else { return }
            self.onWindowTitleChanged?()
        }
        paneView.onDirectoryChanged = { [weak self] directory in
            self?.workspace.updateWorkingDirectory(directory, for: pane.id)
            self?.onWorkspaceChanged?()
        }
        session.onProcessTerminated = { [weak self, weak session] exitCode in
            if let session, session.launch != .loginShell, let duration = session.processRunDuration
            {
                self?.onExternalCommandFinished?(duration)
            }
            self?.handleShellExit(pane.id, exitCode: exitCode)
        }
        session.onActivityChanged = { [weak self] _ in self?.onNavigatorChanged?() }
        session.onBell = { [weak self] in self?.onTerminalBell?() }
        paneViews[pane.id] = paneView
        if let divider = subviews.first(where: { $0 is TileDividerView }) {
            addSubview(paneView, positioned: .below, relativeTo: divider)
        } else {
            addSubview(paneView)
        }
        applyLayout()
        if paneViews.count == workspace.panes.count {
            onPaneGeometryChanged?()
        }
        if focus {
            window?.makeFirstResponder(paneView.session.terminalView)
        }
    }

    private func makeSession(
        workingDirectory: String, launch: PaneLaunch = .loginShell
    ) throws -> PaneSession {
        let session = PaneSession(
            workingDirectory: workingDirectory, launch: launch,
            environment: sessionEnvironment ?? ProcessInfo.processInfo.environment,
            emulationSettings: emulationSettings)
        if session.terminalView.font != terminalFont {
            session.terminalView.font = terminalFont
        }
        if session.terminalView.backgroundOpacity != terminalBackgroundOpacity {
            session.setBackgroundOpacity(terminalBackgroundOpacity)
        }
        if let terminalTheme {
            try session.setThemeColors(terminalTheme)
        }
        return session
    }

    func applyEmulationSettings(_ settings: TerminalEmulationSettings) {
        emulationSettings = settings
        for pane in paneViews.values {
            pane.session.applyEmulationSettings(settings)
        }
    }

    func applyTheme(_ theme: TerminalTheme) throws {
        guard theme.isValid else { throw TerminalThemeError.invalidTheme }
        guard let font = NSFont(name: theme.fontName, size: theme.fontSize), font.isFixedPitch,
            font.pointSize.isFinite,
            (Self.minimumFontSize...Self.maximumFontSize).contains(font.pointSize)
        else {
            throw TerminalThemeError.unavailableFont
        }
        for pane in paneViews.values {
            try pane.session.setThemeColors(theme)
        }
        guard setTerminalFont(font) else { throw TerminalThemeError.unavailableFont }
        terminalTheme = theme
    }

    @discardableResult
    func setTerminalFont(_ font: NSFont) -> Bool {
        guard font.isFixedPitch, font.pointSize.isFinite,
            (Self.minimumFontSize...Self.maximumFontSize).contains(font.pointSize)
        else {
            return false
        }
        guard font != terminalFont else {
            return true
        }
        terminalFont = font
        for pane in paneViews.values {
            pane.session.terminalView.font = font
        }
        workspace.resizeLayout(metrics: metrics)
        applyLayout()
        onPaneGeometryChanged?()
        return true
    }

    func focusResponder(_ responder: NSResponder?) {
        guard let pane = paneID(forTerminalResponder: responder) else {
            return
        }
        workspace.focus(pane)
        applyLayout()
    }

    func containsTerminalResponder(_ responder: NSResponder?) -> Bool {
        paneID(forTerminalResponder: responder) != nil
    }

    func terminalPane(forResponder responder: NSResponder?) -> TerminalPaneView? {
        guard let view = responder as? NSView else { return nil }
        return paneViews.values.first {
            let terminal = $0.session.terminalView
            return view === terminal || view.isDescendant(of: terminal)
        }
    }

    private func paneID(forTerminalResponder responder: NSResponder?) -> PaneID? {
        terminalPane(forResponder: responder)?.pane.id
    }

    func terminateSessions() {
        for paneView in paneViews.values {
            paneView.session.terminate()
        }
    }

    func closeRisk() -> PaneCloseRisk {
        var risk = PaneCloseRisk.idle
        for paneView in paneViews.values {
            switch paneView.session.closeRisk() {
            case .activeProcess:
                return .activeProcess
            case .unknown:
                risk = .unknown
            case .idle:
                break
            }
        }
        return risk
    }

    func focusNumberedPane(_ number: Int) {
        guard let id = workspace.pane(number: number) else {
            onSoftNudge()
            return
        }
        focusPane(id)
    }

    func focusAdjacentPane(forward: Bool) {
        guard let id = workspace.adjacentPane(forward: forward) else {
            onSoftNudge()
            return
        }
        focusPane(id)
    }

    func focusPane(in direction: PaneFocusDirection) {
        guard let id = workspace.pane(in: direction, metrics: metrics) else {
            onSoftNudge()
            return
        }
        focusPane(id)
    }

    func canSwapPane(in direction: PaneFocusDirection) -> Bool {
        workspace.pane(in: direction, metrics: metrics) != nil
    }

    func swapFocusedPane(in direction: PaneFocusDirection) {
        guard let source = workspace.focusedPane,
            let target = workspace.pane(in: direction, metrics: metrics)
        else {
            onSoftNudge()
            return
        }
        _ = swapPanes(source, target)
    }

    func canMoveDivider(in direction: PaneFocusDirection) -> Bool {
        workspace.divider(nearFocusedPaneIn: direction) != nil
    }

    func moveFocusedDivider(in direction: PaneFocusDirection) {
        guard let divider = workspace.divider(nearFocusedPaneIn: direction) else {
            onSoftNudge()
            return
        }
        let layoutMetrics = metrics
        let step: Double
        switch direction {
        case .left: step = -layoutMetrics.cellWidth
        case .right: step = layoutMetrics.cellWidth
        case .down: step = -layoutMetrics.cellHeight
        case .up: step = layoutMetrics.cellHeight
        }
        if !moveDivider(divider, by: step, metrics: layoutMetrics) {
            onSoftNudge()
        }
    }

    var canBalanceLayout: Bool {
        workspace.zoomedPane == nil && workspace.panes.count > 1
    }

    func balanceLayout() {
        if !balanceDivider(nil) { onSoftNudge() }
    }

    @discardableResult
    func swapPanes(_ source: PaneID, _ target: PaneID) -> Bool {
        guard let sourceView = paneViews[source], let targetView = paneViews[target],
            workspace.swapPanes(source, target)
        else {
            return false
        }
        workspace.focus(source)
        applyLayout()
        window?.makeFirstResponder(sourceView.session.terminalView)
        NSAccessibility.post(
            element: sourceView,
            notification: .announcementRequested,
            userInfo: [
                .announcement:
                    "Swapped pane \(sourceView.pane.number) with pane \(targetView.pane.number).",
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
        return true
    }

    func dragTarget(for source: PaneHeaderView, at point: NSPoint) -> PaneID? {
        guard workspace.zoomedPane == nil,
            paneViews[source.paneID]?.header === source
        else {
            return nil
        }
        return paneViews.first {
            $0.key != source.paneID && !$0.value.isHidden && $0.value.frame.contains(point)
        }?.key
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDragTarget(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        updateDragTarget(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setDropTarget(nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        setDropTarget(nil)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dragPair(sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { setDropTarget(nil) }
        guard let (source, target) = dragPair(sender) else {
            return false
        }
        return swapPanes(source.paneID, target)
    }

    private func updateDragTarget(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let (_, target) = dragPair(sender) else {
            setDropTarget(nil)
            return []
        }
        setDropTarget(target)
        return .move
    }

    private func dragPair(_ sender: NSDraggingInfo) -> (PaneHeaderView, PaneID)? {
        guard sender.draggingSourceOperationMask.contains(.move),
            let source = sender.draggingSource as? PaneHeaderView,
            let target = dragTarget(for: source, at: convert(sender.draggingLocation, from: nil))
        else {
            return nil
        }
        return (source, target)
    }

    private func setDropTarget(_ target: PaneID?) {
        if let dropTarget {
            paneViews[dropTarget]?.setDropTarget(false)
        }
        dropTarget = target
        if let target {
            paneViews[target]?.setDropTarget(true)
        }
    }

    func closeFocusedPane() {
        guard let focused = workspace.focusedPane else {
            return
        }
        requestClosePane(focused)
    }

    func toggleZoom() {
        guard let focused = workspace.focusedPane else {
            return
        }
        let restoreTerminalFocus = window?.firstResponder is TileDividerView
        workspace.toggleZoom(focused)
        applyLayout()
        if workspace.zoomedPane != nil, restoreTerminalFocus,
            let paneView = paneViews[focused]
        {
            window?.makeFirstResponder(paneView.session.terminalView)
        }
    }

    override func layout() {
        super.layout()
        workspace.resizeLayout(metrics: metrics)
        applyLayout()
    }

    private var metrics: LayoutMetrics { metrics(forPaneCount: workspace.panes.count) }

    private func metrics(forPaneCount count: Int) -> LayoutMetrics {
        let font = terminalFont
        let focused = workspace.focusedPane.flatMap { paneViews[$0] }
        let geometry = focused.flatMap { terminalGeometry($0.session) }
        if focused != nil && geometry == nil {
            Self.logger.debug("Terminal cell dimensions unavailable; using font estimates.")
        }
        return LayoutMetrics(
            width: Double(bounds.width),
            height: Double(bounds.height),
            cellWidth: Double(geometry?.cellWidth ?? font.maximumAdvancement.width),
            cellHeight: Double(
                geometry?.cellHeight ?? font.ascender - font.descender + font.leading),
            headerHeight: count > 1 ? TerminalPaneView.headerHeight : 0,
            backingScaleFactor: Double(window?.backingScaleFactor ?? 1)
        )
    }

    private func terminalGeometry(_ session: PaneSession) -> TerminalGeometry? {
        let terminal = session.terminalView
        guard let dimensions = terminal.terminalInputStateSnapshot()?.dimensions,
            dimensions.cols > 0, dimensions.rows > 0
        else {
            return nil
        }
        let size = terminal.getOptimalFrameSize().size
        guard terminal.terminalInputStateSnapshot()?.dimensions == dimensions else {
            return nil
        }
        let scrollerWidth: CGFloat =
            terminal.scrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        let cellWidth = (size.width - scrollerWidth) / CGFloat(dimensions.cols)
        let cellHeight = size.height / CGFloat(dimensions.rows)
        guard cellWidth.isFinite, cellHeight.isFinite, cellWidth > 0, cellHeight > 0 else {
            return nil
        }
        return TerminalGeometry(
            cellWidth: cellWidth, cellHeight: cellHeight, scrollerWidth: scrollerWidth)
    }

    private func paneFit(
        _ session: PaneSession,
        metrics: LayoutMetrics,
        proposed: (paneID: PaneID, layout: LayoutArrangement)
    ) -> PaneFit {
        guard var newGeometry = terminalGeometry(session) else {
            Self.logger.error("Cannot determine the new terminal's cell dimensions.")
            return .unavailable
        }
        if let matching = paneViews.values.first(where: {
            $0.session.terminalView.font == session.terminalView.font
                && $0.session.terminalView.lineSpacing == session.terminalView.lineSpacing
        }), let geometry = terminalGeometry(matching.session) {
            newGeometry.cellWidth = geometry.cellWidth
            newGeometry.cellHeight = geometry.cellHeight
        }

        let frames = TileLayout.frames(proposed.layout, metrics: metrics)
        guard frames.count == workspace.panes.count + 1 else {
            Self.logger.error("Cannot determine the proposed pane frames.")
            return .unavailable
        }
        for (id, frame) in frames {
            let geometry: TerminalGeometry
            if id == proposed.paneID {
                geometry = newGeometry
            } else if let pane = paneViews[id], let current = terminalGeometry(pane.session) {
                geometry = current
            } else {
                Self.logger.error("Cannot determine an existing terminal's cell dimensions.")
                return .unavailable
            }
            let minimum = minimumSize(for: geometry, metrics: metrics)
            if frame.width < minimum.width || frame.height < minimum.height {
                return .overflow
            }
        }
        return .fits
    }

    private func minimumSize(for geometry: TerminalGeometry, metrics: LayoutMetrics) -> CGSize {
        CGSize(
            width: CGFloat(metrics.minimumColumns) * geometry.cellWidth + geometry.scrollerWidth,
            height: CGFloat(metrics.minimumRows) * geometry.cellHeight
                + CGFloat(metrics.headerHeight))
    }

    private func minimumSizes(metrics: LayoutMetrics) -> [PaneID: CGSize]? {
        var result: [PaneID: CGSize] = [:]
        for id in workspace.panes.keys {
            guard let pane = paneViews[id], let geometry = terminalGeometry(pane.session) else {
                Self.logger.error("Cannot resize: terminal cell dimensions are unavailable.")
                return nil
            }
            result[id] = minimumSize(for: geometry, metrics: metrics)
        }
        return result
    }

    func singlePaneMinimumSize() -> CGSize? {
        guard !workspace.panes.isEmpty else { return nil }
        guard let sizes = minimumSizes(metrics: metrics),
            let width = sizes.values.map(\.width).max(),
            let height = sizes.values.map(\.height).max()
        else {
            Self.logger.error("Cannot determine the window minimum size.")
            return nil
        }
        let scale = window?.backingScaleFactor ?? 1
        guard scale.isFinite, scale > 0 else {
            Self.logger.error("Cannot determine the window backing scale.")
            return nil
        }
        return CGSize(
            width: ceil(width * scale) / scale,
            height: ceil(height * scale) / scale)
    }

    func constrainedWindowContentSize(_ proposed: CGSize) -> CGSize {
        let layoutMetrics = metrics
        let current = CGSize(width: layoutMetrics.width, height: layoutMetrics.height)
        guard proposed.width.isFinite, proposed.width >= 0,
            proposed.height.isFinite, proposed.height >= 0
        else {
            Self.logger.error("Cannot resize: the proposed window size is invalid.")
            return current
        }
        guard !workspace.panes.isEmpty else { return proposed }
        guard let minimums = minimumSizes(metrics: layoutMetrics) else {
            return CGSize(
                width: max(current.width, proposed.width),
                height: max(current.height, proposed.height))
        }
        guard
            let result = TileLayout.constrainedSize(
                workspace.layout, metrics: layoutMetrics, minimumSizes: minimums, proposed: proposed
            )
        else {
            Self.logger.error("Cannot calculate a safe window size.")
            return CGSize(
                width: max(current.width, proposed.width),
                height: max(current.height, proposed.height))
        }
        return result
    }

    private func moveDivider(
        _ divider: TileDivider,
        by delta: Double,
        metrics layoutMetrics: LayoutMetrics
    ) -> Bool {
        guard let minimums = minimumSizes(metrics: layoutMetrics),
            workspace.moveDivider(
                divider, by: delta, minimumSizes: minimums, metrics: layoutMetrics)
        else { return false }
        applyLayout()
        if let view = dividerViews[divider] {
            NSAccessibility.post(element: view, notification: .valueChanged)
        }
        return true
    }

    private func balanceDivider(_ divider: TileDivider?) -> Bool {
        let layoutMetrics = metrics
        guard let minimums = minimumSizes(metrics: layoutMetrics),
            workspace.balance(divider: divider, minimumSizes: minimums, metrics: layoutMetrics)
        else { return false }
        applyLayout()
        for view in dividerViews.values {
            NSAccessibility.post(element: view, notification: .valueChanged)
        }
        return true
    }

    private func requestClosePane(_ id: PaneID) {
        guard let paneView = paneViews[id] else {
            return
        }
        let risk = paneView.session.closeRisk()
        guard risk != .idle else {
            closePane(id)
            return
        }
        guard let onConfirmClose else {
            Self.logger.error("Cannot confirm closing a pane: no confirmation handler.")
            NSSound.beep()
            return
        }
        onConfirmClose(paneView.pane.number, risk) { [weak self, weak paneView] confirmed in
            guard confirmed, let self, let paneView, self.paneViews[id] === paneView else {
                return
            }
            self.closePane(id)
        }
    }

    private func closePane(_ id: PaneID) {
        let layoutMetrics = metrics
        guard let paneView = paneViews.removeValue(forKey: id) else {
            return
        }
        workspace.updateWorkingDirectory(paneView.session.refreshWorkingDirectory(), for: id)
        paneView.session.terminate()
        paneView.removeFromSuperview()
        _ = workspace.closePane(id, metrics: layoutMetrics)
        if paneViews.isEmpty {
            window?.close()
            return
        }
        applyLayout()
        onPaneGeometryChanged?()
        if let focused = workspace.focusedPane, let paneView = paneViews[focused] {
            window?.makeFirstResponder(paneView.session.terminalView)
        }
    }

    private func handleShellExit(_ id: PaneID, exitCode: Int32?) {
        guard let paneView = paneViews[id] else {
            return
        }
        if paneView.session.launch != .loginShell {
            let reason = exitCode.map { "status \($0)" } ?? "an unknown status"
            let hint: String
            if case .commandFile = paneView.session.launch, exitCode == 127 {
                hint = " Check its interpreter and permissions."
            } else {
                hint = ""
            }
            paneView.session.feedAppNotice(
                "\r\n[Command exited with \(reason).\(hint) Close this pane when finished.]\r\n"
            )
        } else if exitCode == 0 {
            closePane(id)
        } else {
            let reason =
                exitCode.map { "status \($0)" } ?? "an unknown status"
            paneView.session.feedAppNotice("\r\n[Shell exited with \(reason).]\r\n")
        }
    }

    private func focusPane(_ id: PaneID) {
        workspace.focus(id)
        applyLayout()
        if let paneView = paneViews[id] {
            window?.makeFirstResponder(paneView.session.terminalView)
        }
    }

    override func accessibilityChildren() -> [Any]? {
        orderedAccessibilityViews()
    }

    private func orderedAccessibilityViews() -> [NSView] {
        if let zoomed = workspace.zoomedPane {
            guard let pane = paneViews[zoomed], !pane.isHidden else { return [] }
            return [pane]
        }
        var result: [NSView] = []
        let rows = workspace.layout.rows
        for (rowIndex, row) in rows.enumerated() {
            for (columnIndex, id) in row.enumerated() {
                if let pane = paneViews[id], !pane.isHidden {
                    result.append(pane)
                }
                if columnIndex + 1 < row.count,
                    let divider = dividerViews[.column(row: rowIndex, after: columnIndex)],
                    !divider.isHidden
                {
                    result.append(divider)
                }
            }
            if rowIndex + 1 < rows.count,
                let divider = dividerViews[.row(after: rowIndex)], !divider.isHidden
            {
                result.append(divider)
            }
        }
        return result
    }

    private func notifyAccessibilityStructureChanged() {
        let identities = orderedAccessibilityViews().map(ObjectIdentifier.init)
        guard identities != accessibilityChildIdentities else { return }
        accessibilityChildIdentities = identities
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    private func applyLayout() {
        defer {
            notifyAccessibilityStructureChanged()
            onWindowTitleChanged?()
            onWorkspaceChanged?()
        }
        for view in paneViews.values {
            view.setHeaderVisible(workspace.panes.count > 1)
        }
        if let zoomedPane = workspace.zoomedPane {
            for view in dividerViews.values {
                view.isHidden = true
            }
            for (id, paneView) in paneViews {
                paneView.isHidden = id != zoomedPane
                if id == zoomedPane {
                    paneView.frame = bounds
                }
                paneView.setFocused(id == workspace.focusedPane)
            }
            return
        }
        let layoutMetrics = metrics
        let frames = TileLayout.frames(workspace.layout, metrics: layoutMetrics)
        for (id, paneView) in paneViews {
            paneView.isHidden = false
            paneView.frame = frames[id] ?? .zero
            paneView.setFocused(id == workspace.focusedPane)
        }
        updateDividers(frames: frames, metrics: layoutMetrics)
    }

    private func updateDividers(frames: [PaneID: CGRect], metrics: LayoutMetrics) {
        struct Presentation {
            let divider: TileDivider
            let frame: CGRect
            let panes: [PaneID]
            let label: String
            let value: Double
            let step: Double
        }
        let hitWidth: CGFloat = 8
        let rows = workspace.layout.rows
        var presentations: [Presentation] = []
        for row in rows.indices {
            for column in rows[row].indices.dropLast() {
                let first = rows[row][column]
                let second = rows[row][column + 1]
                guard let firstFrame = frames[first], let secondFrame = frames[second],
                    let firstPane = paneViews[first], let secondPane = paneViews[second],
                    firstFrame.height > 0
                else { continue }
                let center = firstFrame.maxX + metrics.gap / 2
                let total = firstFrame.width + secondFrame.width
                presentations.append(
                    Presentation(
                        divider: .column(row: row, after: column),
                        frame: CGRect(
                            x: center - hitWidth / 2, y: firstFrame.minY,
                            width: hitWidth, height: firstFrame.height),
                        panes: [first, second],
                        label:
                            "Divider between pane \(firstPane.pane.number) and pane \(secondPane.pane.number)",
                        value: total > 0 ? 100 * firstFrame.width / total : 0,
                        step: metrics.cellWidth))
            }
            guard row + 1 < rows.count, let first = rows[row].first,
                let second = rows[row + 1].first, let firstFrame = frames[first],
                let secondFrame = frames[second], metrics.width > 0
            else { continue }
            let center = firstFrame.minY - metrics.gap / 2
            let total = firstFrame.height + secondFrame.height
            presentations.append(
                Presentation(
                    divider: .row(after: row),
                    frame: CGRect(
                        x: 0, y: center - hitWidth / 2, width: metrics.width, height: hitWidth),
                    panes: rows[row] + rows[row + 1],
                    label: "Divider between row \(row + 1) and row \(row + 2)",
                    value: total > 0 ? 100 * firstFrame.height / total : 0,
                    step: metrics.cellHeight))
        }
        let active = Set(presentations.map(\.divider))
        var restoreFocus = false
        for divider in Array(dividerViews.keys) where !active.contains(divider) {
            if let view = dividerViews.removeValue(forKey: divider) {
                restoreFocus = restoreFocus || window?.firstResponder === view
                view.removeFromSuperview()
            }
        }
        for presentation in presentations {
            let view: TileDividerView
            if let existing = dividerViews[presentation.divider] {
                view = existing
            } else {
                view = TileDividerView(divider: presentation.divider)
                dividerViews[presentation.divider] = view
                view.onMove = { [weak self, weak view] delta in
                    guard let self, let view,
                        self.dividerViews[presentation.divider] === view
                    else { return false }
                    return self.moveDivider(
                        presentation.divider, by: delta, metrics: self.metrics)
                }
                view.onBalance = { [weak self, weak view] in
                    guard let self, let view,
                        self.dividerViews[presentation.divider] === view
                    else { return false }
                    return self.balanceDivider(presentation.divider)
                }
                addSubview(view)
            }
            view.isHidden = false
            view.configure(
                frame: presentation.frame, adjacentPanes: presentation.panes,
                label: presentation.label, value: presentation.value, step: presentation.step)
        }
        if restoreFocus, let focused = workspace.focusedPane, let paneView = paneViews[focused] {
            window?.makeFirstResponder(paneView.session.terminalView)
        }
    }
}
