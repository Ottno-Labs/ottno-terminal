import AppKit
import Foundation

public enum TerminalProfileImportError: LocalizedError {
    case fileTooLarge
    case invalidProfile
    case noAppearance
    case invalidField(String)
    case invalidFont

    public var errorDescription: String? {
        switch self {
        case .fileTooLarge:
            "The profile is too large to import."
        case .invalidProfile:
            "The file is not a valid Terminal profile."
        case .noAppearance:
            "The profile does not contain supported appearance settings."
        case .invalidField(let field):
            "The profile's \(field) setting is invalid or unsupported."
        case .invalidFont:
            "The profile's font could not be imported."
        }
    }
}

public struct TerminalProfileImportResult {
    public let theme: TerminalTheme
    public let warnings: [String]
}

@MainActor
public enum TerminalProfileImporter {
    public static let maximumFileBytes = 4 * 1024 * 1024
    private static let maximumArchiveBytes = 1024 * 1024
    private static let ansiKeys = [
        "ANSIBlackColor", "ANSIRedColor", "ANSIGreenColor", "ANSIYellowColor",
        "ANSIBlueColor", "ANSIMagentaColor", "ANSICyanColor", "ANSIWhiteColor",
        "ANSIBrightBlackColor", "ANSIBrightRedColor", "ANSIBrightGreenColor",
        "ANSIBrightYellowColor", "ANSIBrightBlueColor", "ANSIBrightMagentaColor",
        "ANSIBrightCyanColor", "ANSIBrightWhiteColor",
    ]

    public static func readFile(at url: URL) throws -> TerminalProfileImportResult {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else {
            throw TerminalProfileImportError.invalidProfile
        }
        if let size = values.fileSize, size > maximumFileBytes {
            throw TerminalProfileImportError.fileTooLarge
        }
        let file = try FileHandle(forReadingFrom: url)
        var data = Data()
        while data.count <= maximumFileBytes {
            let remaining = maximumFileBytes + 1 - data.count
            guard let chunk = try file.read(upToCount: min(remaining, 64 * 1024)),
                !chunk.isEmpty
            else { break }
            data.append(chunk)
        }
        try file.close()
        guard data.count <= maximumFileBytes else {
            throw TerminalProfileImportError.fileTooLarge
        }
        let propertyList: Any
        do {
            propertyList = try PropertyListSerialization.propertyList(from: data, format: nil)
        } catch {
            throw TerminalProfileImportError.invalidProfile
        }
        guard let profile = propertyList as? [String: Any] else {
            throw TerminalProfileImportError.invalidProfile
        }
        return try readProfile(profile)
    }

    public static func readProfile(_ profile: [String: Any]) throws -> TerminalProfileImportResult {
        let supportedKeys = ["Font", "TextColor", "BackgroundColor", "SelectionColor"] + ansiKeys
        guard supportedKeys.contains(where: { profile[$0] != nil }) else {
            throw TerminalProfileImportError.noAppearance
        }

        var warnings: [String] = []
        var font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        if let archive = try archiveData(for: "Font", in: profile) {
            do {
                guard
                    let decoded = try NSKeyedUnarchiver.unarchivedObject(
                        ofClass: NSFont.self, from: archive)
                else {
                    throw TerminalProfileImportError.invalidFont
                }
                font = decoded
            } catch {
                throw TerminalProfileImportError.invalidFont
            }
            guard font.pointSize.isFinite, font.pointSize > 0 else {
                throw TerminalProfileImportError.invalidFont
            }
            let size = min(72, max(10, font.pointSize))
            if size != font.pointSize {
                warnings.append("The font size was adjusted to the supported 10–72 point range.")
            }
            if !font.isFixedPitch {
                font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
                warnings.append(
                    "The profile's font was unavailable or not monospaced. "
                        + "The system monospaced font was used instead.")
            } else if size != font.pointSize {
                guard let resized = NSFont(name: font.fontName, size: size), resized.isFixedPitch
                else {
                    throw TerminalProfileImportError.invalidFont
                }
                font = resized
            }
        }

        let foreground = try color(for: "TextColor", in: profile)
        let background = try color(for: "BackgroundColor", in: profile)
        let selection = try color(for: "SelectionColor", in: profile)
        let ansiColors = try ansiKeys.map { try color(for: $0, in: profile) }
        let theme = TerminalTheme(
            fontName: font.fontName, fontSize: font.pointSize,
            backgroundOpacity: background?.alpha ?? 1,
            foreground: foreground, background: background, selection: selection,
            ansiColors: ansiColors)
        guard theme.isValid else {
            throw TerminalProfileImportError.invalidProfile
        }
        return TerminalProfileImportResult(theme: theme, warnings: warnings)
    }

    private static func archiveData(for key: String, in profile: [String: Any]) throws -> Data? {
        guard let value = profile[key] else { return nil }
        guard let data = value as? Data, !data.isEmpty, data.count <= maximumArchiveBytes else {
            throw TerminalProfileImportError.invalidField(key)
        }
        return data
    }

    private static func color(for key: String, in profile: [String: Any]) throws -> ThemeColor? {
        guard let archive = try archiveData(for: key, in: profile) else { return nil }
        let color: NSColor
        do {
            guard
                let decoded = try NSKeyedUnarchiver.unarchivedObject(
                    ofClass: NSColor.self, from: archive),
                let converted = decoded.usingColorSpace(.sRGB)
            else {
                throw TerminalProfileImportError.invalidField(key)
            }
            color = converted
        } catch {
            throw TerminalProfileImportError.invalidField(key)
        }
        let result = ThemeColor(
            red: color.redComponent, green: color.greenComponent, blue: color.blueComponent,
            alpha: color.alphaComponent)
        guard result.isValid else {
            throw TerminalProfileImportError.invalidField(key)
        }
        return result
    }
}
