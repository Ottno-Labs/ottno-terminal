import AppKit
import Foundation
import Observation
import PaneNavigator
import SwiftTerm
import SwiftUI
import TerminalKit

private typealias Color = SwiftUI.Color

enum SettingsSection: Int, CaseIterable, Identifiable, Sendable {
    case general = 0
    case appearance = 1
    case keyboard = 2
    case notifications = 3
    case accessibility = 4
    case navigator = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .keyboard: "Keyboard"
        case .notifications: "Notifications"
        case .accessibility: "Accessibility"
        case .navigator: "Navigator"
        }
    }

    var subtitle: String {
        switch self {
        case .general:
            "Session lifecycle, scrollback depth, and local-only privacy guarantees."
        case .appearance:
            "Default color profiles for new windows and terminal cursor appearance."
        case .keyboard:
            "Option-as-Meta input for CLI harnesses and focus-scoped keyboard protection."
        case .notifications:
            "Mastered studio sound cues, terminal bell behavior, and background alerts."
        case .accessibility:
            "Spoken output announcements and system display accommodations."
        case .navigator:
            "Sidebar density, read-only session inspection, and supported CLI harnesses."
        }
    }

    var icon: UIIcon {
        switch self {
        case .general: .sliders
        case .appearance: .palette
        case .keyboard: .keyboard
        case .notifications: .bell
        case .accessibility: .universalAccess
        case .navigator: .tableColumns
        }
    }
}

struct TerminalSettingsState {
    let profiles: [SavedTerminalProfile]
    let defaultProfileID: UUID?
    let profilesAvailable: Bool
    let cursorStyle: CursorStyle
    let optionKey: OptionKeyBehavior
    let bellMode: TerminalBellMode
    let scrollbackLines: Int
    let secureKeyboard: Bool
    let notifications: Bool
    let checkingNotifications: Bool
    let soundsEnabled: Bool
    let urgentSoundsEnabled: Bool
    let completionSoundsEnabled: Bool
    let activitySoundsEnabled: Bool
    let muteSubtleWhenFocused: Bool
    let soundVolume: Double
    let focusedOutputAnnouncements: Bool
    let navigatorDensity: NavigatorDensity
    let navigatorReadsSessionFiles: Bool
}

struct SettingsActions {
    var setDefaultProfile: (UUID?) throws -> Void
    var importTerminalPreferences: () -> Void = {}
    var importTerminalFile: () -> Void = {}
    var importClearDark: () -> Void = {}
    var setCursorStyle: (CursorStyle) -> Void = { _ in }
    var setOptionKey: (OptionKeyBehavior) -> Void = { _ in }
    var setBellMode: (TerminalBellMode) -> Void = { _ in }
    var setScrollbackLines: (Int) -> Void = { _ in }
    var setSecureKeyboard: (Bool) -> Void
    var setNotifications: (Bool) -> Void
    var setSoundsEnabled: (Bool) -> Void = { _ in }
    var setSoundCategoryEnabled: (SoundCategory, Bool) -> Void = { _, _ in }
    var setMuteSubtleWhenFocused: (Bool) -> Void = { _ in }
    var setSoundVolume: (Double) -> Void = { _ in }
    var previewSound: (SoundCue) -> Void = { _ in }
    var stopSoundPreview: () -> Void = {}
    var setFocusedOutputAnnouncements: (Bool) -> Void
    var setNavigatorDensity: (NavigatorDensity) -> Void
    var setNavigatorReadsSessionFiles: (Bool) -> Void
}

@MainActor
@Observable
final class SettingsModel {
    static let selectedPaneKey = "lastSettingsPane"

    var selectedSection: SettingsSection {
        didSet {
            guard selectedSection != oldValue else { return }
            defaults.set(selectedSection.rawValue, forKey: Self.selectedPaneKey)
            onSectionChanged?(selectedSection)
        }
    }

