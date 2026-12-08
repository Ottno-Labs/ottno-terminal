import Foundation
import SwiftTerm

/// How the Option key behaves in terminal panes.
public enum OptionKeyBehavior: String, CaseIterable, Equatable, Sendable {
    /// Option acts as Meta on every key (default).
    case allKeys
    /// Option composes macOS symbols on character keys while Return, Tab, Delete, Escape, and
    /// arrows still send Meta sequences for CLI prompts and editors.
    case functionalKeys
    /// Option always composes macOS characters.
    case composeCharacters

    public var title: String {
        switch self {
        case .allKeys: "All keys (Meta)"
        case .functionalKeys: "Functional keys only"
        case .composeCharacters: "Compose characters"
        }
    }

    public var summary: String {
        switch self {
        case .allKeys:
            "Option sends Escape/Alt sequences for every key, matching readline and agent shortcuts."
        case .functionalKeys:
            "Option types symbols like # or € on letters and numbers, while Option-Return, Tab, Delete, and arrows stay Meta."
        case .composeCharacters:
            "Option always enters macOS characters."
        }
    }

    public var optionAsMetaKey: Bool { self == .allKeys }
    public var optionAsMetaKeyForFunctionalKeys: Bool { self == .functionalKeys }
}

/// How terminal panes respond when a program emits BEL (`\a`).
public enum TerminalBellMode: String, CaseIterable, Equatable, Sendable {
    case sound
    case visual
    case soundAndVisual
    case muted

    public var title: String {
        switch self {
        case .sound: "Sound"
        case .visual: "Visual flash"
        case .soundAndVisual: "Sound & visual"
        case .muted: "Muted"
        }
    }

    public var bellStyle: BellStyle {
        switch self {
        case .sound: .sound
        case .visual: .visual
        case .soundAndVisual: .soundAndVisual
        case .muted: .none
        }
    }
}

/// Presets for per-pane scrollback history depth.
public enum ScrollbackPreset: Int, CaseIterable, Equatable, Sendable {
    case compact = 1_000
    case standard = 5_000
    case generous = 10_000
    case deep = 50_000

    public static let defaultPreset: Self = .generous

    public var lines: Int { rawValue }

    public var title: String {
        switch self {
        case .compact: "1,000 lines"
        case .standard: "5,000 lines"
        case .generous: "10,000 lines"
        case .deep: "50,000 lines"
        }
    }
}

/// Terminal emulation and input behavior shared across panes.
public struct TerminalEmulationSettings: Equatable, Sendable {
    public static let minimumScrollback = 500
    public static let maximumScrollback = 100_000
    public static let defaultScrollback = ScrollbackPreset.defaultPreset.lines

    public var cursorStyle: CursorStyle
    public var optionKey: OptionKeyBehavior
    public var bellMode: TerminalBellMode
    public var scrollbackLines: Int

    public init(
        cursorStyle: CursorStyle = .blinkBlock,
        optionKey: OptionKeyBehavior = .allKeys,
        bellMode: TerminalBellMode = .sound,
        scrollbackLines: Int = Self.defaultScrollback
    ) {
        self.cursorStyle = cursorStyle
        self.optionKey = optionKey
        self.bellMode = bellMode
        self.scrollbackLines = Self.clampScrollback(scrollbackLines)
    }

    public static func clampScrollback(_ value: Int) -> Int {
        min(max(value, minimumScrollback), maximumScrollback)
    }

    public var terminalOptions: TerminalOptions {
        TerminalOptions(
            cursorStyle: cursorStyle,
            scrollback: Self.clampScrollback(scrollbackLines),
            enableOsc8Hyperlinks: true,
            enableRectangularAreaChecksum: false
        )
    }
}

/// Reads and writes `TerminalEmulationSettings` in `UserDefaults`.
public struct TerminalEmulationPreferences {
    public static let cursorStyleKey = "ai.ottno.terminal.emulation.cursorStyle"
    public static let optionKeyKey = "ai.ottno.terminal.emulation.optionKey"
    public static let bellModeKey = "ai.ottno.terminal.emulation.bellMode"
    public static let scrollbackKey = "ai.ottno.terminal.emulation.scrollback"

    public let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var cursorStyle: CursorStyle {
        get {
            defaults.string(forKey: Self.cursorStyleKey).flatMap(CursorStyle.init(tagName:))
                ?? .blinkBlock
        }
        nonmutating set { defaults.set(newValue.tagName, forKey: Self.cursorStyleKey) }
    }

    public var optionKey: OptionKeyBehavior {
        get {
            defaults.string(forKey: Self.optionKeyKey).flatMap(OptionKeyBehavior.init(rawValue:))
                ?? .allKeys
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.optionKeyKey) }
    }

    public var bellMode: TerminalBellMode {
        get {
            defaults.string(forKey: Self.bellModeKey).flatMap(TerminalBellMode.init(rawValue:))
                ?? .sound
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.bellModeKey) }
    }

    public var scrollbackLines: Int {
        get {
            guard let stored = defaults.object(forKey: Self.scrollbackKey) as? Int else {
                return TerminalEmulationSettings.defaultScrollback
            }
            return TerminalEmulationSettings.clampScrollback(stored)
        }
        nonmutating set {
            defaults.set(
                TerminalEmulationSettings.clampScrollback(newValue), forKey: Self.scrollbackKey)
        }
    }

    public var settings: TerminalEmulationSettings {
        TerminalEmulationSettings(
            cursorStyle: cursorStyle,
            optionKey: optionKey,
            bellMode: bellMode,
            scrollbackLines: scrollbackLines
        )
    }
}
