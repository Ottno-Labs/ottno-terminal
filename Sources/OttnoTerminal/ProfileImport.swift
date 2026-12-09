import AppKit
import CoreFoundation
import Foundation
import ThemeKit

struct SavedTerminalProfile: Codable, Equatable {
    let id: UUID
    let name: String
    let theme: TerminalTheme
}

struct TerminalProfileLibrary: Codable, Equatable {
    var profiles: [SavedTerminalProfile] = []
    var activeID: UUID?

    var isValid: Bool {
        Set(profiles.map(\.id)).count == profiles.count
            && profiles.allSatisfy {
                !$0.name.isEmpty && $0.name.count <= 256 && $0.theme.isValid
            }
            && (activeID == nil || profiles.contains { $0.id == activeID })
    }

    var activeProfile: SavedTerminalProfile? {
        profiles.first { $0.id == activeID }
    }
}

@MainActor
final class TerminalProfileStore {
    static let libraryKey = "importedTerminalProfiles"
    static let offerKey = "didRespondToClearDarkOffer"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var shouldOfferClearDark: Bool {
        !defaults.bool(forKey: Self.offerKey)
    }

    func finishClearDarkOffer() {
        defaults.set(true, forKey: Self.offerKey)
    }

    func load() throws -> TerminalProfileLibrary {
        guard let value = defaults.object(forKey: Self.libraryKey) else {
            return TerminalProfileLibrary()
        }
        guard let data = value as? Data, data.count <= TerminalProfileImporter.maximumFileBytes
        else {
            throw TerminalThemeError.invalidTheme
        }
        let library: TerminalProfileLibrary
        do {
            library = try JSONDecoder().decode(TerminalProfileLibrary.self, from: data)
        } catch {
            throw TerminalThemeError.invalidTheme
        }
        guard library.isValid else { throw TerminalThemeError.invalidTheme }
        return library
    }

    func prepare(_ library: TerminalProfileLibrary) throws -> Data {
        guard library.isValid else { throw TerminalThemeError.invalidTheme }
        let data = try JSONEncoder().encode(library)
        guard data.count <= TerminalProfileImporter.maximumFileBytes else {
            throw TerminalProfileSourceError.libraryTooLarge
        }
        return data
    }

    func savePrepared(_ data: Data) {
        defaults.set(data, forKey: Self.libraryKey)
    }
}

enum TerminalProfileSourceError: LocalizedError {
    case noProfiles
    case invalidProfile
    case unsupportedFileType
    case libraryTooLarge
    case invalidProfileName

    var errorDescription: String? {
        switch self {
        case .noProfiles:
            "No saved Terminal.app profiles were found."
        case .invalidProfile:
            "The selected Terminal.app profile could not be read."
        case .unsupportedFileType:
            "This Mac could not identify Terminal profile files."
        case .libraryTooLarge:
            "The imported profile library is too large to save."
        case .invalidProfileName:
            "The profile name must contain between 1 and 256 characters."
        }
    }
}

func savedTerminalProfiles(
    read: () -> Any? = {
        CFPreferencesCopyAppValue("Window Settings" as CFString, "com.apple.Terminal" as CFString)
    }
) throws -> [String: Any] {
    guard let profiles = read() as? [String: Any],
        !profiles.isEmpty
    else {
        throw TerminalProfileSourceError.noProfiles
    }
    return profiles
}

@MainActor
final class ClearDarkOfferViewController: NSTitlebarAccessoryViewController {
    var onUse: (() -> Void)?
    var onDismiss: (() -> Void)?

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 38))
        let iconView = NSImageView(image: UIIcons.image(for: .palette))
        iconView.contentTintColor = .secondaryLabelColor
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 14).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 14).isActive = true
        iconView.setAccessibilityElement(false)
        let message = NSTextField(labelWithString: "Try Clear Dark font and colors from Terminal.")
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let use = NSButton(title: "Use Clear Dark", target: self, action: #selector(usePressed))
        let dismiss = NSButton(title: "Not Now", target: self, action: #selector(dismissPressed))
        let stack = NSStackView(views: [iconView, message, use, dismiss])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        view = container
        layoutAttribute = .bottom
    }

    @objc private func usePressed() {
        onUse?()
    }

    @objc private func dismissPressed() {
        onDismiss?()
    }
}
