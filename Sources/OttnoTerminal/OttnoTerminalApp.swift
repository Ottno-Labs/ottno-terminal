import AppKit
import OSLog
import PaneNavigator
import SwiftTerm
import TerminalKit
import ThemeKit
import TileLayout
import UniformTypeIdentifiers
import Workspace

enum CloseAction: Equatable {
    case pane(Int)
    case window
    case quit
}

@MainActor
private func closeAlert(action: CloseAction, risk: PaneCloseRisk) -> NSAlert {
    let alert = NSAlert()
    alert.alertStyle = .warning
    let buttonTitle: String
    switch action {
    case .pane(let number):
        alert.messageText = "Close pane \(number)?"
        buttonTitle = "Close Pane"
    case .window:
        alert.messageText = "Close this window?"
        buttonTitle = "Close Window"
    case .quit:
        alert.messageText = "Quit Ottno Terminal?"
        buttonTitle = "Quit"
    }
    alert.informativeText =
        risk == .unknown
        ? "Ottno Terminal couldn't determine whether processes are running. Work may be interrupted."
        : "Running processes may be interrupted and unsaved work may be lost."
    alert.addButton(withTitle: buttonTitle)
    let cancel = alert.addButton(withTitle: "Cancel")
    cancel.keyEquivalent = "\u{1b}"
    return alert
}

@MainActor
final class TerminalWindow: NSWindow {
    var onFirstResponderChanged: ((NSResponder?) -> Void)?
    var onTerminalInputSubmitted: ((NSResponder?) -> Void)?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let changed = super.makeFirstResponder(responder)
        if changed {
            onFirstResponderChanged?(firstResponder)
        }
        return changed
    }

    override func sendEvent(_ event: NSEvent) {
        let responder = firstResponder
        super.sendEvent(event)
        if event.type == .keyDown, event.characters?.contains(where: \.isNewline) == true {
            onTerminalInputSubmitted?(responder)
        }
    }
}

@MainActor
final class TerminalWindowController: NSWindowController, NSWindowDelegate {
    let grid: TerminalGridView
    var onClose: ((TerminalWindowController) -> Void)?
    var onBecomeMain: ((TerminalWindowController) -> Void)?
    var onKeyboardFocusChanged: (() -> Void)?
    var closeConfirmationHandler: ((CloseAction, PaneCloseRisk, @escaping (Bool) -> Void) -> Void)?
    var clipboardConfirmationHandler: ((@escaping (Bool) -> Void) -> Void)?
    var reduceTransparency = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    private(set) var usesTranslucentBackground = false
    private(set) var profileID: UUID?
    private var profileBackgroundOpacity: CGFloat = 0.9
    private(set) var hasPendingCloseConfirmation = false
    private(set) var hasPendingClipboardConfirmation = false
    private(set) var clearDarkOffer: ClearDarkOfferViewController?
    private var isClosed = false
    private var titlebarMaterial: NSVisualEffectView?
    let shell: TerminalShellViewController
    let navigator: NavigatorModel
    /// Fires when the number of panes needing the operator, or who they are, may have changed.
    var onAttentionChanged: (() -> Void)?
    private let navigatorPreferences: NavigatorPreferences
    private var minimumSizeUpdatePending = false
    private var navigatorRefreshPending = false

    init(
        workingDirectory: String? = nil, launch: PaneLaunch = .loginShell,
        startInitialPane: Bool = true, shellEnvironment: [String: String]? = nil,
        navigatorDefaults: UserDefaults = .standard
    ) {
        let window = TerminalWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let preferences = NavigatorPreferences(defaults: navigatorDefaults)
        navigatorPreferences = preferences
        navigator = NavigatorModel(preferences: preferences)
        navigator.soundsEnabled = SoundPreferences(defaults: navigatorDefaults).isEnabled
        grid = TerminalGridView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        grid.sessionEnvironment = shellEnvironment
        grid.applyEmulationSettings(
            TerminalEmulationPreferences(defaults: navigatorDefaults).settings)
        shell = TerminalShellViewController(
            sidebar: NavigatorSidebarViewController(model: navigator), grid: grid)
        window.title = "Ottno Terminal"
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.contentViewController = shell
        super.init(window: window)
        shell.onSidebarGeometryChanged = { [weak self] in self?.sidebarGeometryChanged() }
        shell.onSidebarWidthChosen = { [weak self] width in
            self?.navigatorPreferences.width = width
        }
        configureInitialSize()
        window.delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(accessibilityDisplayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        window.onFirstResponderChanged = { [weak self, weak grid] responder in
            grid?.focusResponder(responder)
            self?.onKeyboardFocusChanged?()
        }
        window.onTerminalInputSubmitted = { [weak grid] responder in
            grid?.terminalPane(forResponder: responder)?.session.terminalInputSubmitted()
        }
        grid.onConfirmClose = { [weak self] number, risk, completion in
            guard let self else {
                NSSound.beep()
                completion(false)
                return
            }
            self.confirmClose(action: .pane(number), risk: risk, completion: completion)
        }
        grid.onWorkspaceChanged = { [weak self] in
            self?.refreshNavigator()
        }
        grid.onNavigatorChanged = { [weak self] in self?.scheduleNavigatorRefresh() }
        navigator.onFocusRequested = { [weak grid] id in grid?.focusPane(id: id) }
        navigator.onCloseRequested = { [weak grid] id in grid?.requestClosePane(id: id) }
        navigator.onLabelsEdited = { [weak grid] id, name, note in
            grid?.setLabels(name: name, note: note, for: id)
        }
        navigator.onNewPaneRequested = { [weak grid] in grid?.addPane() }
        navigator.onChange = { [weak self] in self?.navigatorChanged() }
        grid.onWindowTitleChanged = { [weak self] in self?.updateWindowTitle() }
        grid.onPaneGeometryChanged = { [weak self] in self?.updateWindowMinimumSize() }
        window.center()
        if startInitialPane {
            grid.addPane(workingDirectory: workingDirectory, launch: launch)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    private func updateWindowTitle() {
        guard let window else { return }
        let title: String
        let subtitle: String
        if let pane = grid.focusedPaneWindowInfo {
            title = pane.title
            subtitle = pane.count > 1 ? "\(pane.count) panes" : ""
        } else {
            title = "Ottno Terminal"
            subtitle = ""
        }
        if window.title != title { window.title = title }
        if window.subtitle != subtitle { window.subtitle = subtitle }
    }

    /// What the window adds around the grid: the sidebar beside it and the title bar above it.
    var chromeSize: NSSize {
        window?.contentView?.layoutSubtreeIfNeeded()
        guard let contentView = window?.contentView else { return .zero }
        let gridSize = shell.gridContainer.gridSize
        return NSSize(
            width: max(0, contentView.bounds.width - gridSize.width),
            height: max(0, contentView.bounds.height - gridSize.height))
    }

    var isNavigatorVisible: Bool { !shell.sidebarItem.isCollapsed }

    func refreshNavigator() {
        navigator.update(panes: grid.navigatorPanes)
    }

    /// Picks up a card-density or session-file change made in Settings.
    func navigatorPreferencesChanged() {
        navigator.density = navigatorPreferences.density
        navigator.soundsEnabled =
            SoundPreferences(defaults: navigatorPreferences.defaults).isEnabled
        refreshNavigator()
    }

    /// Terminal escape sequences can arrive in bursts, so they share one refresh per turn.
    private func scheduleNavigatorRefresh() {
        guard !navigatorRefreshPending else { return }
        navigatorRefreshPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.navigatorRefreshPending = false
                if !self.isClosed { self.refreshNavigator() }
            }
        }
    }

    private func navigatorChanged() {
        grid.applyNavigatorEntries(navigator.entries)
        if usesAutomaticNavigator, isNavigatorVisible != (navigator.summary.agents > 0) {
            // Status can change during grid layout. Resize the split view after that pass.
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isClosed, self.usesAutomaticNavigator else { return }
                self.applyNavigatorVisibility(self.navigator.summary.agents > 0, animated: false)
            }
        }
        onAttentionChanged?()
    }

    var usesAutomaticNavigator: Bool { navigatorPreferences.visibilityOverride == nil }

    func useAutomaticNavigator() {
        navigatorPreferences.visibilityOverride = nil
        applyNavigatorVisibility(navigator.summary.agents > 0, animated: false)
    }

    var attentionSummary: NavigatorSummary { navigator.summary }

    /// Focuses the next pane that needs the operator in this window.
    @discardableResult
    func focusNextPaneNeedingAttention() -> Bool {
        guard let id = navigator.nextNeedingAttention(after: grid.focusedPaneID) else {
            return false
        }
        navigator.focus(id)
        return true
    }

    /// Opens the window so the tiling area is 900 × 600 points whatever the sidebar adds.
    private func configureInitialSize() {
        guard let window else { return }
        let showSidebar = navigatorPreferences.visibilityOverride ?? false
        shell.sidebarItem.isCollapsed = !showSidebar
        let sidebarWidth = showSidebar ? navigatorPreferences.width : 0
        window.setContentSize(NSSize(width: 900 + sidebarWidth, height: 700))
        shell.view.layoutSubtreeIfNeeded()
        shell.setSidebarWidth(navigatorPreferences.width)
        resizeWindow(toGridSize: NSSize(width: 900, height: 600))
    }

