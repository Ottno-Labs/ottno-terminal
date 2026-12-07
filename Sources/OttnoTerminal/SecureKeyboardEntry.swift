import Carbon
import Foundation

struct SecureKeyboardFailure: Equatable {
    enum Operation {
        case enable
        case disable
    }

    let operation: Operation
    let status: OSStatus
}

@MainActor
final class SecureKeyboardEntry {
    static let preferenceKey = "secureKeyboardEntry"

    private let defaults: UserDefaults
    private let enableInput: () -> OSStatus
    private let disableInput: () -> OSStatus
    private(set) var isRequested: Bool
    private(set) var isEngaged = false
    private var isEligible = false
    var onFailure: ((SecureKeyboardFailure) -> Void)?

    init(
        defaults: UserDefaults = .standard,
        enableInput: @escaping () -> OSStatus = { EnableSecureEventInput() },
        disableInput: @escaping () -> OSStatus = { DisableSecureEventInput() }
    ) {
        self.defaults = defaults
        self.enableInput = enableInput
        self.disableInput = disableInput
        isRequested = defaults.bool(forKey: Self.preferenceKey)
    }

    func setEligible(_ eligible: Bool) {
        guard eligible != isEligible else { return }
        isEligible = eligible
        if eligible, isRequested, !isEngaged {
            if !engage() {
                setRequested(false)
            }
        } else if !eligible, isEngaged {
            _ = disengage()
        }
    }

    func toggle() {
        if isRequested {
            guard !isEngaged || disengage() else { return }
            setRequested(false)
        } else {
            guard !isEligible || engage() else { return }
            setRequested(true)
        }
    }

    func shutdown() {
        isEligible = false
        if isEngaged {
            _ = disengage()
        }
    }

    private func engage() -> Bool {
        let status = enableInput()
        guard status == noErr else {
            onFailure?(SecureKeyboardFailure(operation: .enable, status: status))
            return false
        }
        isEngaged = true
        return true
    }

    private func disengage() -> Bool {
        let status = disableInput()
        guard status == noErr else {
            onFailure?(SecureKeyboardFailure(operation: .disable, status: status))
            return false
        }
        isEngaged = false
        return true
    }

    private func setRequested(_ requested: Bool) {
        isRequested = requested
        defaults.set(requested, forKey: Self.preferenceKey)
    }
}
