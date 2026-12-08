import AppKit
import Foundation
import PaneNavigator

struct TerminalSettingsState {
    let profiles: [SavedTerminalProfile]
    let defaultProfileID: UUID?
    let profilesAvailable: Bool
    let secureKeyboard: Bool
    let notifications: Bool
    let checkingNotifications: Bool
    let focusedOutputAnnouncements: Bool
    let navigatorDensity: NavigatorDensity
    let navigatorReadsSessionFiles: Bool
}

@MainActor
final class SettingsTabsController: NSTabViewController {
    static let selectedPaneKey = "lastSettingsPane"
    private let defaults: UserDefaults
    private var restoredSelection = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        canPropagateSelectedChildViewControllerTitle = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func restoreSelection() {
        let saved = defaults.object(forKey: Self.selectedPaneKey) as? Int ?? 0
        selectedTabViewItemIndex = tabViewItems.indices.contains(saved) ? saved : 0
        restoredSelection = true
        updateWindowTitle()
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let tabViewItem, let index = tabViewItems.firstIndex(of: tabViewItem) else { return }
        if restoredSelection {
            defaults.set(index, forKey: Self.selectedPaneKey)
        }
        updateWindowTitle()
    }

    private func updateWindowTitle() {
        guard tabViewItems.indices.contains(selectedTabViewItemIndex) else { return }
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }
}

@MainActor
final class SettingsWindowController: NSWindowController {
    let tabs: SettingsTabsController
    let profilePopUp = NSPopUpButton()
    let secureKeyboardButton = NSButton(
        checkboxWithTitle: "Secure Keyboard Entry", target: nil, action: nil)
    let notificationsButton = NSButton(
        checkboxWithTitle: "Command completion notifications", target: nil, action: nil)
    let focusedOutputAnnouncementsButton = NSButton(
        checkboxWithTitle: "Announce focused pane output", target: nil, action: nil)
    let navigatorDensityPopUp = NSPopUpButton()
    let navigatorSessionFilesButton = NSButton(
        checkboxWithTitle: "Read agent session details", target: nil, action: nil)

    private let currentState: () -> TerminalSettingsState?
    private let setDefaultProfile: (UUID?) throws -> Void
    private let setSecureKeyboard: (Bool) -> Void
    private let setNotifications: (Bool) -> Void
    private let setFocusedOutputAnnouncements: (Bool) -> Void
    private let setNavigatorDensity: (NavigatorDensity) -> Void
    private let setNavigatorReadsSessionFiles: (Bool) -> Void

    init(
        defaults: UserDefaults,
        currentState: @escaping () -> TerminalSettingsState?,
        setDefaultProfile: @escaping (UUID?) throws -> Void,
        setSecureKeyboard: @escaping (Bool) -> Void,
        setNotifications: @escaping (Bool) -> Void,
        setFocusedOutputAnnouncements: @escaping (Bool) -> Void,
        setNavigatorDensity: @escaping (NavigatorDensity) -> Void,
        setNavigatorReadsSessionFiles: @escaping (Bool) -> Void
    ) {
        self.currentState = currentState
        self.setDefaultProfile = setDefaultProfile
        self.setSecureKeyboard = setSecureKeyboard
        self.setNotifications = setNotifications
        self.setFocusedOutputAnnouncements = setFocusedOutputAnnouncements
        self.setNavigatorDensity = setNavigatorDensity
        self.setNavigatorReadsSessionFiles = setNavigatorReadsSessionFiles
        tabs = SettingsTabsController(defaults: defaults)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 190),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        profilePopUp.target = self
        profilePopUp.action = #selector(defaultProfileChanged(_:))
        profilePopUp.setAccessibilityLabel("Default profile for new windows")
        secureKeyboardButton.target = self
        secureKeyboardButton.action = #selector(secureKeyboardChanged(_:))
        notificationsButton.target = self
        notificationsButton.action = #selector(notificationsChanged(_:))
        focusedOutputAnnouncementsButton.target = self
        focusedOutputAnnouncementsButton.action = #selector(focusedOutputAnnouncementsChanged(_:))
        navigatorDensityPopUp.target = self
        navigatorDensityPopUp.action = #selector(navigatorDensityChanged(_:))
        navigatorDensityPopUp.setAccessibilityLabel("Navigator card detail")
        for density in NavigatorDensity.allCases {
            navigatorDensityPopUp.addItem(withTitle: density.title)
            navigatorDensityPopUp.lastItem?.representedObject = density.rawValue
        }
        navigatorSessionFilesButton.target = self
        navigatorSessionFilesButton.action = #selector(navigatorSessionFilesChanged(_:))