    /// Sizes the window so the grid, not the whole content area, has the requested size.
    func resizeWindow(toGridSize size: NSSize) {
        guard let window else { return }
        let chrome = chromeSize
        window.setContentSize(
            NSSize(width: size.width + chrome.width, height: size.height + chrome.height))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func setNavigatorVisible(_ visible: Bool, animated: Bool = true) {
        navigatorPreferences.visibilityOverride = visible
        applyNavigatorVisibility(visible, animated: animated)
    }

    private func applyNavigatorVisibility(_ visible: Bool, animated: Bool) {
        guard visible != isNavigatorVisible else { return }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            shell.sidebarItem.isCollapsed = !visible
            shell.view.layoutSubtreeIfNeeded()
            navigatorVisibilityChanged()
            return
        }
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = 0.2
                context.allowsImplicitAnimation = true
                shell.sidebarItem.animator().isCollapsed = !visible
            },
            completionHandler: { [weak self] in
                MainActor.assumeIsolated { self?.navigatorVisibilityChanged() }
            })
    }

    private func navigatorVisibilityChanged() {
        if isNavigatorVisible { shell.setSidebarWidth(navigatorPreferences.width) }
        updateWindowMinimumSize()
        growWindowToFitGrid()
    }

    func toggleNavigator() {
        setNavigatorVisible(!isNavigatorVisible)
    }

    /// The split view reports geometry in the middle of its layout pass, when the grid's size
    /// and the window's are momentarily out of step, so the minimum is updated once it settles.
    private func sidebarGeometryChanged() {
        guard !minimumSizeUpdatePending else { return }
        minimumSizeUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.minimumSizeUpdatePending = false
                self?.updateWindowMinimumSize()
            }
        }
    }

    /// Showing the sidebar takes space from the grid, so the window grows when the tiles no
    /// longer fit. It never shrinks the window.
    private func growWindowToFitGrid() {
        guard let window else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        let current = grid.bounds.size
        let required = grid.constrainedWindowContentSize(current)
        let growth = NSSize(
            width: max(0, required.width - current.width),
            height: max(0, required.height - current.height))
        guard growth.width > 0 || growth.height > 0 else { return }
        var frame = window.frame
        frame.size.width += growth.width
        frame.size.height += growth.height
        frame.origin.y -= growth.height
        window.setFrame(frame, display: true)
    }

    private func updateWindowMinimumSize() {
        guard let window, let minimum = grid.singlePaneMinimumSize() else { return }
        let chrome = chromeSize
        let windowMinimum = NSSize(
            width: minimum.width + chrome.width, height: minimum.height + chrome.height)
        if window.contentMinSize != windowMinimum {
            window.contentMinSize = windowMinimum
        }
        if shell.contentItem.minimumThickness != minimum.width {
            shell.contentItem.minimumThickness = minimum.width
        }
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard sender === window else { return frameSize }
        let chrome = chromeSize
        let content = sender.contentRect(forFrameRect: NSRect(origin: .zero, size: frameSize)).size
        let proposed = NSSize(
            width: max(0, content.width - chrome.width),
            height: max(0, content.height - chrome.height))
        let constrained = grid.constrainedWindowContentSize(proposed)
        if constrained == proposed { return frameSize }
        let constrainedContent = NSSize(
            width: constrained.width + chrome.width, height: constrained.height + chrome.height)
        return sender.frameRect(forContentRect: NSRect(origin: .zero, size: constrainedContent))
            .size
    }

    func windowDidChangeBackingProperties(_ notification: Notification) {
        updateWindowMinimumSize()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !hasPendingCloseConfirmation, !hasPendingClipboardConfirmation else {
            NSSound.beep()
            return false
        }
        let risk = grid.closeRisk()
        guard risk != .idle else {
            return true
        }
        confirmClose(action: .window, risk: risk) { [weak self, weak sender] confirmed in
            guard confirmed, let self, let sender, self.window === sender else {
                return
            }
            sender.close()
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        isClosed = true
        navigator.invalidate()
        hasPendingClipboardConfirmation = false
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        grid.allowsTerminalClipboardWrites = false
        grid.terminateSessions()
        onClose?(self)
    }

    func windowDidBecomeMain(_ notification: Notification) {
        onBecomeMain?(self)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        navigator.isWindowActive = true
        onKeyboardFocusChanged?()
    }

    func windowDidResignKey(_ notification: Notification) {
        navigator.isWindowActive = false
        onKeyboardFocusChanged?()
    }

    func toggleTranslucentBackground() {
        usesTranslucentBackground.toggle()
        updateTransparency()
    }

    func applyTheme(
        _ theme: TerminalTheme, profileID: UUID? = nil, enableProfileTranslucency: Bool = true
    ) throws {
        try grid.applyTheme(theme)
        self.profileID = profileID
        profileBackgroundOpacity =
            theme.backgroundOpacity < 1 ? theme.backgroundOpacity : 0.9
        usesTranslucentBackground = enableProfileTranslucency && theme.backgroundOpacity < 1
        window?.appearance = Self.chromeAppearance(for: theme)
        updateTransparency()
    }

    /// Like Terminal, match the window chrome to a profile's background so a dark profile
    /// doesn't sit under bright headers. Profiles without a background follow the system.
    static func chromeAppearance(for theme: TerminalTheme) -> NSAppearance? {
        guard let background = theme.background else { return nil }
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance =
            0.2126 * linear(background.red) + 0.7152 * linear(background.green)
            + 0.0722 * linear(background.blue)
        return NSAppearance(named: luminance < 0.18 ? .darkAqua : .aqua)
    }

    func showClearDarkOffer(onUse: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        guard clearDarkOffer == nil, let window else { return }
        let offer = ClearDarkOfferViewController()
        offer.onUse = onUse
        offer.onDismiss = onDismiss
        window.addTitlebarAccessoryViewController(offer)
        clearDarkOffer = offer
    }

    func dismissClearDarkOffer() {
        guard let offer = clearDarkOffer, let window,
            let index = window.titlebarAccessoryViewControllers.firstIndex(where: { $0 === offer })
        else { return }
        window.removeTitlebarAccessoryViewController(at: index)
        clearDarkOffer = nil
    }

    @objc func accessibilityDisplayOptionsChanged() {
        updateTransparency()
    }

    private func updateTransparency() {
        let translucent = usesTranslucentBackground && !reduceTransparency()
        window?.isOpaque = !translucent
        window?.backgroundColor = translucent ? .clear : .windowBackgroundColor
        grid.terminalBackgroundOpacity = translucent ? profileBackgroundOpacity : 1
        updateTitlebarMaterial(visible: translucent)
    }

    /// A clear window background would otherwise leave the title bar fully see-through and its
    /// title unreadable, so translucent windows get the system title bar material behind it.
    private func updateTitlebarMaterial(visible: Bool) {
        guard visible else {
            titlebarMaterial?.isHidden = true
            return
        }
        guard let window, let frameView = window.contentView?.superview else { return }
        let material: NSVisualEffectView
        if let titlebarMaterial {
            material = titlebarMaterial
        } else {
            material = NSVisualEffectView()
            material.material = .titlebar
            material.blendingMode = .behindWindow
            material.state = .followsWindowActiveState
            material.autoresizingMask = [.width, .minYMargin]
            frameView.addSubview(material, positioned: .below, relativeTo: nil)
            titlebarMaterial = material
        }
        let contentTop = window.contentLayoutRect.maxY
        material.frame = NSRect(
            x: 0, y: contentTop, width: frameView.bounds.width,
            height: max(0, frameView.bounds.height - contentTop))
        material.isHidden = false
    }

    func toggleTerminalClipboardWrites() {
        guard !isClosed, !hasPendingClipboardConfirmation, !hasPendingCloseConfirmation else {
            NSSound.beep()
            return
        }
        if grid.allowsTerminalClipboardWrites {
            grid.allowsTerminalClipboardWrites = false
            return
        }
        guard let window, window.attachedSheet == nil else {
            NSSound.beep()
            return
        }
        hasPendingClipboardConfirmation = true
        let finish: (Bool) -> Void = { [weak self, weak window] confirmed in
            guard let self, self.hasPendingClipboardConfirmation else {
                return
            }
            self.hasPendingClipboardConfirmation = false
            guard confirmed, let window, self.window === window else {
                return
            }
            self.grid.allowsTerminalClipboardWrites = true
        }
        if let clipboardConfirmationHandler {
            clipboardConfirmationHandler(finish)
        } else {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Allow programs to change your clipboard?"
            alert.informativeText =
                "Programs in this window, including remote sessions, can replace your clipboard "
                + "without further confirmation. This permission ends when the window closes."
            alert.addButton(withTitle: "Cancel")
            let allow = alert.addButton(withTitle: "Allow")
            allow.keyEquivalent = ""
            alert.beginSheetModal(for: window) { response in
                finish(response == .alertSecondButtonReturn)
            }
        }
    }

    private func confirmClose(
        action: CloseAction,
        risk: PaneCloseRisk,
        completion: @escaping (Bool) -> Void
    ) {
        guard !hasPendingCloseConfirmation, let window else {
            NSSound.beep()
            return
        }
        hasPendingCloseConfirmation = true
        let finish: (Bool) -> Void = { [weak self] confirmed in
            guard let self, self.hasPendingCloseConfirmation else {
                return
            }
            self.hasPendingCloseConfirmation = false
            completion(confirmed)
        }
        if let closeConfirmationHandler {
            closeConfirmationHandler(action, risk, finish)
        } else {
            closeAlert(action: action, risk: risk).beginSheetModal(for: window) { response in
                finish(response == .alertFirstButtonReturn)
            }
        }
    }
}

