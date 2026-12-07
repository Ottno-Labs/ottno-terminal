import AppKit

public struct ThemeColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var isValid: Bool {
        [red, green, blue, alpha].allSatisfy { $0.isFinite && (0...1).contains($0) }
    }

    public var nativeColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

public struct TerminalTheme: Codable, Equatable, Sendable {
    public var fontName: String
    public var fontSize: Double
    public var backgroundOpacity: Double
    public var foreground: ThemeColor?
    public var background: ThemeColor?
    public var selection: ThemeColor?
    public var ansiColors: [ThemeColor?]

    public init(
        fontName: String = "Menlo",
        fontSize: Double = 13,
        backgroundOpacity: Double = 1,
        foreground: ThemeColor? = nil,
        background: ThemeColor? = nil,
        selection: ThemeColor? = nil,
        ansiColors: [ThemeColor?] = Array(repeating: nil, count: 16)
    ) {
        self.fontName = fontName
        self.fontSize = fontSize
        self.backgroundOpacity = backgroundOpacity
        self.foreground = foreground
        self.background = background
        self.selection = selection
        self.ansiColors = ansiColors
    }

    public var isValid: Bool {
        !fontName.isEmpty && fontName.count <= 256
            && fontSize.isFinite && (10...72).contains(fontSize)
            && backgroundOpacity.isFinite && (0...1).contains(backgroundOpacity)
            && ansiColors.count == 16
            && [foreground, background, selection].allSatisfy { $0?.isValid != false }
            && ansiColors.allSatisfy { $0?.isValid != false }
    }
}

public enum TerminalThemeError: LocalizedError {
    case invalidTheme
    case unavailableFont

    public var errorDescription: String? {
        switch self {
        case .invalidTheme:
            "The saved terminal appearance is invalid."
        case .unavailableFont:
            "The saved terminal font is unavailable or not monospaced."
        }
    }
}
