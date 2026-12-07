import Foundation

/// Text from terminals, other programs, and files is untrusted. Everything shown in the
/// navigator passes through here so it cannot spoof layout, hide content, or grow unbounded.
public enum UntrustedText {
    public static let titleLimit = 120
    public static let promptLimit = 600
    public static let labelLimit = 80
    public static let noteLimit = 500

    private static let maximumScalarsPerCharacter = 12

    /// Removes control, bidirectional-override, zero-width, and unassigned characters, folds
    /// whitespace runs to one space, trims, and keeps at most `limit` characters, adding an
    /// ellipsis when the text was cut.
    public static func sanitize(_ text: String?, limit: Int) -> String? {
        guard let text, limit > 0 else { return nil }
        var result = ""
        var pendingSpace = false
        var count = 0
        var truncated = false
        var inspected = 0
        for character in text {
            inspected += 1
            if inspected > limit * 16 {
                truncated = true
                break
            }
            if isWhitespace(character) {
                pendingSpace = !result.isEmpty
                continue
            }
            guard isDisplayable(character) else { continue }
            if count + (pendingSpace ? 2 : 1) > limit {
                truncated = true
                break
            }
            if pendingSpace {
                result.append(" ")
                count += 1
                pendingSpace = false
            }
            result.append(character)
            count += 1
        }
        guard !result.isEmpty else { return nil }
        return truncated ? result + "…" : result
    }

    private static func isWhitespace(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { $0.properties.isWhitespace }
    }

    private static func isDisplayable(_ character: Character) -> Bool {
        guard character.unicodeScalars.count <= maximumScalarsPerCharacter else { return false }
        for scalar in character.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .surrogate, .privateUse, .unassigned, .lineSeparator,
                .paragraphSeparator:
                return false
            case .format:
                // Joiners keep emoji sequences intact; every other format character
                // (bidi controls, zero-width space, BOM, word joiner) is dropped.
                if scalar.value != 0x200D { return false }
            default:
                break
            }
        }
        return true
    }
}