        addPane(
            "General", symbol: "gearshape",
            views: [
                descriptionLabel(
                    "Ottno Terminal opens with one fresh pane. Windows and panes from previous sessions are not restored."
                )
            ])
        let profileLabel = NSTextField(labelWithString: "Default profile for new windows:")
        let profileRow = NSStackView(views: [profileLabel, profilePopUp])
        profileRow.orientation = .horizontal
        profileRow.spacing = 8
        addPane(
            "Appearance", symbol: "paintpalette",
            views: [
                profileRow,
                descriptionLabel(
                    "Current windows keep their appearance. Import profiles from the File menu."
                ),
            ])
        addPane(
            "Keyboard", symbol: "keyboard",
            views: [
                secureKeyboardButton,
                descriptionLabel(
                    "Protects keyboard input while a terminal pane has focus. It may interfere with accessibility and shortcut utilities."
                ),
            ])
        addPane(
            "Notifications", symbol: "bell",
            views: [
                notificationsButton,
                descriptionLabel(
                    "Ask macOS for permission and notify when an observed command running for at least 10 seconds finishes while the app is in the background. Notifications contain no command text or output."
                ),
            ])
        addPane(
            "Accessibility", symbol: "accessibility",
            views: [
                focusedOutputAnnouncementsButton,
                descriptionLabel(
                    "Announces recent terminal output while the pane is focused. Announcements may include sensitive text and may be repeated or incomplete."
                ),
            ])
        let densityRow = NSStackView(views: [
            NSTextField(labelWithString: "Card detail:"), navigatorDensityPopUp,
        ])
        densityRow.orientation = .horizontal
        densityRow.spacing = 8
        addPane(
            "Navigator", symbol: "sidebar.left",
            views: [
                densityRow,
                navigatorSessionFilesButton,
                descriptionLabel(
                    "Reads the session files of Copilot CLI, Claude Code, Codex, Antigravity CLI and Kiro CLI in ~/.copilot, ~/.claude, ~/.codex, ~/.gemini/antigravity-cli and ~/.kiro on this Mac, and checks which of them each agent has open, to show each agent's first prompt, mode and turn state. For OpenCode it reads only its permission setting in ~/.config/opencode/cli.json. Nothing is written, saved or sent anywhere. Without it, the navigator relies on terminal signals alone. A folder moved with COPILOT_HOME, CLAUDE_CONFIG_DIR, CODEX_HOME, OPENCODE_CONFIG_DIR or XDG_CONFIG_HOME is found only when Ottno itself starts with that variable set, not when only your shell profile sets it."
                ),
            ])
        window.contentViewController = tabs
        tabs.restoreSelection()
        window.center()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func refresh() {
        guard let state = currentState() else { return }
        profilePopUp.removeAllItems()
        profilePopUp.addItem(withTitle: "System Appearance")
        for profile in state.profiles {
            profilePopUp.addItem(withTitle: profile.name)
            profilePopUp.lastItem?.representedObject = profile.id.uuidString
        }
        let selectedIndex =
            state.profiles.firstIndex(where: { $0.id == state.defaultProfileID }).map { $0 + 1 }
            ?? 0
        profilePopUp.selectItem(at: selectedIndex)
        profilePopUp.isEnabled = state.profilesAvailable
        secureKeyboardButton.state = state.secureKeyboard ? .on : .off
        notificationsButton.state = state.notifications ? .on : .off
        notificationsButton.isEnabled = !state.checkingNotifications
        focusedOutputAnnouncementsButton.state = state.focusedOutputAnnouncements ? .on : .off
        navigatorSessionFilesButton.state = state.navigatorReadsSessionFiles ? .on : .off
        if let index = NavigatorDensity.allCases.firstIndex(of: state.navigatorDensity) {
            navigatorDensityPopUp.selectItem(at: index)
        }
    }

    private func addPane(_ title: String, symbol: String, views: [NSView]) {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 190))
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24),
        ])
        for view in views {
            view.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor).isActive = true
        }
        let controller = NSViewController()
        controller.title = title
        controller.view = content
        controller.preferredContentSize = content.frame.size
        let item = NSTabViewItem(viewController: controller)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        tabs.addTabViewItem(item)
    }

    private func descriptionLabel(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.textColor = .secondaryLabelColor
        return label
    }

    @objc private func defaultProfileChanged(_ sender: NSPopUpButton) {
        do {
            let id: UUID?
            if let value = sender.selectedItem?.representedObject {
                guard let string = value as? String, let selected = UUID(uuidString: string) else {
                    throw TerminalProfileSourceError.invalidProfile
                }
                id = selected
            } else {
                id = nil
            }
            try setDefaultProfile(id)
        } catch {
            presentError("Could not change the default profile", error: error)
        }
        refresh()
    }

    @objc private func secureKeyboardChanged(_ sender: NSButton) {
        setSecureKeyboard(sender.state == .on)
        refresh()
    }

    @objc private func notificationsChanged(_ sender: NSButton) {
        setNotifications(sender.state == .on)
        refresh()
    }

    @objc private func focusedOutputAnnouncementsChanged(_ sender: NSButton) {
        setFocusedOutputAnnouncements(sender.state == .on)
        refresh()
    }

    @objc private func navigatorDensityChanged(_ sender: NSPopUpButton) {
        if let raw = sender.selectedItem?.representedObject as? String,
            let density = NavigatorDensity(rawValue: raw)
        {
            setNavigatorDensity(density)
        }
        refresh()
    }

    @objc private func navigatorSessionFilesChanged(_ sender: NSButton) {
        setNavigatorReadsSessionFiles(sender.state == .on)
        refresh()
    }

    private func presentError(_ title: String, error: Error) {
        guard let window else {
            NSSound.beep()
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
}
