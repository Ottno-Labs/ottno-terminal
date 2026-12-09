import AppKit
import Foundation

@testable import OttnoTerminal
@testable import TerminalKit

/// Shells that tests start use a temporary home with empty zsh startup files, so a contributor's
/// own profile never runs during `swift test`, and windows keep their preferences in a test-only
/// domain.
enum TestShell {
    static let home: String = {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ottno-terminal-tests-home", isDirectory: true)
            .resolvingSymlinksInPath()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Empty startup files also keep zsh from offering its new-user setup.
        for name in [".zshenv", ".zprofile", ".zshrc", ".zlogin"] {
            FileManager.default.createFile(
                atPath: root.appendingPathComponent(name).path, contents: Data())
        }
        return root.path
    }()

    /// The test process's environment with `HOME` and `ZDOTDIR` pointing at `home`.
    static func environment(
        inheriting inherited: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var environment = inherited
        environment["HOME"] = home
        environment["ZDOTDIR"] = home
        return environment
    }

    static let preferencesDomain = "ai.ottno.terminal.tests"

    /// Cleared once per test run.
    nonisolated(unsafe) static let defaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: preferencesDomain)!
        defaults.removePersistentDomain(forName: preferencesDomain)
        return defaults
    }()
}

extension TerminalWindowController {
    /// A window whose shells use `TestShell`'s home and whose preferences use its domain.
    static func forTesting(
        workingDirectory: String? = nil, launch: PaneLaunch = .loginShell,
        startInitialPane: Bool = true, navigatorDefaults: UserDefaults = TestShell.defaults
    ) -> TerminalWindowController {
        let controller = TerminalWindowController(
            workingDirectory: workingDirectory, launch: launch,
            startInitialPane: startInitialPane, shellEnvironment: TestShell.environment(),
            navigatorDefaults: navigatorDefaults)
        controller.grid.onSoftNudge = {}
        return controller
    }
}

extension AppDelegate {
    /// An app delegate whose windows' shells use `TestShell`'s home.
    static func forTesting(
        secureKeyboardEntry: SecureKeyboardEntry = SecureKeyboardEntry(),
        profileStore: TerminalProfileStore = TerminalProfileStore(),
        commandNotifications: CommandNotifications = CommandNotifications(),
        focusedOutputAnnouncements: FocusedOutputAnnouncements? = nil,
        soundEffects: SoundEffects? = nil,
        settingsDefaults: UserDefaults = TestShell.defaults
    ) -> AppDelegate {
        AppDelegate(
            secureKeyboardEntry: secureKeyboardEntry, profileStore: profileStore,
            commandNotifications: commandNotifications,
            focusedOutputAnnouncements: focusedOutputAnnouncements,
            soundEffects: soundEffects ?? SoundEffects.forTesting(defaults: settingsDefaults),
            settingsDefaults: settingsDefaults, shellEnvironment: TestShell.environment())
    }
}