@MainActor
private final class AttentionTarget: NSObject {
    weak var controller: TerminalWindowController?
    let paneID: PaneID

    init(controller: TerminalWindowController, paneID: PaneID) {
        self.controller = controller
        self.paneID = paneID
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private enum ExternalEvent {
        case request(ExternalRequest)
        case failure(ExternalRequestError)
    }

    private static let logger = Logger(subsystem: "ai.ottno.terminal", category: "SecureKeyboard")
    private static let profileLogger = Logger(subsystem: "ai.ottno.terminal", category: "Profiles")
    private static let integrationLogger = Logger(
        subsystem: "ai.ottno.terminal", category: "ExternalRequests")
    private static let clearDarkURL = URL(
        fileURLWithPath:
            "/System/Applications/Utilities/Terminal.app/Contents/Resources/Initial Settings/Clear Dark.terminal"
    )
    var windows: [TerminalWindowController] = []
    var quitConfirmationHandler: ((PaneCloseRisk) -> Bool)?
    var externalConfirmationHandler: ((ExternalRequest, @escaping (Bool) -> Void) -> Void)?
    var externalLaunchHandler: ((ExternalRequest) -> Void)?
    var focusedPaneContext:
        () -> (
            keyWindow: NSWindow?, applicationIsActive: Bool, windowIsKey: Bool
        ) = {
            let window = NSApp.keyWindow
            return (window, NSApp.isActive, window?.isKeyWindow == true)
        }
    let secureKeyboardEntry: SecureKeyboardEntry
    let profileStore: TerminalProfileStore
    let commandNotifications: CommandNotifications
    let focusedOutputAnnouncements: FocusedOutputAnnouncements
    let soundEffects: SoundEffects
    private let settingsDefaults: UserDefaults
    private(set) var profileLibrary = TerminalProfileLibrary()
    private(set) var settingsWindowController: SettingsWindowController?
    private var profileLibraryAvailable = true
    private weak var profilesMenu: NSMenu?
    private weak var attentionMenu: NSMenu?
    private weak var fontPanelTarget: TerminalWindowController?
    private var pendingSecureKeyboardFailure: SecureKeyboardFailure?
    private var externalRequestsReady = false
    private var pendingExternalEvents: [ExternalEvent] = []
    private var isPresentingExternalEvent = false
    private var externalEventGeneration: UInt64 = 0
    private var hasQueuedOverflowError = false
    private var pendingCommandNotificationFailure: CommandNotificationFailure?
    /// What new windows' shells inherit; nil means the app's own environment.
    private let shellEnvironment: [String: String]?

    init(
        secureKeyboardEntry: SecureKeyboardEntry = SecureKeyboardEntry(),
        profileStore: TerminalProfileStore = TerminalProfileStore(),
        commandNotifications: CommandNotifications = CommandNotifications(),
        focusedOutputAnnouncements: FocusedOutputAnnouncements? = nil,
        soundEffects: SoundEffects? = nil,
        settingsDefaults: UserDefaults = .standard,
        shellEnvironment: [String: String]? = nil
    ) {
        self.shellEnvironment = shellEnvironment
        self.secureKeyboardEntry = secureKeyboardEntry
        self.profileStore = profileStore
        self.commandNotifications = commandNotifications
        self.focusedOutputAnnouncements =
            focusedOutputAnnouncements ?? FocusedOutputAnnouncements(defaults: settingsDefaults)
        self.soundEffects = soundEffects ?? SoundEffects(defaults: settingsDefaults)
        self.settingsDefaults = settingsDefaults
        super.init()
        self.soundEffects.isPaneStillWaiting = { [weak self] paneID in
            self?.windows.contains { controller in
                controller.navigator.entries.contains {
                    $0.id == paneID && $0.status.phase == .needsInput
                }
            } == true
        }
        self.focusedOutputAnnouncements.isCurrentPane = { [weak self] pane in
            self?.currentFocusedTerminalPane() === pane
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowDidEndSheet(_:)),
            name: NSWindow.didEndSheetNotification, object: nil)
        secureKeyboardEntry.onFailure = { [weak self] failure in
            self?.reportSecureKeyboardFailure(failure)
        }
        commandNotifications.targets = { [weak self] in
            Set(self?.windows.flatMap { $0.grid.processMonitoringTargets } ?? [])
        }
        commandNotifications.onFailure = { [weak self] failure in
            self?.pendingCommandNotificationFailure = failure
            self?.presentCommandNotificationFailure()
        }
        commandNotifications.onStateChanged = { [weak self] in
            self?.settingsWindowController?.refresh()
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        var profileError: Error?
        do {
            try loadProfileLibrary()
        } catch {
            profileLibraryAvailable = false
            profileError = error
        }
        makeMainMenu()
        let controller = openWindow()
        if let profileError {
            reportProfileFailure(profileError, for: controller)
        } else if profileLibrary.profiles.isEmpty && profileStore.shouldOfferClearDark {
            showClearDarkOffer(in: controller)
        }
        NSApp.servicesProvider = self
        prepareExternalRequests()
        commandNotifications.start()
        refreshSecureKeyboardState()
        refreshFocusedOutputAnnouncements()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count <= 32, pendingExternalEvents.count + urls.count <= 32 else {
            if !hasQueuedOverflowError {
                pendingExternalEvents.append(.failure(.tooManyRequests))
                hasQueuedOverflowError = true
            }
            presentNextExternalEvent()
            return
        }
        for url in urls {
            do {
                pendingExternalEvents.append(.request(try ExternalRequest(url: url)))
            } catch let error as ExternalRequestError {
                Self.integrationLogger.error("Rejected an invalid external open request.")
                pendingExternalEvents.append(.failure(error))
            } catch {
                Self.integrationLogger.error("Could not read an external open request.")
                pendingExternalEvents.append(.failure(.unsupportedURL))
            }
        }
        presentNextExternalEvent()
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        addMenuItem("New Window", key: "", action: #selector(newWindow(_:)), to: menu)
        return menu
    }

    @objc(openFolder:userData:error:)
    func openFolder(
        _ pasteboard: NSPasteboard, userData: String?,
        error errorPointer: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) {
        do {
            let directory = try ExternalRequest.folder(from: pasteboard)
            openWindow(workingDirectory: directory)
        } catch {
            Self.integrationLogger.error("Could not open the requested Finder folder.")
            errorPointer?.pointee = error.localizedDescription as NSString
        }
    }

    func prepareExternalRequests() {
        externalRequestsReady = true
        presentNextExternalEvent()
    }

    @objc private func windowDidEndSheet(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.presentPendingSecureKeyboardFailure()
            self?.presentCommandNotificationFailure()
            self?.presentNextExternalEvent()
        }
    }

    private func presentNextExternalEvent() {
        guard externalRequestsReady, !isPresentingExternalEvent, !pendingExternalEvents.isEmpty
        else { return }
        let controller = activeWindow ?? windows.last ?? openWindow()
        guard let window = controller.window,
            window.attachedSheet == nil
        else { return }
        let event = pendingExternalEvents.removeFirst()
        isPresentingExternalEvent = true
        externalEventGeneration &+= 1
        let generation = externalEventGeneration

        switch event {
        case .failure(let error):
            if case .tooManyRequests = error { hasQueuedOverflowError = false }
            let alert = NSAlert()
            alert.messageText = "Could not open request"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.beginSheetModal(for: window) { [weak self] _ in
                self?.finishExternalEvent(generation: generation)
            }
        case .request(let request):
            let finish: (Bool) -> Void = { [weak self, weak controller] confirmed in
                guard let self, self.isPresentingExternalEvent,
                    self.externalEventGeneration == generation
                else { return }
                if confirmed, let controller,
                    self.windows.contains(where: { $0 === controller })
                {
                    do {
                        let configuration = try request.validatedLaunch()
                        if let externalLaunchHandler = self.externalLaunchHandler {
                            externalLaunchHandler(request)
                        } else {
                            self.openWindow(
                                workingDirectory: configuration.workingDirectory,
                                launch: configuration.launch)
                        }
                    } catch let error as ExternalRequestError {
                        Self.integrationLogger.error(
                            "The requested command is no longer available.")
                        self.pendingExternalEvents.insert(.failure(error), at: 0)
                    } catch {
                        Self.integrationLogger.error("Could not prepare an external request.")
                        self.pendingExternalEvents.insert(.failure(.unsupportedURL), at: 0)
                    }
                }
                self.finishExternalEvent(generation: generation)
            }
            if let externalConfirmationHandler {
                externalConfirmationHandler(request, finish)
                return
            }
            let alert = NSAlert()
            alert.alertStyle = .warning
            let action: String
            switch request {
            case .commandFile(let url):
                alert.messageText = "Run this command file?"
                alert.informativeText =
                    "\(url.path)\n\nThis file can run commands and modify files. "
                    + "Run it only if you trust it."
                action = "Run"
            case .ssh(let destination):
                alert.messageText = "Connect to \(destination.displayName)?"
                alert.informativeText =
                    "This starts an SSH connection. Connect only if you trust the destination."
                action = "Connect"
            }
            alert.addButton(withTitle: action).keyEquivalent = ""
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            alert.beginSheetModal(for: window) { response in
                finish(response == .alertFirstButtonReturn)
            }
        }
    }

    private func finishExternalEvent(generation: UInt64) {
        guard isPresentingExternalEvent, externalEventGeneration == generation else { return }
        isPresentingExternalEvent = false
        DispatchQueue.main.async { [weak self] in
            self?.presentNextExternalEvent()
        }
    }

    func applicationDidBecomeActive(_: Notification) {
        presentCommandNotificationFailure()
        refreshSecureKeyboardState()
        refreshFocusedOutputAnnouncements()
    }

    func applicationDidResignActive(_: Notification) {
        secureKeyboardEntry.setEligible(false)
        focusedOutputAnnouncements.update(pane: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }

    func applicationShouldSaveSecureApplicationState(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldRestoreSecureApplicationState(_: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard
            !windows.contains(where: {
                $0.hasPendingCloseConfirmation || $0.hasPendingClipboardConfirmation
            })
        else {
            NSSound.beep()
            return .terminateCancel
        }
        var risk = PaneCloseRisk.idle
        for controller in windows {
            switch controller.grid.closeRisk() {
            case .activeProcess:
                risk = .activeProcess
            case .unknown where risk == .idle:
                risk = .unknown
            case .unknown, .idle:
                break
            }
        }
        guard risk != .idle else {
            return .terminateNow
        }
        let confirmed =
            quitConfirmationHandler?(risk)
            ?? (closeAlert(action: .quit, risk: risk).runModal() == .alertFirstButtonReturn)
        return confirmed ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_: Notification) {
        commandNotifications.shutdown()
        secureKeyboardEntry.shutdown()
        focusedOutputAnnouncements.shutdown()
        soundEffects.shutdown()
        for controller in windows {
            controller.grid.terminateSessions()
        }
    }

    @objc private func newPane(_: Any?) {
        activeWindow?.grid.addPane()
    }

    @objc private func toggleTerminalClipboardWrites(_: Any?) {
        activeWindow?.toggleTerminalClipboardWrites()
    }

    @objc private func toggleSecureKeyboardEntry(_: Any?) {
        setSecureKeyboardRequested(!secureKeyboardEntry.isRequested)
    }

    private func setSecureKeyboardRequested(_ requested: Bool) {
        let previous = secureKeyboardEntry.isRequested
        refreshSecureKeyboardState()
        if secureKeyboardEntry.isRequested == previous,
            secureKeyboardEntry.isRequested != requested
        {
            secureKeyboardEntry.toggle()
        }
        settingsWindowController?.refresh()
    }

    @objc private func toggleCommandCompletionNotifications(_: Any?) {
        commandNotifications.toggle()
    }

    @objc private func toggleSoundEffects(_: Any?) {
        let prefs = SoundPreferences(defaults: settingsDefaults)
        setSoundsEnabled(!prefs.isEnabled)
    }

    private func setSoundsEnabled(_ enabled: Bool) {
        let prefs = SoundPreferences(defaults: settingsDefaults)
        prefs.isEnabled = enabled
        if !enabled { soundEffects.stopPreview() }
        for window in windows { window.navigatorPreferencesChanged() }
        settingsWindowController?.refresh()
    }

    private func applyEmulationPreferences() {
        let settings = TerminalEmulationPreferences(defaults: settingsDefaults).settings
        for window in windows {
            window.grid.applyEmulationSettings(settings)
        }
        settingsWindowController?.refresh()
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: AboutCredits.panelOptions())
    }

    @objc private func showSettings(_ sender: Any?) {
        let controller = settingsController()
        controller.refresh()
        controller.showWindow(sender)
        refreshSecureKeyboardState()
        presentPendingSecureKeyboardFailure()
        presentCommandNotificationFailure()
    }

    func settingsController() -> SettingsWindowController {
        if let settingsWindowController { return settingsWindowController }
        let controller = SettingsWindowController(
            defaults: settingsDefaults,
            soundEffects: soundEffects,
            currentState: { [weak self] in
                guard let self else { return nil }
                let emulation = TerminalEmulationPreferences(defaults: self.settingsDefaults)
                let sounds = SoundPreferences(defaults: self.settingsDefaults)
                let navigator = NavigatorPreferences(defaults: self.settingsDefaults)
                return TerminalSettingsState(
                    profiles: self.profileLibrary.profiles,
                    defaultProfileID: self.profileLibrary.activeID,
                    profilesAvailable: self.profileLibraryAvailable,
                    cursorStyle: emulation.cursorStyle,
                    optionKey: emulation.optionKey,
                    bellMode: emulation.bellMode,
                    scrollbackLines: emulation.scrollbackLines,
                    secureKeyboard: self.secureKeyboardEntry.isRequested,
                    notifications: self.commandNotifications.isEnabled,
                    checkingNotifications: self.commandNotifications.isCheckingPermission,
                    soundsEnabled: sounds.isEnabled,
                    urgentSoundsEnabled: sounds.urgentEnabled,
                    completionSoundsEnabled: sounds.completionEnabled,
                    activitySoundsEnabled: sounds.activityEnabled,
                    muteSubtleWhenFocused: sounds.muteSubtleWhenFocused,
                    soundVolume: sounds.volume,
                    focusedOutputAnnouncements: self.focusedOutputAnnouncements.isEnabled,
                    navigatorDensity: navigator.density,
                    navigatorReadsSessionFiles: navigator.readsSessionFiles)
            },
            actions: SettingsActions(
                setDefaultProfile: { [weak self] id in
                    try self?.setDefaultProfile(id)
                },
                importTerminalPreferences: { [weak self] in
                    self?.importTerminalPreferences(nil)
                },
                importTerminalFile: { [weak self] in
                    self?.importTerminalFile(nil)
                },
                importClearDark: { [weak self] in
                    self?.importClearDark(nil)
                },
                setCursorStyle: { [weak self] style in
                    guard let self else { return }
                    TerminalEmulationPreferences(defaults: self.settingsDefaults).cursorStyle =
                        style
                    self.applyEmulationPreferences()
                },
                setOptionKey: { [weak self] behavior in
                    guard let self else { return }
                    TerminalEmulationPreferences(defaults: self.settingsDefaults).optionKey =
                        behavior
                    self.applyEmulationPreferences()
                },
                setBellMode: { [weak self] mode in
                    guard let self else { return }
                    TerminalEmulationPreferences(defaults: self.settingsDefaults).bellMode = mode
                    self.applyEmulationPreferences()
                },
                setScrollbackLines: { [weak self] lines in
                    guard let self else { return }
                    TerminalEmulationPreferences(defaults: self.settingsDefaults).scrollbackLines =
                        lines
                    self.applyEmulationPreferences()
                },
                setSecureKeyboard: { [weak self] requested in
                    self?.setSecureKeyboardRequested(requested)
                },
                setNotifications: { [weak self] enabled in
                    guard let self, self.commandNotifications.isEnabled != enabled else { return }
                    self.commandNotifications.toggle()
                },
                setSoundsEnabled: { [weak self] enabled in
                    self?.setSoundsEnabled(enabled)
                },
                setSoundCategoryEnabled: { [weak self] category, enabled in
                    guard let self else { return }
                    let prefs = SoundPreferences(defaults: self.settingsDefaults)
                    switch category {
                    case .urgent: prefs.urgentEnabled = enabled
                    case .completion: prefs.completionEnabled = enabled
                    case .activity: prefs.activityEnabled = enabled
                    case .bell: break
                    }
                    self.settingsWindowController?.refresh()
                },
                setMuteSubtleWhenFocused: { [weak self] enabled in
                    guard let self else { return }
                    SoundPreferences(defaults: self.settingsDefaults).muteSubtleWhenFocused =
                        enabled
                    self.settingsWindowController?.refresh()
                },
                setSoundVolume: { [weak self] volume in
                    guard let self else { return }
                    SoundPreferences(defaults: self.settingsDefaults).volume = volume
                    self.settingsWindowController?.refresh()
                },
                previewSound: { [weak self] cue in
                    self?.soundEffects.preview(cue)
                },
                stopSoundPreview: { [weak self] in
                    self?.soundEffects.stopPreview()
                },
                setFocusedOutputAnnouncements: { [weak self] enabled in
                    guard let self else { return }
                    self.focusedOutputAnnouncements.isEnabled = enabled
                    self.refreshFocusedOutputAnnouncements()
                },
                setNavigatorDensity: { [weak self] density in
                    guard let self else { return }
                    NavigatorPreferences(defaults: self.settingsDefaults).density = density
                    for window in self.windows { window.navigatorPreferencesChanged() }
                },
                setNavigatorReadsSessionFiles: { [weak self] enabled in
                    guard let self else { return }
                    NavigatorPreferences(defaults: self.settingsDefaults).readsSessionFiles =
                        enabled
                    for window in self.windows { window.navigatorPreferencesChanged() }
                }
            )
        )
        controller.model.hasActiveWindow = { [weak self] in
            self?.targetTerminalWindow != nil
        }
        settingsWindowController = controller
        return controller
    }

    @objc private func newWindow(_: Any?) {
        openWindow()
    }

    @objc private func closePane(_: Any?) {
        activeWindow?.grid.closeFocusedPane()
    }

    @objc private func reopenClosedPane(_: Any?) {
        activeWindow?.grid.reopenLastClosedPane()
    }

    @objc private func zoomPane(_: Any?) {
        activeWindow?.grid.toggleZoom()
    }

    @objc private func showFonts(_ sender: Any?) {
        guard let controller = activeWindow else { return }
        fontPanelTarget = controller
        let manager = NSFontManager.shared
        manager.target = self
        manager.setSelectedFont(controller.grid.terminalFont, isMultiple: false)
        manager.orderFrontFontPanel(sender)
    }

    @objc func changeFont(_ sender: Any?) {
        guard let controller = fontPanelTarget,
            windows.contains(where: { $0 === controller })
        else {
            NSSound.beep()
            return
        }
        let manager = (sender as? NSFontManager) ?? NSFontManager.shared
        let font = manager.convert(controller.grid.terminalFont)
        guard controller.grid.setTerminalFont(font) else {
            manager.setSelectedFont(controller.grid.terminalFont, isMultiple: false)
            let alert = NSAlert()
            alert.messageText = "Choose a monospaced font"
            alert.informativeText =
                "Terminal panes require a fixed-width font between 10 and 72 points."
            alert.addButton(withTitle: "Choose Font")
            if let panel = manager.fontPanel(false), panel.isVisible, panel.attachedSheet == nil {
                alert.beginSheetModal(for: panel)
            } else if let window = controller.window, window.attachedSheet == nil {
                alert.beginSheetModal(for: window)
            } else {
                NSSound.beep()
            }
            return
        }
    }

    @objc private func increaseFontSize(_: Any?) {
        adjustFontSize(by: 1)
    }

    @objc private func decreaseFontSize(_: Any?) {
        adjustFontSize(by: -1)
    }

    @objc private func resetFontSize(_: Any?) {
        guard let controller = activeWindow else { return }
        setFontSize(NSFont.systemFontSize, for: controller)
    }

    private func adjustFontSize(by delta: CGFloat) {
        guard let controller = activeWindow else { return }
        setFontSize(controller.grid.terminalFont.pointSize + delta, for: controller)
    }

    private func setFontSize(_ size: CGFloat, for controller: TerminalWindowController) {
        let manager = NSFontManager.shared
        let font = manager.convert(controller.grid.terminalFont, toSize: size)
        guard controller.grid.setTerminalFont(font) else {
            NSSound.beep()
            return
        }
        if fontPanelTarget === controller, manager.fontPanel(false)?.isVisible == true {
            manager.setSelectedFont(font, isMultiple: false)
        }
    }

    @objc private func toggleTranslucentBackground(_: Any?) {
        activeWindow?.toggleTranslucentBackground()
    }

    @objc private func importTerminalPreferences(_: Any?) {
        guard profileLibraryAvailable, let controller = targetTerminalWindow,
            let window = controller.window,
            window.attachedSheet == nil
        else {
            soundEffects.nudge()
            return
        }
        do {
            let profiles = try savedTerminalProfiles()
            let names = profiles.keys.sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
            let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26))
            popup.addItems(withTitles: names)
            let alert = NSAlert()
            alert.messageText = "Import a Terminal profile"
            alert.informativeText =
                "Only the font, text, background, selection, and ANSI colors are imported. "
                + "Commands and other settings are not applied."
            alert.accessoryView = popup
            alert.addButton(withTitle: "Import")
            alert.addButton(withTitle: "Cancel")
            alert.beginSheetModal(for: window) { [weak self, weak controller] response in
                guard response == .alertFirstButtonReturn, let self, let controller,
                    self.windows.contains(where: { $0 === controller }),
                    let name = popup.titleOfSelectedItem
                else { return }
                do {
                    guard let profile = profiles[name] as? [String: Any] else {
                        throw TerminalProfileSourceError.invalidProfile
                    }
                    let result = try TerminalProfileImporter.readProfile(profile)
                    try self.importProfile(result, named: name, into: controller)
                } catch {
                    self.reportProfileFailure(error, for: controller)
                }
            }
        } catch {
            reportProfileFailure(error, for: controller)
        }
    }

