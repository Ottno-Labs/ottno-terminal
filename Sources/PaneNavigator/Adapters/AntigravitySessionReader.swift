import Foundation

/// Read-only, best-effort access to Antigravity CLI's local files. The format is not
/// documented, so every field is optional and malformed input is ignored. A conversation has an
/// empty `presence/<conversation>.lock` file, and a pane's process is tied to the one such lock
/// it holds open. Its prompts come from the shared `history.jsonl`; conversations themselves are
/// SQLite databases and are never opened. No plain-text file records the mode or turn state.
public struct AntigravitySessionReader: Sendable {
    public static let historyLimit = 1_048_576
    /// The prompt that starts a conversation was recorded without its conversation, within
    /// about a second of the conversation's lock. This window around the lock's creation is
    /// where such a prompt is accepted.
    public static let unattributedWindow: ClosedRange<TimeInterval> = -5...2

    public let root: URL
    let inspector: any ProcessInspecting
    let now: @Sendable () -> Date

    public init(
        root: URL = AntigravitySessionReader.defaultRoot(),
        inspector: any ProcessInspecting = SystemProcessInspector(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.root = root
        self.inspector = inspector
        self.now = now
    }

    /// `~/.gemini/antigravity-cli`. Neither `agy --help` nor the documentation names a variable
    /// that moves it.
    public static func defaultRoot() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
    }

    private var presence: URL { root.appendingPathComponent("presence", isDirectory: true) }

    /// The one `presence/<conversation>.lock` the process holds open. None, or more than one,
    /// gives nil.
    public func presenceLock(forPID pid: Int32) -> URL? {
        guard pid > 0, let paths = inspector.openFilePaths(pid: pid) else { return nil }
        var found: Set<URL> = []
        for path in paths {
            guard let lock = presenceLock(at: URL(fileURLWithPath: path)) else { continue }
            found.insert(lock.file)
            if found.count > 1 { return nil }
        }
        return found.first
    }

    /// The file, by the path the system reports for it, when it is a regular `<uuid>.lock`
    /// file directly in a real `presence/` folder, and the conversation it belongs to.
    func presenceLock(at file: URL) -> (file: URL, conversation: String)? {
        let conversation = file.deletingPathExtension().lastPathComponent
        guard file.pathExtension == "lock", UUID(uuidString: conversation) != nil,
            SessionFiles.isDirectory(presence)
        else { return nil }
        // Resolving the folder's links places the file where it really is.
        let presencePath = SessionFiles.resolvedPath(presence)
        guard SessionFiles.resolvedPath(file.deletingLastPathComponent()) == presencePath
        else { return nil }
        let resolved = URL(fileURLWithPath: presencePath, isDirectory: true)
            .appendingPathComponent(file.lastPathComponent)
        return SessionFiles.isRegularFile(resolved) ? (resolved, conversation) : nil
    }

    public func details(atLock location: URL) -> AgentSessionDetails? {
        guard let (file, conversation) = presenceLock(at: location) else { return nil }
        var details = AgentSessionDetails(sessionID: conversation)
        let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate
        let history = root.appendingPathComponent("history.jsonl")
        if let tail = SessionFiles.readTail(history, limit: Self.historyLimit) {
            details.initialPrompt = Self.initialPrompt(
                inTail: tail, conversation: conversation, lockCreated: created, now: now())
        }
        return details
    }

    // MARK: Parsing

    struct Prompt: Equatable {
        var text: String
        var timestamp: Double
    }

    /// The earlier of the first prompt recorded for the conversation and the one prompt
    /// recorded without a conversation around the time its lock was created. That second kind
    /// counts only once the window has passed and only when exactly one prompt falls in it.
    /// Slash commands and records of any other type are not prompts.
    static func initialPrompt(
        inTail data: Data, conversation: String, lockCreated: Date?, now: Date
    ) -> String? {
        var attributed: Prompt?
        var unattributed: [Prompt] = []
        let window = lockCreated.flatMap { created -> ClosedRange<Double>? in
            let end = created.addingTimeInterval(unattributedWindow.upperBound)
            guard now >= end else { return nil }
            let start = created.addingTimeInterval(unattributedWindow.lowerBound)
            return (start.timeIntervalSince1970 * 1000)...(end.timeIntervalSince1970 * 1000)
        }
        for object in SessionFiles.jsonObjects(in: data, dropFirstPartialLine: true) {
            guard object["type"] == nil, let text = object["display"] as? String,
                let timestamp = (object["timestamp"] as? NSNumber)?.doubleValue
            else { continue }
            let prompt = Prompt(text: text, timestamp: timestamp)
            switch object["conversationId"] {
            case nil:
                if let window, window.contains(timestamp) { unattributed.append(prompt) }
            case let id as String where id.lowercased() == conversation.lowercased():
                if attributed == nil { attributed = prompt }
            default:
                break
            }
        }
        let candidates = [attributed, unattributed.count == 1 ? unattributed[0] : nil]
        guard let first = candidates.compactMap({ $0 }).min(by: { $0.timestamp < $1.timestamp })
        else { return nil }
        return UntrustedText.sanitize(first.text, limit: UntrustedText.promptLimit)
    }
}

extension AntigravitySessionReader: AgentSessionReader {
    public func sessionLocation(forPID pid: Int32) -> URL? {
        presenceLock(forPID: pid)
    }

    public func details(at location: URL) -> AgentSessionDetails? {
        details(atLock: location)
    }

    /// No plain-text file records Antigravity CLI's configured mode.
    public func defaultMode() -> AgentMode? { nil }

    /// Only the first prompt is read, so once it is known the shared history is not read again.
    public var followsChanges: Bool { false }
}