    private(set) var profiles: [SavedTerminalProfile] = []
    private(set) var defaultProfileID: UUID?
    private(set) var profilesAvailable = true
    private(set) var cursorStyle: CursorStyle = .blinkBlock
    private(set) var optionKey: OptionKeyBehavior = .allKeys
    private(set) var bellMode: TerminalBellMode = .sound
    private(set) var scrollbackLines = TerminalEmulationSettings.defaultScrollback
    private(set) var secureKeyboard = false
    private(set) var notifications = false
    private(set) var checkingNotifications = false
    private(set) var soundsEnabled = true
    private(set) var urgentSoundsEnabled = true
    private(set) var completionSoundsEnabled = true
    private(set) var activitySoundsEnabled = true
    private(set) var muteSubtleWhenFocused = true
    private(set) var soundVolume = SoundPreferences.defaultVolume
    private(set) var focusedOutputAnnouncements = false
    private(set) var navigatorDensity: NavigatorDensity = .rich
    private(set) var navigatorReadsSessionFiles = true
    var hasActiveWindow: () -> Bool = { false }

    @ObservationIgnored let soundEffects: SoundEffects?
    @ObservationIgnored var onSectionChanged: ((SettingsSection) -> Void)?
    @ObservationIgnored var onError: ((String, Error) -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let currentState: () -> TerminalSettingsState?
    @ObservationIgnored private let actions: SettingsActions

    init(
        defaults: UserDefaults,
        soundEffects: SoundEffects? = nil,
        currentState: @escaping () -> TerminalSettingsState?,
        actions: SettingsActions
    ) {
        self.defaults = defaults
        self.soundEffects = soundEffects
        self.currentState = currentState
        self.actions = actions
        let saved = defaults.object(forKey: Self.selectedPaneKey) as? Int ?? 0
        selectedSection = SettingsSection(rawValue: saved) ?? .general
    }

    func refresh() {
        guard let state = currentState() else { return }
        profiles = state.profiles
        defaultProfileID = state.defaultProfileID
        profilesAvailable = state.profilesAvailable
        cursorStyle = state.cursorStyle
        optionKey = state.optionKey
        bellMode = state.bellMode
        scrollbackLines = state.scrollbackLines
        secureKeyboard = state.secureKeyboard
        notifications = state.notifications
        checkingNotifications = state.checkingNotifications
        soundsEnabled = state.soundsEnabled
        urgentSoundsEnabled = state.urgentSoundsEnabled
        completionSoundsEnabled = state.completionSoundsEnabled
        activitySoundsEnabled = state.activitySoundsEnabled
        muteSubtleWhenFocused = state.muteSubtleWhenFocused
        soundVolume = state.soundVolume
        focusedOutputAnnouncements = state.focusedOutputAnnouncements
        navigatorDensity = state.navigatorDensity
        navigatorReadsSessionFiles = state.navigatorReadsSessionFiles
    }

    func selectDefaultProfile(_ id: UUID?) {
        do {
            try actions.setDefaultProfile(id)
        } catch {
            onError?("Could not change the default profile", error)
        }
        refresh()
    }

    func importFromTerminalApp() { actions.importTerminalPreferences() }
    func importFromTerminalFile() { actions.importTerminalFile() }
    func importClearDarkProfile() { actions.importClearDark() }

    func updateCursorStyle(_ style: CursorStyle) {
        actions.setCursorStyle(style)
        refresh()
    }

    func updateOptionKey(_ behavior: OptionKeyBehavior) {
        actions.setOptionKey(behavior)
        refresh()
    }

    func updateBellMode(_ mode: TerminalBellMode) {
        actions.setBellMode(mode)
        refresh()
    }

    func updateScrollbackLines(_ lines: Int) {
        actions.setScrollbackLines(lines)
        refresh()
    }

    func updateSecureKeyboard(_ enabled: Bool) {
        actions.setSecureKeyboard(enabled)
        refresh()
    }

    func updateNotifications(_ enabled: Bool) {
        actions.setNotifications(enabled)
        refresh()
    }

    func updateSoundsEnabled(_ enabled: Bool) {
        actions.setSoundsEnabled(enabled)
        refresh()
    }

    func updateSoundCategory(_ category: SoundCategory, enabled: Bool) {
        actions.setSoundCategoryEnabled(category, enabled)
        refresh()
    }

    func isSoundCategoryEnabled(_ category: SoundCategory) -> Bool {
        switch category {
        case .urgent: urgentSoundsEnabled
        case .completion: completionSoundsEnabled
        case .activity: activitySoundsEnabled
        case .bell: bellMode == .sound || bellMode == .soundAndVisual
        }
    }

    func updateMuteSubtleWhenFocused(_ enabled: Bool) {
        actions.setMuteSubtleWhenFocused(enabled)
        refresh()
    }

    func updateSoundVolume(_ volume: Double) {
        actions.setSoundVolume(volume)
        refresh()
    }

    func togglePreview(_ cue: SoundCue) {
        if soundEffects?.previewingCue == cue {
            actions.stopSoundPreview()
        } else {
            actions.previewSound(cue)
        }
    }

    func updateFocusedOutputAnnouncements(_ enabled: Bool) {
        actions.setFocusedOutputAnnouncements(enabled)
        refresh()
    }

    func updateNavigatorDensity(_ density: NavigatorDensity) {
        actions.setNavigatorDensity(density)
        refresh()
    }

    func updateNavigatorReadsSessionFiles(_ enabled: Bool) {
        actions.setNavigatorReadsSessionFiles(enabled)
        refresh()
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let defaultSize = NSSize(width: 760, height: 560)

    let model: SettingsModel
    private let hostingController: NSHostingController<SettingsRootView>

    init(
        defaults: UserDefaults,
        soundEffects: SoundEffects? = nil,
        currentState: @escaping () -> TerminalSettingsState?,
        actions: SettingsActions
    ) {
        model = SettingsModel(
            defaults: defaults, soundEffects: soundEffects, currentState: currentState,
            actions: actions)
        hostingController = NSHostingController(rootView: SettingsRootView(model: model))
        hostingController.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.contentViewController = hostingController
        window.setContentSize(Self.defaultSize)
        window.title = model.selectedSection.title
        super.init(window: window)
        window.delegate = self

        model.onSectionChanged = { [weak self] section in
            self?.window?.title = section.title
        }
        model.onError = { [weak self] title, error in
            self?.presentError(title, error: error)
        }
        window.center()
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    func refresh() {
        model.refresh()
        window?.title = model.selectedSection.title
    }

    func windowWillClose(_ notification: Notification) {
        model.soundEffects?.stopPreview()
    }

    private func presentError(_ title: String, error: Error) {
        guard let window else {
            model.soundEffects?.nudge()
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
}

// MARK: - SwiftUI Settings View

struct SettingsRootView: View {
    @Bindable var model: SettingsModel
    @FocusState private var railFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebarRail
            Divider()
            detailPane
        }
        .frame(
            minWidth: SettingsWindowController.defaultSize.width,
            minHeight: SettingsWindowController.defaultSize.height
        )
    }

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Settings")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 10)
                .padding(.top, 14)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)

            ForEach(SettingsSection.allCases) { section in
                SidebarRailButton(
                    section: section,
                    isSelected: model.selectedSection == section,
                    action: { model.selectedSection = section }
                )
            }

            Spacer(minLength: 12)

            HStack(spacing: 6) {
                UIIconView(icon: .shieldHalved, size: 11)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text("Local-only · No network")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .frame(width: 204)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.55))
        .focusable()
        .focusEffectDisabled()
        .focused($railFocused)
        .onKeyPress(.upArrow) { moveSection(-1) }
        .onKeyPress(.downArrow) { moveSection(1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings categories")
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsPageHeader(section: model.selectedSection)
                switch model.selectedSection {
                case .general:
                    GeneralSettingsPane(model: model)
                case .appearance:
                    AppearanceSettingsPane(model: model)
                case .keyboard:
                    KeyboardSettingsPane(model: model)
                case .notifications:
                    NotificationsSettingsPane(model: model)
                case .accessibility:
                    AccessibilitySettingsPane(model: model)
                case .navigator:
                    NavigatorSettingsPane(model: model)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func moveSection(_ delta: Int) -> KeyPress.Result {
        let all = SettingsSection.allCases
        guard let index = all.firstIndex(of: model.selectedSection) else { return .ignored }
        let next = min(max(index + delta, 0), all.count - 1)
        guard next != index else { return .handled }
        model.selectedSection = all[next]
        return .handled
    }
}

private struct SidebarRailButton: View {
    let section: SettingsSection
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                UIIconView(icon: section.icon, size: 13)
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected && contrast == .increased
                            ? Color.primary.opacity(0.45) : Color.clear,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SettingsPageHeader: View {
    let section: SettingsSection

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 34, height: 34)
                UIIconView(icon: section.icon, size: 15)
                    .foregroundStyle(Color.accentColor)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(section.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Section Panes

private struct GeneralSettingsPane: View {
    @Bindable var model: SettingsModel

    private var scrollbackBinding: Binding<Int> {
        Binding(
            get: {
                ScrollbackPreset(rawValue: model.scrollbackLines)?.lines
                    ?? ScrollbackPreset.defaultPreset.lines
            },
            set: { model.updateScrollbackLines($0) }
        )
    }

    var body: some View {
        SettingsCard(title: "Terminal Buffer") {
            SettingsRow(
                icon: .terminal,
                title: "Scrollback history",
                detail: "Maximum lines retained above the viewport for new panes."
            ) {
                Picker("Scrollback history", selection: scrollbackBinding) {
                    ForEach(ScrollbackPreset.allCases, id: \.lines) { preset in
                        Text(preset.title).tag(preset.lines)
                    }
                }
                .labelsHidden()
                .frame(width: 148)
                .accessibilityLabel("Scrollback history")
            }
        }

        SettingsCard(title: "Startup & Privacy") {
            SettingsInfoRow(
                icon: .sliders,
                title: "Fresh workspace on launch",
                detail:
                    "Ottno Terminal opens with one fresh login shell. Previous windows, running commands, SSH connections, and terminal output are never restored."
            )
            SettingsDivider()
            SettingsInfoRow(
                icon: .shieldHalved,
                title: "Zero network & zero telemetry",
                detail:
                    "Ottno Terminal makes no network connections of its own. There are no analytics, crash uploads, or update checks; only programs you run in your shells use the network."
            )
        }
    }
}

private struct AppearanceSettingsPane: View {
    @Bindable var model: SettingsModel

    private var profileSelection: Binding<String> {
        Binding(
            get: { model.defaultProfileID?.uuidString ?? "" },
            set: { raw in
                let id = raw.isEmpty ? nil : UUID(uuidString: raw)
                model.selectDefaultProfile(id)
            }
        )
    }

    private var cursorSelection: Binding<String> {
        Binding(
            get: { model.cursorStyle.tagName },
            set: { tag in
                if let style = CursorStyle(tagName: tag) {
                    model.updateCursorStyle(style)
                }
            }
        )
    }

    var body: some View {
        SettingsCard(title: "Profiles") {
            SettingsRow(
                icon: .palette,
                title: "Default profile for new windows",
                detail:
                    "Open windows keep their current appearance until you switch profiles in View › Profiles."
            ) {
                Picker("Default profile for new windows", selection: profileSelection) {
                    Text("System Appearance").tag("")
                    ForEach(model.profiles, id: \.id) { profile in
                        Text(profile.name).tag(profile.id.uuidString)
                    }
                }
                .labelsHidden()
                .disabled(!model.profilesAvailable)
                .frame(width: 190)
                .accessibilityLabel("Default profile for new windows")
            }
            SettingsDivider()
            HStack(spacing: 8) {
                Button("Import from Terminal.app…") { model.importFromTerminalApp() }
                    .controlSize(.small)
                    .disabled(!model.profilesAvailable || !model.hasActiveWindow())
                Button("Import .terminal File…") { model.importFromTerminalFile() }
                    .controlSize(.small)
                    .disabled(!model.profilesAvailable || !model.hasActiveWindow())
                Button("Use Clear Dark") { model.importClearDarkProfile() }
                    .controlSize(.small)
                    .disabled(!model.profilesAvailable || !model.hasActiveWindow())
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }

        SettingsCard(title: "Cursor") {
            SettingsRow(
                icon: .iCursor,
                title: "Cursor style",
                detail:
                    "Applies to open and new panes unless a foreground program sets its own cursor shape."
            ) {
                Picker("Cursor style", selection: cursorSelection) {
                    ForEach(CursorStyle.allCases, id: \.tagName) { style in
                        Text(style.displayName).tag(style.tagName)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
                .accessibilityLabel("Cursor style")
            }
        }
    }
}

private struct KeyboardSettingsPane: View {
    @Bindable var model: SettingsModel

    private var optionKeyBinding: Binding<OptionKeyBehavior> {
        Binding(
            get: { model.optionKey },
            set: { model.updateOptionKey($0) }
        )
    }

    private var secureKeyboardBinding: Binding<Bool> {
        Binding(
            get: { model.secureKeyboard },
            set: { model.updateSecureKeyboard($0) }
        )
    }

    var body: some View {
        SettingsCard(title: "CLI Harness Input") {
            SettingsRow(
                icon: .keyboard,
                title: "Option key as Meta",
                detail: model.optionKey.summary
            ) {
                Picker("Option key as Meta", selection: optionKeyBinding) {
                    ForEach(OptionKeyBehavior.allCases, id: \.self) { behavior in
                        Text(behavior.title).tag(behavior)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
                .accessibilityLabel("Option key as Meta")
            }
        }

        SettingsCard(title: "Input Protection") {
            SettingsToggleRow(
                icon: .shieldHalved,
                title: "Secure Keyboard Entry",
                detail:
                    "Blocks other apps from intercepting keystrokes while an Ottno terminal pane has focus. Turn it off if it interferes with shortcut or text-expansion utilities.",
                isOn: secureKeyboardBinding
            )
        }
    }
}

private struct NotificationsSettingsPane: View {
    @Bindable var model: SettingsModel

    private var soundsEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.soundsEnabled },
            set: { model.updateSoundsEnabled($0) }
        )
    }

    private var muteFocusedSubtleBinding: Binding<Bool> {
        Binding(
            get: { model.muteSubtleWhenFocused },
            set: { model.updateMuteSubtleWhenFocused($0) }
        )
    }

    private var bellModeBinding: Binding<TerminalBellMode> {
        Binding(
            get: { model.bellMode },
            set: { model.updateBellMode($0) }
        )
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { model.soundVolume },
            set: { model.updateSoundVolume($0) }
        )
    }

    private var commandNotificationsBinding: Binding<Bool> {
        Binding(
            get: { model.notifications },
            set: { model.updateNotifications($0) }
        )
    }

    var body: some View {
        SettingsCard(title: "Audio Cues") {
            SettingsToggleRow(
                icon: model.soundsEnabled ? .volumeHigh : .volumeXmark,
                title: "Sound effects",
                detail:
                    "Play studio-balanced crystal glass and marimba cues for agent state changes and terminal feedback.",
                isOn: soundsEnabledBinding
            )
            SettingsDivider()
            SettingsRow(
                icon: .sliders,
                title: "Cue volume",
                detail: "Relative playback level across all bundled notification cues."
            ) {
                HStack(spacing: 8) {
                    Slider(value: volumeBinding, in: 0...1)
                        .frame(width: 130)
                        .disabled(!model.soundsEnabled)
                        .accessibilityLabel("Cue volume")
                    Text("\(Int((model.soundVolume * 100).rounded()))%")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 34, alignment: .trailing)
                }
            }
            SettingsDivider()
            SettingsToggleRow(
                icon: .waveSquare,
                title: "Mute subtle cues in focused pane",
                detail:
                    "Silences Ready and Work started cues when that pane already has focus in the active window.",
                isOn: muteFocusedSubtleBinding,
                disabled: !model.soundsEnabled
            )
            SettingsDivider()
            SettingsRow(
                icon: model.bellMode == .muted ? .bellSlash : .bell,
                title: "Terminal bell",
                detail: "How panes respond when a shell or CLI emits the BEL character."
            ) {
                Picker("Terminal bell", selection: bellModeBinding) {
                    ForEach(TerminalBellMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 156)
                .accessibilityLabel("Terminal bell")
            }
        }

        SettingsCard(title: "Cue Categories") {
            categoryToggle(
                .urgent, icon: .bolt, tint: .systemOrange)
            SettingsDivider()
            categoryToggle(
                .completion, icon: .circleCheck, tint: .systemGreen)
            SettingsDivider()
            categoryToggle(
                .activity, icon: .waveSquare, tint: .systemBlue)
        }

        SettingsCard(title: "System Notifications") {
            SettingsToggleRow(
                icon: .bell,
                title: "Command completion notifications",
                detail:
                    "Ask macOS for permission and notify when an observed command running for at least 10 seconds finishes while Ottno Terminal is in the background. Notifications contain no command text or output.",
                isOn: commandNotificationsBinding,
                disabled: model.checkingNotifications
            )
        }

        SettingsCard(title: "Sound Palette") {
            ForEach(Array(SoundCue.allCases.enumerated()), id: \.element) { index, cue in
                if index > 0 { SettingsDivider() }
                SoundPreviewRow(
                    cue: cue,
                    isPreviewing: model.soundEffects?.previewingCue == cue,
                    isCategoryActive: model.soundsEnabled
                        && model.isSoundCategoryEnabled(cue.category),
                    onPreview: { model.togglePreview(cue) }
                )
            }
        }
    }

    private func categoryToggle(_ category: SoundCategory, icon: UIIcon, tint: NSColor) -> some View
    {
        let binding = Binding<Bool>(
            get: { model.isSoundCategoryEnabled(category) },
            set: { model.updateSoundCategory(category, enabled: $0) }
        )
        return SettingsToggleRow(
            icon: icon,
            iconTint: Color(nsColor: tint),
            title: category.title,
            detail: category.summary,
            isOn: binding,
            disabled: !model.soundsEnabled
        )
    }
}

private struct SoundPreviewRow: View {
    let cue: SoundCue
    let isPreviewing: Bool
    let isCategoryActive: Bool
    let onPreview: () -> Void

    private var badgeTint: NSColor {
        switch cue.category {
        case .urgent: .systemOrange
        case .completion: .systemGreen
        case .activity: .systemBlue
        case .bell: .secondaryLabelColor
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cue.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isCategoryActive ? .primary : .secondary)
                    Text(cue.category.title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(nsColor: badgeTint))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color(nsColor: badgeTint).opacity(0.15)))
                }
                Text(cue.triggerSummary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(action: onPreview) {
                HStack(spacing: 5) {
                    UIIconView(icon: isPreviewing ? .stop : .play, size: 10)
                    Text(isPreviewing ? "Stop" : "Preview")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isPreviewing
                                ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help(isPreviewing ? "Stop \(cue.title) preview" : "Preview \(cue.title)")
            .accessibilityLabel(
                isPreviewing ? "Stop \(cue.title) preview" : "Preview \(cue.title)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct AccessibilitySettingsPane: View {
    @Bindable var model: SettingsModel

    private var announcementsBinding: Binding<Bool> {
        Binding(
            get: { model.focusedOutputAnnouncements },
            set: { model.updateFocusedOutputAnnouncements($0) }
        )
    }

    var body: some View {
        SettingsCard(title: "Spoken Output") {
            SettingsToggleRow(
                icon: .universalAccess,
                title: "Announce focused pane output",
                detail:
                    "Posts recent terminal output from the focused pane in the active window to VoiceOver. Announcements may include sensitive text and rapid redraws may be abridged or repeated.",
                isOn: announcementsBinding
            )
        }

        SettingsCard(title: "System Accommodations") {
            SettingsInfoRow(
                icon: .palette,
                title: "Contrast, motion & transparency",
                detail:
                    "Ottno Terminal automatically honors macOS Increase Contrast, Reduce Motion, and Reduce Transparency across pane headers, navigator cards, and window chrome."
            )
            SettingsDivider()
            SettingsInfoRow(
                icon: .shieldHalved,
                title: "Screen-reader text access",
                detail:
                    "Visible viewport text and active selections remain readable to assistive clients such as VoiceOver even when automatic output announcements are off."
            )
        }
    }
}

private struct NavigatorSettingsPane: View {
    @Bindable var model: SettingsModel

    private var densityBinding: Binding<NavigatorDensity> {
        Binding(
            get: { model.navigatorDensity },
            set: { model.updateNavigatorDensity($0) }
        )
    }

    private var sessionFilesBinding: Binding<Bool> {
        Binding(
            get: { model.navigatorReadsSessionFiles },
            set: { model.updateNavigatorReadsSessionFiles($0) }
        )
    }

    private static let harnessSummaries: [(kind: AgentKind, path: String, signals: String)] = [
        (.copilot, "~/.copilot", "OSC 7501 · session lock, prompt, mode & turn state"),
        (.claude, "~/.claude", "OSC 7501 (claude-code) · PID session, prompt & mode"),
        (.codex, "~/.codex", "OSC 7501 · open rollout file, prompt, Plan & approvals"),
        (.antigravity, "~/.gemini/antigravity-cli", "OSC 7501 · presence lock & first prompt"),
        (.kiro, "~/.kiro", "OSC 7501 · session lease, prompt, Plan/Spec & turn state"),
        (.opencode, "~/.config/opencode/cli.json", "OSC 7501 · window title & Auto Accept"),
        (.grok, "~/.grok", "OSC 7501 · active session & first prompt"),
        (.muse, "~/.local/share/muse", "OSC 7501 · open session log, prompt, profile & name"),
    ]

    var body: some View {
        SettingsCard(title: "Sidebar Presentation") {
            SettingsRow(
                icon: .tableColumns,
                title: "Card detail",
                detail: "Choose between full multi-line agent cards or compact two-line cards."
            ) {
                Picker("Card detail", selection: densityBinding) {
                    ForEach(NavigatorDensity.allCases, id: \.self) { density in
                        Text(density.title).tag(density)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 168)
                .accessibilityLabel("Navigator card detail")
            }
            SettingsDivider()
            SettingsToggleRow(
                icon: .folderOpen,
                title: "Read agent session details",
                detail:
                    "Reads only the local session owned by each pane's process (regular files only, never following symlinks or opening SQLite databases) to show the first prompt, mode, and turn state. Custom homes set via COPILOT_HOME, CLAUDE_CONFIG_DIR, CODEX_HOME, OPENCODE_CONFIG_DIR, or XDG_CONFIG_HOME apply when Ottno starts with them set.",
                isOn: sessionFilesBinding
            )
        }

        SettingsCard(title: "Supported CLI Harnesses") {
            ForEach(Array(Self.harnessSummaries.enumerated()), id: \.element.kind) { index, item in
                if index > 0 { SettingsDivider() }
                HStack(alignment: .center, spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                            .frame(width: 26, height: 26)
                        Image(nsImage: AgentIcons.image(for: item.kind))
                            .renderingMode(.template)
                            .resizable()
                            .frame(width: 14, height: 14)
                            .foregroundStyle(.primary)
                    }
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.kind.displayName)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(item.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Text(item.signals)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
        }
    }
}

// MARK: - Shared Building Blocks

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 2)
                .accessibilityAddTraits(.isHeader)

            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        Color(nsColor: .separatorColor).opacity(
                            contrast == .increased ? 0.9 : 0.65),
                        lineWidth: 1
                    )
            )
        }
    }
}

private struct SettingsDivider: View {
    var body: some View {
        Divider()
            .padding(.leading, 48)
    }
}

private struct SettingsRow<Accessory: View>: View {
    let icon: UIIcon
    var iconTint: Color = .secondary
    let title: String
    let detail: String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingsRowIcon(icon: icon, tint: iconTint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            accessory
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

private struct SettingsToggleRow: View {
    let icon: UIIcon
    var iconTint: Color = .secondary
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var disabled: Bool = false

    var body: some View {
        SettingsRow(icon: icon, iconTint: iconTint, title: title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(disabled)
                .accessibilityLabel(title)
        }
    }
}

private struct SettingsInfoRow: View {
    let icon: UIIcon
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SettingsRowIcon(icon: icon, tint: .secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

private struct SettingsRowIcon: View {
    let icon: UIIcon
    let tint: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .frame(width: 24, height: 24)
            UIIconView(icon: icon, size: 12)
                .foregroundStyle(tint)
        }
        .accessibilityHidden(true)
    }
}