    @objc private func importTerminalFile(_: Any?) {
        guard profileLibraryAvailable, let controller = targetTerminalWindow,
            let window = controller.window,
            window.attachedSheet == nil
        else {
            soundEffects.nudge()
            return
        }
        guard let type = UTType(filenameExtension: "terminal") else {
            reportProfileFailure(TerminalProfileSourceError.unsupportedFileType, for: controller)
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        panel.message =
            "Import appearance settings only. Commands and other settings are not applied."
        panel.beginSheetModal(for: window) { [weak self, weak controller] response in
            guard response == .OK, let self, let controller,
                self.windows.contains(where: { $0 === controller }), let url = panel.url
            else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let result = try TerminalProfileImporter.readFile(at: url)
                try self.importProfile(
                    result, named: url.deletingPathExtension().lastPathComponent, into: controller)
            } catch {
                self.reportProfileFailure(error, for: controller)
            }
        }
    }

    @objc private func importClearDark(_: Any?) {
        guard profileLibraryAvailable, let controller = targetTerminalWindow else {
            soundEffects.nudge()
            return
        }
        do {
            try importClearDark(into: controller)
        } catch {
            reportProfileFailure(error, for: controller)
        }
    }

    @objc private func selectProfile(_ sender: NSMenuItem) {
        guard profileLibraryAvailable, let controller = activeWindow else {
            NSSound.beep()
            return
        }
        do {
            let id: UUID?
            if let value = sender.representedObject {
                guard let string = value as? String, let selected = UUID(uuidString: string) else {
                    throw TerminalProfileSourceError.invalidProfile
                }
                id = selected
            } else {
                id = nil
            }
            try activateProfile(id: id, in: controller)
        } catch {
            reportProfileFailure(error, for: controller)
        }
    }

