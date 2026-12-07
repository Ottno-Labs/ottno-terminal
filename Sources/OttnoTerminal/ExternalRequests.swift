import AppKit
import Darwin
import Foundation
import TerminalKit

enum ExternalRequestError: LocalizedError {
    case invalidFolder
    case invalidCommand
    case invalidSSH
    case unsupportedURL
    case tooManyRequests

    var errorDescription: String? {
        switch self {
        case .invalidFolder:
            "Choose one accessible local folder."
        case .invalidCommand:
            "Choose a local, executable .command file with a valid interpreter."
        case .invalidSSH:
            "Use an SSH URL with a valid host, optional user and port, and no password or command."
        case .unsupportedURL:
            "Ottno Terminal can open local .command files and SSH URLs."
        case .tooManyRequests:
            "Too many open requests arrived at once. Try opening fewer items."
        }
    }
}

struct SSHDestination: Equatable {
    let host: String
    let user: String?
    let port: Int?

    init(url: URL) throws {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "ssh",
            components.password == nil, components.query == nil, components.fragment == nil,
            components.path.isEmpty || components.path == "/",
            let rawHost = components.host,
            let host = Self.validHost(rawHost)
        else {
            throw ExternalRequestError.invalidSSH
        }

        let authority = url.absoluteString.dropFirst("ssh://".count)
            .prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard !authority.hasSuffix(":") else { throw ExternalRequestError.invalidSSH }

        if let user = components.user {
            let allowed = CharacterSet(
                charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
            guard !user.isEmpty, user.count <= 64, user.first != "-",
                user.unicodeScalars.allSatisfy(allowed.contains)
            else {
                throw ExternalRequestError.invalidSSH
            }
        }
        if let port = components.port, !(1...65535).contains(port) {
            throw ExternalRequestError.invalidSSH
        }
        self.host = host
        user = components.user
        port = components.port
    }

    var displayName: String {
        let displayedHost = host.contains(":") ? "[\(host)]" : host
        let destination = user.map { "\($0)@\(displayedHost)" } ?? displayedHost
        return port.map { "\(destination):\($0)" } ?? destination
    }

    private static func validHost(_ value: String) -> String? {
        if value.hasPrefix("["), value.hasSuffix("]") {
            let address = String(value.dropFirst().dropLast())
            guard !address.contains("%") else { return nil }
            var parsed = in6_addr()
            return address.withCString { inet_pton(AF_INET6, $0, &parsed) } == 1
                ? address : nil
        }
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        guard !value.isEmpty, value.count <= 253, value.first != "-", value.first != ".",
            !value.contains(".."), value.unicodeScalars.allSatisfy(allowed.contains)
        else {
            return nil
        }
        return value
    }
}

enum ExternalRequest: Equatable {
    case commandFile(URL)
    case ssh(SSHDestination)

    init(url: URL) throws {
        if url.isFileURL {
            try Self.validateCommandFile(url)
            self = .commandFile(url)
        } else if url.scheme?.lowercased() == "ssh" {
            self = .ssh(try SSHDestination(url: url))
        } else {
            throw ExternalRequestError.unsupportedURL
        }
    }

    func validatedLaunch() throws -> (launch: PaneLaunch, workingDirectory: String?) {
        switch self {
        case .commandFile(let url):
            try Self.validateCommandFile(url)
            return (.commandFile(url.path), url.deletingLastPathComponent().path)
        case .ssh(let destination):
            return (
                .ssh(host: destination.host, user: destination.user, port: destination.port), nil
            )
        }
    }

    @MainActor
    static func folder(from pasteboard: NSPasteboard) throws -> String {
        guard
            let values = pasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]),
            values.count == 1, let url = values.first as? URL,
            let path = LocalFileURL.path(url)
        else {
            throw ExternalRequestError.invalidFolder
        }
        let resolution = PaneSession.resolveDirectory(
            path, home: FileManager.default.homeDirectoryForCurrentUser.path)
        guard !resolution.didFallback else { throw ExternalRequestError.invalidFolder }
        return resolution.path
    }

    private static func validateCommandFile(_ url: URL) throws {
        guard let path = LocalFileURL.path(url), url.pathExtension.lowercased() == "command",
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
            values.isRegularFile == true,
            FileManager.default.isExecutableFile(
                atPath: URL(fileURLWithPath: path).standardizedFileURL.path)
        else {
            throw ExternalRequestError.invalidCommand
        }
    }
}
