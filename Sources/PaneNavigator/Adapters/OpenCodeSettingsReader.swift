import Foundation

/// Read-only access to OpenCode's interface settings. OpenCode keeps its sessions in a SQLite
/// database (`opencode.db`) that its background service owns, and the pane's process holds no
/// file that names its session, so no session is ever tied to a pane and the database is never
/// opened. `cli.json` in the configuration folder records whether the interface accepts
/// permission requests without asking, which is the mode it starts in. The interface reads that
/// setting as it changes, so it is also the mode a running pane is in unless `--auto` was given.
public struct OpenCodeSettingsReader: Sendable {
    public static let settingsLimit = 262_144

    public let configFolder: URL

    public init(configFolder: URL = OpenCodeSettingsReader.defaultConfigFolder()) {
        self.configFolder = configFolder
    }

    /// `OPENCODE_CONFIG_DIR`, then `XDG_CONFIG_HOME/opencode`, then `~/.config/opencode`, the
    /// order OpenCode uses. A variable counts only when it is an absolute path.
    public static func defaultConfigFolder(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let folder = environment["OPENCODE_CONFIG_DIR"], folder.hasPrefix("/") {
            return URL(fileURLWithPath: folder, isDirectory: true)
        }
        if let base = environment["XDG_CONFIG_HOME"], base.hasPrefix("/") {
            return URL(fileURLWithPath: base, isDirectory: true)
                .appendingPathComponent("opencode", isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/opencode", isDirectory: true)
    }

    /// `session.permissions` set to `autoaccept` in `cli.json` (at most 256 KiB, which may
    /// hold comments and trailing commas) is Auto Accept. `prompt`, the default, claims
    /// nothing.
    static func mode(inSettings data: Data) -> AgentMode? {
        guard
            let settings = (try? JSONSerialization.jsonObject(with: data, options: .json5Allowed))
                as? [String: Any],
            let session = settings["session"] as? [String: Any],
            session["permissions"] as? String == "autoaccept"
        else { return nil }
        return OpenCodeAdapter.autoAccept
    }
}

extension OpenCodeSettingsReader: AgentSessionReader {
    /// Nothing ties an OpenCode session to the pane's process, so there is none.
    public func sessionLocation(forPID pid: Int32) -> URL? { nil }

    public func details(at location: URL) -> AgentSessionDetails? { nil }

    public func defaultMode() -> AgentMode? {
        let file = configFolder.appendingPathComponent("cli.json")
        guard let data = SessionFiles.readWhole(file, limit: Self.settingsLimit) else {
            return nil
        }
        return Self.mode(inSettings: data)
    }
}