    func activateProfile(id: UUID?, in controller: TerminalWindowController) throws {
        var updated = profileLibrary
        let theme: TerminalTheme
        if let id {
            guard let profile = updated.profiles.first(where: { $0.id == id }) else {
                throw TerminalProfileSourceError.invalidProfile
            }
            updated.activeID = id
            theme = profile.theme
        } else {
            let font = NSFont.monospacedSystemFont(
                ofSize: NSFont.systemFontSize, weight: .regular)
            updated.activeID = nil
            theme = TerminalTheme(fontName: font.fontName, fontSize: font.pointSize)
        }
        try applyProfile(theme, library: updated, to: controller)
        finishClearDarkOffer()
    }

    func setDefaultProfile(_ id: UUID?) throws {
        guard profileLibraryAvailable,
            id == nil || profileLibrary.profiles.contains(where: { $0.id == id })
        else {
            throw TerminalProfileSourceError.invalidProfile
        }
        var updated = profileLibrary
        updated.activeID = id
        let data = try profileStore.prepare(updated)
        profileStore.savePrepared(data)
        profileLibrary = updated
        updateProfilesMenu()
        finishClearDarkOffer()
    }

    private func showClearDarkOffer(in controller: TerminalWindowController) {
        controller.showClearDarkOffer(
            onUse: { [weak self, weak controller] in
                guard let self, let controller,
                    self.windows.contains(where: { $0 === controller })
                else { return }
                do {
                    try self.importClearDark(into: controller)
                } catch {
                    self.reportProfileFailure(error, for: controller)
                }
            },
            onDismiss: { [weak self, weak controller] in
                self?.profileStore.finishClearDarkOffer()
                controller?.dismissClearDarkOffer()
            })
    }

    private func importClearDark(into controller: TerminalWindowController) throws {
        let result = try TerminalProfileImporter.readFile(at: Self.clearDarkURL)
        try importProfile(result, named: "Clear Dark", into: controller)
    }

    private func finishClearDarkOffer() {
        profileStore.finishClearDarkOffer()
        for controller in windows {
            controller.dismissClearDarkOffer()
        }
    }

    func importProfile(
        _ result: TerminalProfileImportResult, named name: String,
        into controller: TerminalWindowController
    ) throws {
        guard !name.isEmpty, name.count <= 256 else {
            throw TerminalProfileSourceError.invalidProfileName
        }
        let profile = SavedTerminalProfile(id: UUID(), name: name, theme: result.theme)
        var updated = profileLibrary
        updated.profiles.append(profile)
        updated.activeID = profile.id
        try applyProfile(result.theme, library: updated, to: controller)
        finishClearDarkOffer()
        if !result.warnings.isEmpty {
            presentProfileMessage(
                title: "Profile imported with changes",
                text: result.warnings.joined(separator: "\n"), for: controller)
        }
    }

    private func applyProfile(
        _ theme: TerminalTheme, library: TerminalProfileLibrary,
        to controller: TerminalWindowController
    ) throws {
        let data = try profileStore.prepare(library)
        try controller.applyTheme(theme, profileID: library.activeID)
        profileStore.savePrepared(data)
        profileLibrary = library
        updateProfilesMenu()
    }

    func configureWindow(_ controller: TerminalWindowController) throws {
        if let profile = profileLibrary.activeProfile {
            try controller.applyTheme(
                profile.theme, profileID: profile.id, enableProfileTranslucency: false)
        }
    }

    func loadProfileLibrary() throws {
        profileLibrary = try profileStore.load()
    }

    private func reportProfileFailure(_ error: Error, for controller: TerminalWindowController) {
        Self.profileLogger.error("Terminal profile operation failed.")
        presentProfileMessage(
            title: "Could not use the Terminal profile", text: error.localizedDescription,
            for: controller)
    }

    private func presentProfileMessage(
        title: String, text: String, for controller: TerminalWindowController
    ) {
        guard let window = controller.window else {
            NSSound.beep()
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        if window.attachedSheet == nil {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    private func updateProfilesMenu() {
        settingsWindowController?.refresh()
        guard let profilesMenu else { return }
        profilesMenu.removeAllItems()
        addMenuItem(
            "System Appearance", key: "", action: #selector(selectProfile(_:)), to: profilesMenu)
        if !profileLibrary.profiles.isEmpty {
            profilesMenu.addItem(.separator())
        }
        for profile in profileLibrary.profiles {
            let item = addMenuItem(
                profile.name, key: "", action: #selector(selectProfile(_:)), to: profilesMenu)
            item.representedObject = profile.id.uuidString
        }
    }

    func profileMenuItem(_ item: NSMenuItem, isSelectedIn controller: TerminalWindowController)
        -> Bool
    {
        guard let value = item.representedObject else { return controller.profileID == nil }
        guard let string = value as? String, let id = UUID(uuidString: string) else { return false }
        return id == controller.profileID
    }

    @objc private func focusNumberedPane(_ sender: NSMenuItem) {
        activeWindow?.grid.focusNumberedPane(sender.tag)
    }

    @objc private func focusNextPane(_: Any?) {
        activeWindow?.grid.focusAdjacentPane(forward: true)
    }

    @objc private func focusPreviousPane(_: Any?) {
        activeWindow?.grid.focusAdjacentPane(forward: false)
    }

    // MARK: Navigator

    private struct AttentionItem {
        let controller: TerminalWindowController
        let entry: NavigatorEntry
    }

    /// Every pane in every window that needs the operator, most urgent and longest-waiting first.
    private func attentionItems() -> [AttentionItem] {
        windows.flatMap { controller in
            controller.navigator.entries
                .filter { $0.attentionLevel != .none }
                .map { AttentionItem(controller: controller, entry: $0) }
        }
        .sorted {
            if $0.entry.attentionLevel != $1.entry.attentionLevel {
                return $0.entry.attentionLevel > $1.entry.attentionLevel
            }
            return $0.entry.status.since < $1.entry.status.since
        }
    }

    private func reveal(_ item: AttentionItem) {
        guard let window = item.controller.window else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        item.controller.navigator.focus(item.entry.id)
    }

    @objc private func toggleNavigator(_: Any?) {
        activeWindow?.toggleNavigator()
    }

    @objc private func useAutomaticNavigator(_: Any?) {
        activeWindow?.useAutomaticNavigator()
    }

    @objc private func focusNextPaneNeedingYou(_: Any?) {
        let items = attentionItems()
        guard !items.isEmpty else {
            NSSound.beep()
            return
        }
        let current = activeWindow.flatMap { controller in
            controller.grid.focusedPaneID.map { (controller, $0) }
        }
        let index = items.firstIndex {
            $0.controller === current?.0 && $0.entry.id == current?.1
        }
        reveal(index.map { items[($0 + 1) % items.count] } ?? items[0])
    }

    @objc private func jumpToAttentionPane(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? AttentionTarget,
            let controller = target.controller,
            let entry = controller.navigator.entries.first(where: { $0.id == target.paneID })
        else { return }
        reveal(AttentionItem(controller: controller, entry: entry))
    }

    /// Mirrors how many panes need an answer on the Dock icon, across every window.
    func refreshAttention() {
        let count = windows.reduce(0) { $0 + $1.attentionSummary.badgeCount }
        let label = count > 0 ? "\(count)" : nil
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === attentionMenu else { return }
        menu.removeAllItems()
        let items = attentionItems()
        guard !items.isEmpty else {
            let empty = NSMenuItem(title: "No Panes Need You", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            return
        }
        for item in items.prefix(30) {
            let style = PaneStatusStyle(item.entry.status)
            let multiple = windows.count > 1
            let windowName = multiple ? " (\(item.controller.window?.title ?? "Window"))" : ""
            let title =
                "Pane \(item.entry.number) · \(item.entry.displayTitle) — \(style.title)\(windowName)"
            let menuItem = NSMenuItem(
                title: title, action: #selector(jumpToAttentionPane(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.image = PaneStatusStyle.symbolImage(
                style.symbol, description: style.title, size: 13)
            menuItem.representedObject = AttentionTarget(
                controller: item.controller, paneID: item.entry.id)
            menu.addItem(menuItem)
        }
    }

    @objc private func focusLeftPane(_: Any?) {
        activeWindow?.grid.focusPane(in: .left)
    }

    @objc private func focusRightPane(_: Any?) {
        activeWindow?.grid.focusPane(in: .right)
    }

    @objc private func focusUpPane(_: Any?) {
        activeWindow?.grid.focusPane(in: .up)
    }

    @objc private func focusDownPane(_: Any?) {
        activeWindow?.grid.focusPane(in: .down)
    }

    @objc private func swapPaneLeft(_: Any?) {
        activeWindow?.grid.swapFocusedPane(in: .left)
    }

    @objc private func swapPaneRight(_: Any?) {
        activeWindow?.grid.swapFocusedPane(in: .right)
    }

    @objc private func swapPaneUp(_: Any?) {
        activeWindow?.grid.swapFocusedPane(in: .up)
    }

    @objc private func swapPaneDown(_: Any?) {
        activeWindow?.grid.swapFocusedPane(in: .down)
    }

    @objc private func moveDividerLeft(_: Any?) {
        activeWindow?.grid.moveFocusedDivider(in: .left)
    }

    @objc private func moveDividerRight(_: Any?) {
        activeWindow?.grid.moveFocusedDivider(in: .right)
    }

    @objc private func moveDividerUp(_: Any?) {
        activeWindow?.grid.moveFocusedDivider(in: .up)
    }

    @objc private func moveDividerDown(_: Any?) {
        activeWindow?.grid.moveFocusedDivider(in: .down)
    }

    @objc private func balancePanes(_: Any?) {
        activeWindow?.grid.balanceLayout()
    }

    private var activeWindow: TerminalWindowController? {
        windows.first { $0.window === NSApp.keyWindow }
    }

    private var targetTerminalWindow: TerminalWindowController? {
        activeWindow ?? windows.first { $0.window?.isMainWindow == true } ?? windows.last
    }

    private func currentFocusedTerminalPane() -> TerminalPaneView? {
        let context = focusedPaneContext()
        guard context.applicationIsActive, context.windowIsKey,
            let window = context.keyWindow,
            let controller = windows.first(where: { $0.window === window })
        else { return nil }
        return controller.grid.terminalPane(forResponder: window.firstResponder)
    }

    private func refreshFocusedOutputAnnouncements() {
        focusedOutputAnnouncements.update(pane: currentFocusedTerminalPane())
    }

    private func refreshSecureKeyboardState() {
        let controller = activeWindow
        let window = controller?.window
        let eligible =
            NSApp.isActive && window?.isKeyWindow == true
            && controller?.grid.containsTerminalResponder(window?.firstResponder) == true
        secureKeyboardEntry.setEligible(eligible)
        settingsWindowController?.refresh()
        presentPendingSecureKeyboardFailure()
    }

    private func reportSecureKeyboardFailure(_ failure: SecureKeyboardFailure) {
        Self.logger.error(
            "Secure Keyboard Entry \(String(describing: failure.operation), privacy: .public) failed with status \(failure.status, privacy: .public)."
        )
        pendingSecureKeyboardFailure = failure
        NSSound.beep()
        DispatchQueue.main.async { [weak self] in
            self?.presentPendingSecureKeyboardFailure()
        }
    }

    private func presentPendingSecureKeyboardFailure() {
        guard NSApp.isActive, let failure = pendingSecureKeyboardFailure,
            let window = activeErrorWindow, window.attachedSheet == nil
        else { return }
        pendingSecureKeyboardFailure = nil
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch failure.operation {
        case .enable:
            alert.messageText = "Could not enable Secure Keyboard Entry"
            alert.informativeText =
                "Keyboard input may not be protected. Try enabling it again. "
                + "System error: \(failure.status)."
        case .disable:
            alert.messageText = "Could not disable Secure Keyboard Entry"
            alert.informativeText =
                "Secure input may still be active and affect other apps. Try disabling it again. "
                + "System error: \(failure.status)."
        }
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }

    private func presentCommandNotificationFailure() {
        guard NSApp.isActive, let failure = pendingCommandNotificationFailure,
            let window = activeErrorWindow, window.attachedSheet == nil
        else { return }
        pendingCommandNotificationFailure = nil
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch failure {
        case .denied:
            alert.messageText = "Could not enable command notifications"
            alert.informativeText =
                "Allow notifications for Ottno Terminal in System Settings, then enable them again."
        case .authorization:
            alert.messageText = "Could not enable command notifications"
            alert.informativeText = "macOS could not check notification permission. Try again."
        case .inspection:
            alert.messageText = "Could not monitor commands"
            alert.informativeText =
                "Ottno Terminal could not inspect running processes. Command notifications were turned off."
        case .delivery:
            alert.messageText = "Could not deliver a command notification"
            alert.informativeText =
                "Command notifications were turned off. Check notification settings and try again."
        }
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }

    private var activeErrorWindow: NSWindow? {
        if let window = settingsWindowController?.window, window.isKeyWindow {
            return window
        }
        return activeWindow?.window
    }

    @discardableResult
    private func openWindow(
        workingDirectory: String? = nil, launch: PaneLaunch = .loginShell,
        announceOverflow: Bool = false
    ) -> TerminalWindowController {
        let controller = TerminalWindowController(
            workingDirectory: workingDirectory, launch: launch,
            shellEnvironment: shellEnvironment, navigatorDefaults: settingsDefaults)
        var profileError: Error?
        do {
            try configureWindow(controller)
        } catch {
            profileError = error
        }
        return showWindow(
            controller, profileError: profileError, announceOverflow: announceOverflow)
    }

    @discardableResult
    private func showWindow(
        _ controller: TerminalWindowController, profileError: Error?,
        announceOverflow: Bool = false
    ) -> TerminalWindowController {
        trackWindow(controller)
        controller.showWindow(nil)
        if let profileError {
            reportProfileFailure(profileError, for: controller)
        }
        if announceOverflow, let window = controller.window {
            NSAccessibility.post(
                element: window,
                notification: .announcementRequested,
                userInfo: [
                    .announcement: "Opened a new window because this window is full.",
                    .priority: NSAccessibilityPriorityLevel.medium.rawValue,
                ]
            )
        }
        return controller
    }

    func trackWindow(_ controller: TerminalWindowController) {
        controller.onClose = { [weak self] closed in
            guard let self else { return }
            self.windows.removeAll { $0 === closed }
            self.refreshSecureKeyboardState()
            self.refreshFocusedOutputAnnouncements()
            self.refreshAttention()
        }
        controller.onAttentionChanged = { [weak self] in self?.refreshAttention() }
        controller.onKeyboardFocusChanged = { [weak self] in
            self?.refreshSecureKeyboardState()
            self?.refreshFocusedOutputAnnouncements()
        }
        controller.onBecomeMain = { [weak self] controller in
            guard let self else { return }
            self.fontPanelTarget = controller
            let manager = NSFontManager.shared
            if manager.fontPanel(false)?.isVisible == true {
                manager.target = self
                manager.setSelectedFont(controller.grid.terminalFont, isMultiple: false)
            }
            self.presentCommandNotificationFailure()
            self.refreshSecureKeyboardState()
        }
        controller.grid.onExternalCommandFinished = { [weak self] duration in
            self?.commandNotifications.externalCommandFinished(after: duration)
        }
        controller.grid.onTerminalBell = { [weak self] in
            self?.soundEffects.playBell()
        }
        controller.grid.onSoftNudge = { [weak self] in
            self?.soundEffects.nudge()
        }
        controller.navigator.onSoundTransitions = { [weak self] transitions in
            self?.soundEffects.handleTransitions(transitions)
        }
        controller.navigator.onToggleSoundsRequested = { [weak self] in
            self?.toggleSoundEffects(nil)
        }
        controller.navigator.onShowSettingsRequested = { [weak self] in
            self?.showSettings(nil)
        }
        controller.grid.onOverflow = { [weak self] directory in
            guard let self else {
                return false
            }
            self.openWindow(workingDirectory: directory, announceOverflow: true)
            return true
        }
        windows.append(controller)
    }

    func makeMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        addMenuItem("About Ottno Terminal", key: "", action: #selector(showAbout(_:)), to: appMenu)
        appMenu.addItem(.separator())
        addMenuItem("Settings…", key: ",", action: #selector(showSettings(_:)), to: appMenu)
        appMenu.addItem(.separator())
        addMenuItem(
            "Secure Keyboard Entry", key: "",
            action: #selector(toggleSecureKeyboardEntry(_:)), to: appMenu)
        addMenuItem(
            "Allow Terminal Clipboard Writes", key: "",
            action: #selector(toggleTerminalClipboardWrites(_:)), to: appMenu)
        addMenuItem(
            "Command Completion Notifications", key: "",
            action: #selector(toggleCommandCompletionNotifications(_:)), to: appMenu)
        addMenuItem(
            "Sound Effects", key: "",
            action: #selector(toggleSoundEffects(_:)), to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Ottno Terminal",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appItem.submenu = appMenu

        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        addMenuItem("New Pane", key: "t", action: #selector(newPane(_:)), to: fileMenu)
        addMenuItem("New Window", key: "n", action: #selector(newWindow(_:)), to: fileMenu)
        fileMenu.addItem(.separator())
        addMenuItem("Close Pane", key: "w", action: #selector(closePane(_:)), to: fileMenu)
        let closeWindow = NSMenuItem(
            title: "Close Window", action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        closeWindow.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(closeWindow)
        addMenuItem(
            "Reopen Closed Pane", key: "t", modifiers: [.command, .shift],
            action: #selector(reopenClosedPane(_:)), to: fileMenu)
        fileMenu.addItem(.separator())
        addMenuItem(
            "Import Terminal.app Profile…", key: "",
            action: #selector(importTerminalPreferences(_:)), to: fileMenu)
        addMenuItem(
            "Import .terminal File…", key: "", action: #selector(importTerminalFile(_:)),
            to: fileMenu)
        addMenuItem(
            "Import Clear Dark", key: "", action: #selector(importClearDark(_:)), to: fileMenu)
        fileItem.submenu = fileMenu

        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(
            withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(
            withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let findItem = NSMenuItem(title: "Find", action: nil, keyEquivalent: "")
        let findMenu = NSMenu(title: "Find")
        addTextFinderItem(
            "Find…", key: "f", action: .showFindInterface, to: findMenu)
        addTextFinderItem(
            "Find Next", key: "g", action: .nextMatch, to: findMenu)
        addTextFinderItem(
            "Find Previous", key: "g", modifiers: [.command, .shift],
            action: .previousMatch, to: findMenu)
        addTextFinderItem(
            "Use Selection for Find", key: "e", action: .setSearchString, to: findMenu)
        addTextFinderItem(
            "Hide Find Bar", key: "", action: .hideFindInterface, to: findMenu)
        findItem.submenu = findMenu
        editMenu.addItem(findItem)
        editItem.submenu = editMenu

        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "View")
        addMenuItem(
            "Zoom Pane",
            key: "\r",
            modifiers: [.command, .shift],
            action: #selector(zoomPane(_:)),
            to: viewMenu
        )
        viewMenu.addItem(.separator())
        addMenuItem("Show Fonts", key: "", action: #selector(showFonts(_:)), to: viewMenu)
        addMenuItem(
            "Increase Font Size", key: "+", action: #selector(increaseFontSize(_:)), to: viewMenu)
        addMenuItem(
            "Decrease Font Size", key: "-", action: #selector(decreaseFontSize(_:)), to: viewMenu)
        addMenuItem("Reset Font Size", key: "0", action: #selector(resetFontSize(_:)), to: viewMenu)
        viewMenu.addItem(.separator())
        addMenuItem(
            "Hide Navigator", key: "s", modifiers: [.command, .control],
            action: #selector(toggleNavigator(_:)), to: viewMenu)
        addMenuItem(
            "Show Navigator Automatically", key: "",
            action: #selector(useAutomaticNavigator(_:)), to: viewMenu)
        viewMenu.addItem(.separator())
        addMenuItem(
            "Translucent Background", key: "",
            action: #selector(toggleTranslucentBackground(_:)), to: viewMenu)
        viewMenu.addItem(.separator())
        let profilesItem = NSMenuItem(title: "Profiles", action: nil, keyEquivalent: "")
        let profiles = NSMenu(title: "Profiles")
        profilesItem.submenu = profiles
        viewMenu.addItem(profilesItem)
        profilesMenu = profiles
        updateProfilesMenu()
        viewItem.submenu = viewMenu

        let paneItem = NSMenuItem(title: "Pane", action: nil, keyEquivalent: "")
        mainMenu.addItem(paneItem)
        let paneMenu = NSMenu(title: "Pane")
        for number in 1...9 {
            let item = addMenuItem(
                "Focus Pane \(number)",
                key: "\(number)",
                action: #selector(focusNumberedPane(_:)),
                to: paneMenu
            )
            item.tag = number
        }
        paneMenu.addItem(.separator())
        addMenuItem(
            "Focus Next Pane", key: "]", modifiers: [.command, .shift],
            action: #selector(focusNextPane(_:)), to: paneMenu)
        addMenuItem(
            "Focus Previous Pane", key: "[", modifiers: [.command, .shift],
            action: #selector(focusPreviousPane(_:)), to: paneMenu)
        paneMenu.addItem(.separator())
        addMenuItem(
            "Focus Next Pane Needing You", key: "u", modifiers: [.command, .shift],
            action: #selector(focusNextPaneNeedingYou(_:)), to: paneMenu)
        let attentionItem = NSMenuItem(title: "Panes Needing You", action: nil, keyEquivalent: "")
        let attention = NSMenu(title: "Panes Needing You")
        attention.delegate = self
        attentionItem.submenu = attention
        paneMenu.addItem(attentionItem)
        attentionMenu = attention
        paneMenu.addItem(.separator())
        addMenuItem(
            "Focus Left", key: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            modifiers: [.command, .option], action: #selector(focusLeftPane(_:)), to: paneMenu)
        addMenuItem(
            "Focus Right", key: String(UnicodeScalar(NSRightArrowFunctionKey)!),
            modifiers: [.command, .option], action: #selector(focusRightPane(_:)), to: paneMenu)
        addMenuItem(
            "Focus Up", key: String(UnicodeScalar(NSUpArrowFunctionKey)!),
            modifiers: [.command, .option], action: #selector(focusUpPane(_:)), to: paneMenu)
        addMenuItem(
            "Focus Down", key: String(UnicodeScalar(NSDownArrowFunctionKey)!),
            modifiers: [.command, .option], action: #selector(focusDownPane(_:)), to: paneMenu)
        paneMenu.addItem(.separator())
        addMenuItem(
            "Swap Pane Left", key: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            modifiers: [.command, .option, .shift], action: #selector(swapPaneLeft(_:)),
            to: paneMenu)
        addMenuItem(
            "Swap Pane Right", key: String(UnicodeScalar(NSRightArrowFunctionKey)!),
            modifiers: [.command, .option, .shift], action: #selector(swapPaneRight(_:)),
            to: paneMenu)
        addMenuItem(
            "Swap Pane Up", key: String(UnicodeScalar(NSUpArrowFunctionKey)!),
            modifiers: [.command, .option, .shift], action: #selector(swapPaneUp(_:)),
            to: paneMenu)
        addMenuItem(
            "Swap Pane Down", key: String(UnicodeScalar(NSDownArrowFunctionKey)!),
            modifiers: [.command, .option, .shift], action: #selector(swapPaneDown(_:)),
            to: paneMenu)
        paneMenu.addItem(.separator())
        addMenuItem(
            "Move Divider Left", key: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
            modifiers: [.command, .control], action: #selector(moveDividerLeft(_:)),
            to: paneMenu)
        addMenuItem(
            "Move Divider Right", key: String(UnicodeScalar(NSRightArrowFunctionKey)!),
            modifiers: [.command, .control], action: #selector(moveDividerRight(_:)),
            to: paneMenu)
        addMenuItem(
            "Move Divider Up", key: String(UnicodeScalar(NSUpArrowFunctionKey)!),
            modifiers: [.command, .control], action: #selector(moveDividerUp(_:)),
            to: paneMenu)
        addMenuItem(
            "Move Divider Down", key: String(UnicodeScalar(NSDownArrowFunctionKey)!),
            modifiers: [.command, .control], action: #selector(moveDividerDown(_:)),
            to: paneMenu)
        addMenuItem(
            "Balance Panes", key: "0", modifiers: [.command, .control],
            action: #selector(balancePanes(_:)), to: paneMenu)
        paneItem.submenu = paneMenu

        NSApp.mainMenu = mainMenu
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(selectProfile(_:)) {
            guard let controller = activeWindow else {
                menuItem.state = .off
                return false
            }
            menuItem.state = profileMenuItem(menuItem, isSelectedIn: controller) ? .on : .off
            return profileLibraryAvailable
        }
        if menuItem.action == #selector(importTerminalPreferences(_:))
            || menuItem.action == #selector(importTerminalFile(_:))
            || menuItem.action == #selector(importClearDark(_:))
        {
            return profileLibraryAvailable && activeWindow?.window?.attachedSheet == nil
                && activeWindow != nil
        }
        if menuItem.action == #selector(toggleSecureKeyboardEntry(_:)) {
            menuItem.state = secureKeyboardEntry.isRequested ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleCommandCompletionNotifications(_:)) {
            menuItem.state = commandNotifications.isEnabled ? .on : .off
            return !commandNotifications.isCheckingPermission
        }
        if menuItem.action == #selector(toggleSoundEffects(_:)) {
            menuItem.state = SoundPreferences(defaults: settingsDefaults).isEnabled ? .on : .off
            return true
        }
        if menuItem.action == #selector(toggleTranslucentBackground(_:)) {
            menuItem.state = activeWindow?.usesTranslucentBackground == true ? .on : .off
            return activeWindow != nil
        }
        if menuItem.action == #selector(increaseFontSize(_:)) {
            return activeWindow.map {
                $0.grid.terminalFont.pointSize < TerminalGridView.maximumFontSize
            } ?? false
        }
        if menuItem.action == #selector(decreaseFontSize(_:)) {
            return activeWindow.map {
                $0.grid.terminalFont.pointSize > TerminalGridView.minimumFontSize
            } ?? false
        }
        if menuItem.action == #selector(toggleTerminalClipboardWrites(_:)) {
            menuItem.state =
                activeWindow?.grid.allowsTerminalClipboardWrites == true ? .on : .off
            return activeWindow != nil && activeWindow?.hasPendingClipboardConfirmation == false
        }
        if menuItem.action == #selector(toggleNavigator(_:)) {
            menuItem.title =
                activeWindow?.isNavigatorVisible == false ? "Show Navigator" : "Hide Navigator"
            return activeWindow != nil
        }
        if menuItem.action == #selector(focusNextPaneNeedingYou(_:)) {
            return !attentionItems().isEmpty
        }
        if menuItem.action == #selector(useAutomaticNavigator(_:)) {
            menuItem.state = activeWindow?.usesAutomaticNavigator == true ? .on : .off
            return activeWindow != nil
        }
        if menuItem.action == #selector(reopenClosedPane(_:)) {
            return activeWindow?.grid.canReopen == true
        }
        let swapActions: [(Selector, PaneFocusDirection)] = [
            (#selector(swapPaneLeft(_:)), .left), (#selector(swapPaneRight(_:)), .right),
            (#selector(swapPaneUp(_:)), .up), (#selector(swapPaneDown(_:)), .down),
        ]
        if let direction = swapActions.first(where: { $0.0 == menuItem.action })?.1 {
            return activeWindow?.grid.canSwapPane(in: direction) == true
        }
        let dividerActions: [(Selector, PaneFocusDirection)] = [
            (#selector(moveDividerLeft(_:)), .left), (#selector(moveDividerRight(_:)), .right),
            (#selector(moveDividerUp(_:)), .up), (#selector(moveDividerDown(_:)), .down),
        ]
        if let direction = dividerActions.first(where: { $0.0 == menuItem.action })?.1 {
            return activeWindow?.grid.canMoveDivider(in: direction) == true
        }
        if menuItem.action == #selector(balancePanes(_:)) {
            return activeWindow?.grid.canBalanceLayout == true
        }
        let windowActions: [Selector] = [
            #selector(newPane(_:)), #selector(closePane(_:)), #selector(zoomPane(_:)),
            #selector(focusNumberedPane(_:)), #selector(focusNextPane(_:)),
            #selector(focusPreviousPane(_:)), #selector(focusLeftPane(_:)),
            #selector(focusRightPane(_:)), #selector(focusUpPane(_:)),
            #selector(focusDownPane(_:)), #selector(showFonts(_:)), #selector(resetFontSize(_:)),
        ]
        if let action = menuItem.action, windowActions.contains(action) {
            return activeWindow != nil
        }
        return true
    }

    @discardableResult
    private func addMenuItem(
        _ title: String,
        key: String,
        modifiers: NSEvent.ModifierFlags = [.command],
        action: Selector,
        to menu: NSMenu
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = self
        menu.addItem(item)
        return item
    }

    @discardableResult
    private func addTextFinderItem(
        _ title: String,
        key: String,
        modifiers: NSEvent.ModifierFlags = [.command],
        action: NSTextFinder.Action,
        to menu: NSMenu
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: title, action: #selector(NSResponder.performTextFinderAction(_:)),
            keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = action.rawValue
        menu.addItem(item)
        return item
    }
}

@main
@MainActor
enum OttnoTerminalApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
    }
}
