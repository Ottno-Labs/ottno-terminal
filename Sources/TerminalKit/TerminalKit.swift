import AppKit
import Darwin
import Foundation
import OSLog
import PaneNavigator
import SwiftTerm
import ThemeKit

public enum PaneCloseRisk: Equatable {
    case idle
    case activeProcess
    case unknown
}

public enum PaneLaunch: Equatable {
    case loginShell
    case commandFile(String)
    case ssh(host: String, user: String?, port: Int?)

    func processConfiguration(shell: String) -> PaneProcessConfiguration {
        switch self {
        case .loginShell:
            return PaneProcessConfiguration(
                executable: shell, arguments: [],
                executableName: "-" + URL(fileURLWithPath: shell).lastPathComponent)
        case .commandFile(let path):
            return PaneProcessConfiguration(executable: path, arguments: [], executableName: nil)
        case .ssh(let host, let user, let port):
            var arguments: [String] = []
            if let port { arguments += ["-p", String(port)] }
            if let user { arguments += ["-l", user] }
            arguments += ["--", host]
            return PaneProcessConfiguration(
                executable: "/usr/bin/ssh", arguments: arguments, executableName: nil)
        }
    }
}

struct PaneProcessConfiguration: Equatable {
    let executable: String
    let arguments: [String]
    let executableName: String?
}

@MainActor
public final class PaneSession: NSObject, LocalProcessTerminalViewDelegate {
    private static let logger = Logger(subsystem: "ai.ottno.terminal", category: "PaneSession")

    private let guardedTerminalView: GuardedTerminalView
    public var terminalView: LocalProcessTerminalView { guardedTerminalView }
    public private(set) var workingDirectory: String
    public private(set) var title: String
    public private(set) var didFallbackToHome = false
    public let launch: PaneLaunch
    public var onTitleChanged: ((String) -> Void)?
    public var onDirectoryChanged: ((String) -> Void)?
    public var onProcessTerminated: ((Int32?) -> Void)?
    /// Fires on the main actor whenever what the pane is running or reporting changes.
    public var onActivityChanged: ((PaneSignals) -> Void)?
    /// Fires on the main actor when the terminal receives an audible bell (`BEL`).
    public var onBell: (() -> Void)?
    public private(set) var activitySignals = PaneSignals()
    public var allowsTerminalClipboardWrites = false
    var clipboardWriter: (String) -> Bool = { text in
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }
    private var terminalDelegate: PaneTerminalDelegate!
    private var shellExecutable: String
    private var startPending = false
    private var terminated = false
    private var reportedTitle: String?
    private var foregroundExecutableName: String?
    private var foregroundPID: pid_t?
    private var foregroundArguments: [String] = []
    private var processExited = false
    private var shellTitleObserver: DispatchSourceProcess?
    private var foregroundTitleObserver: DispatchSourceProcess?
    private var foregroundTitlePID: pid_t?
    private var titleRefreshTask: Task<Void, Never>?
    private var titleRefreshDirty = false
    private let processMonitoringID = UUID()
    private var processStartedAt: TimeInterval?
    private var outputHandler: (@Sendable () -> Void)?
    private let inheritedEnvironment: [String: String]

    /// `environment` is what the process inherits; tests pass one with a temporary home.
    public init(
        workingDirectory: String? = nil, launch: PaneLaunch = .loginShell,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        emulationSettings: TerminalEmulationSettings = TerminalEmulationSettings()
    ) {
        inheritedEnvironment = environment
        let home = environment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let requestedDirectory = workingDirectory ?? home
        let resolution = Self.resolveDirectory(requestedDirectory, home: home)
        self.workingDirectory = resolution.path
        self.launch = launch
        shellExecutable = Self.resolvedExecutable(environment["SHELL"] ?? "/bin/zsh")
        didFallbackToHome = resolution.didFallback
        title = resolution.path
        guardedTerminalView = GuardedTerminalView(
            frame: .zero, emulationSettings: emulationSettings)
        super.init()
        terminalDelegate = PaneTerminalDelegate(session: self)
        terminalView.processDelegate = self
        terminalView.terminalDelegate = terminalDelegate
    }

    public var emulationSettings: TerminalEmulationSettings {
        guardedTerminalView.emulationSettings
    }

    public func applyEmulationSettings(_ settings: TerminalEmulationSettings) {
        guardedTerminalView.applyLiveEmulationSettings(settings)
    }

    isolated deinit {
        stopObservingProcessTitle()
    }

    public func start() {
        guard !terminated, !startPending else {
            return
        }
        startPending = true
        let environment = Self.shellEnvironment(
            inherited: inheritedEnvironment, workingDirectory: workingDirectory)
        let shell = environment["SHELL"] ?? "/bin/zsh"
        let configuration = launch.processConfiguration(shell: shell)
        shellExecutable = Self.resolvedExecutable(configuration.executable)
        let directory = workingDirectory
        let fallbackNotice =
            didFallbackToHome
            ? "\r\n[Requested folder was unavailable; opened in your home folder.]\r\n"
            : nil
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.terminated else {
                return
            }
            self.startPending = false
            self.processStartedAt = ProcessInfo.processInfo.systemUptime
            self.terminalView.startProcess(
                executable: configuration.executable,
                args: configuration.arguments,
                environment: environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" },
                execName: configuration.executableName,
                currentDirectory: directory
            )
            self.beginObservingProcessTitle()
            if let fallbackNotice {
                self.feedAppNotice(fallbackNotice)
            }
        }
    }

    /// The handler can run on the process parse thread and must return quickly.
    public func setOutputHandler(_ handler: (@Sendable () -> Void)?) {
        outputHandler = handler
        terminalView.setProcessOutputHandler(handler)
    }

    public func feedAppNotice(_ text: String) {
        terminalView.feed(text: text)
        outputHandler?()
    }

    public func terminate() {
        terminated = true
        stopObservingProcessTitle()
        guard terminalView.process?.running == true else {
            return
        }
        terminalView.terminate()
    }

    public func setBackgroundOpacity(_ opacity: CGFloat) {
        guardedTerminalView.setWindowBackgroundOpacity(opacity)
    }

    public func setThemeColors(_ theme: TerminalTheme) throws {
        guard theme.isValid else { throw TerminalThemeError.invalidTheme }
        guardedTerminalView.setProfileColors(
            foreground: theme.foreground?.nativeColor, background: theme.background?.nativeColor,
            selection: theme.selection?.nativeColor)
        let colors = zip(theme.ansiColors, SwiftTerm.Color.terminalAppColors).map {
            color, fallback in
            guard let color else { return fallback }
            return SwiftTerm.Color(
                red: UInt16((color.red * 65535).rounded()),
                green: UInt16((color.green * 65535).rounded()),
                blue: UInt16((color.blue * 65535).rounded()))
        }
        guardedTerminalView.installColors(colors)
    }

    public func closeRisk() -> PaneCloseRisk {
        guard let process = terminalView.process, process.running else {
            return .idle
        }
        if launch != .loginShell {
            return .activeProcess
        }
        return Self.inspectCloseRisk(process: process, shellExecutable: shellExecutable)
    }

    public var processMonitoringTarget: TerminalProcessTarget? {
        guard launch == .loginShell, !terminated, let process = terminalView.process,
            process.running, process.shellPid > 0, getsid(process.shellPid) == process.shellPid
        else { return nil }
        return TerminalProcessTarget(id: processMonitoringID, sessionID: process.shellPid)
    }

    public var processRunDuration: TimeInterval? {
        guard let processStartedAt else { return nil }
        return max(0, ProcessInfo.processInfo.systemUptime - processStartedAt)
    }

    static func inspectCloseRisk(process: LocalProcess, shellExecutable: String) -> PaneCloseRisk {
        let shellPID = process.shellPid
        guard shellPID > 0, getsid(shellPID) == shellPID,
            let executable = Self.processExecutable(shellPID)
        else {
            Self.logger.error("Could not inspect the running shell before closing.")
            return .unknown
        }
        if Self.resolvedExecutable(executable) != Self.resolvedExecutable(shellExecutable) {
            return .activeProcess
        }

        let pids: [pid_t]
        do {
            pids = try ProcessList.all()
        } catch {
            Self.logger.error("Could not list processes before closing.")
            return .unknown
        }
        for pid in pids where pid > 0 && pid != shellPID {
            let sessionID = getsid(pid)
            if sessionID < 0 {
                if errno != ESRCH {
                    Self.logger.error("Could not inspect a process session before closing.")
                    return .unknown
                }
                continue
            }
            guard sessionID == shellPID else {
                continue
            }
            var info = proc_bsdinfo()
            let infoSize = MemoryLayout<proc_bsdinfo>.size
            if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(infoSize)) != infoSize {
                if getsid(pid) == shellPID {
                    Self.logger.error(
                        "Could not inspect a shell-session process before closing.")
                    return .unknown
                }
                continue
            }
            if info.pbi_status != UInt32(SZOMB) {
                return .activeProcess
            }
        }
        guard getsid(shellPID) == shellPID,
            let currentExecutable = Self.processExecutable(shellPID),
            Self.resolvedExecutable(currentExecutable)
                == Self.resolvedExecutable(shellExecutable)
        else {
            Self.logger.error("The shell changed while checking processes before closing.")
            return .unknown
        }
        return .idle
    }

    public func refreshWorkingDirectory() -> String {
        guard let process = terminalView.process, process.running else {
            return workingDirectory
        }
        let shellPID = process.shellPid
        guard shellPID > 0 else {
            return workingDirectory
        }
        let shellSession = getsid(shellPID)
        guard shellSession == shellPID else {
            Self.logger.debug("Shell session unavailable while refreshing the working directory.")
            return workingDirectory
        }
        var candidates: [pid_t] = []
        switch process.duplicatePrimaryDescriptor() {
        case .success(let descriptor?):
            let foregroundGroup = tcgetpgrp(descriptor)
            close(descriptor)
            if foregroundGroup > 0, foregroundGroup != shellPID,
                getpgid(foregroundGroup) == foregroundGroup,
                getsid(foregroundGroup) == shellSession
            {
                candidates.append(foregroundGroup)
            }
        case .success(nil):
            Self.logger.debug("PTY descriptor unavailable while refreshing the working directory.")
        case .failure(let error):
            Self.logger.error(
                "Could not inspect the PTY foreground process: \(String(describing: error))")
        }
        candidates.append(shellPID)

        for pid in candidates {
            guard let path = Self.processWorkingDirectory(pid) else {
                continue
            }
            let resolution = Self.resolveDirectory(
                path, home: FileManager.default.homeDirectoryForCurrentUser.path)
            guard !resolution.didFallback else {
                continue
            }
            let oldPhysicalPath = URL(fileURLWithPath: workingDirectory)
                .resolvingSymlinksInPath().standardizedFileURL.path
            let newPhysicalPath = URL(fileURLWithPath: resolution.path)
                .resolvingSymlinksInPath().standardizedFileURL.path
            if oldPhysicalPath != newPhysicalPath {
                updateWorkingDirectory(resolution.path)
            }
            return workingDirectory
        }
        Self.logger.debug("Could not inspect a live process working directory.")
        return workingDirectory
    }

    public static func shellEnvironment(
        inherited: [String: String] = ProcessInfo.processInfo.environment,
        workingDirectory: String? = nil
    ) -> [String: String] {
        let home = inherited["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let shell = inherited["SHELL"] ?? "/bin/zsh"
        var environment = inherited
        environment["HOME"] = home
        environment["USER"] = inherited["USER"] ?? NSUserName()
        environment["LOGNAME"] = inherited["LOGNAME"] ?? NSUserName()
        environment["SHELL"] = shell
        environment["PATH"] = inherited["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        environment["TMPDIR"] = inherited["TMPDIR"] ?? NSTemporaryDirectory()
        environment["LANG"] = inherited["LANG"] ?? "en_US.UTF-8"
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "OttnoTerminal"
        environment["TERM_PROGRAM_VERSION"] =
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        environment["TERM_SESSION_ID"] = nil
        if let workingDirectory {
            environment["PWD"] = workingDirectory
            environment["OLDPWD"] = nil
        }
        return environment
    }

    public static func resolveDirectory(
        _ requested: String,
        home: String
    ) -> (path: String, didFallback: Bool) {
        let candidate = URL(fileURLWithPath: requested).standardizedFileURL.path
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory),
            isDirectory.boolValue,
            FileManager.default.isReadableFile(atPath: candidate),
            FileManager.default.isExecutableFile(atPath: candidate)
        else {
            return (URL(fileURLWithPath: home).standardizedFileURL.path, true)
        }
        return (candidate, false)
    }

    public func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    public func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        reportedTitle = title.isEmpty ? nil : title
        updateTitle(reportedTitle ?? fallbackTitle)
        if reportedTitle == nil { terminalInputSubmitted() }
        publishActivity()
    }

    fileprivate func programStatusDidChange() {
        publishActivity()
    }

    private func publishActivity() {
        guard !terminated else { return }
        let signals = PaneSignals(
            foregroundExecutable: foregroundExecutableName,
            foregroundPID: foregroundPID.map { Int32($0) },
            foregroundArguments: foregroundArguments,
            terminalTitle: reportedTitle,
            reportedStatus: Self.reportedStatus(from: terminalView.programStatusRecords),
            hasExited: processExited)
        guard signals != activitySignals else { return }
        activitySignals = signals
        onActivityChanged?(signals)
    }

    /// The most urgent record wins; among equals, the most recently updated one.
    private static func reportedStatus(
        from records: [TerminalProgramStatus]
    ) -> ReportedProgramStatus? {
        var best: ReportedProgramStatus?
        for record in records {
            let candidate = ReportedProgramStatus(
                app: record.effectiveApp ?? record.app,
                state: ReportedProgramStatus.State(rawValue: record.state.rawValue) ?? .idle,
                kind: record.kind.flatMap { ReportedProgramStatus.Kind(rawValue: $0.rawValue) },
                title: record.title, message: record.message, progress: record.progress)
            if best == nil || candidate.priority >= best!.priority { best = candidate }
        }
        return best
    }

    /// Only agent launchers need their arguments read, and only once per process.
    private func readForegroundArguments(pid: pid_t, executable: String?) -> [String] {
        guard AgentKind.mayLaunch(executable: executable)
        else { return [] }
        if pid == foregroundPID, !foregroundArguments.isEmpty { return foregroundArguments }
        return ProcessArguments.read(pid: pid) ?? []
    }

    public func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory else {
            return
        }
        guard let path = Self.localDirectory(from: directory) else {
            Self.logger.debug("Ignored an invalid or non-local terminal directory report.")
            return
        }
        let resolution = Self.resolveDirectory(
            path,
            home: FileManager.default.homeDirectoryForCurrentUser.path
        )
        guard !resolution.didFallback else {
            Self.logger.debug("Ignored an inaccessible terminal directory report.")
            return
        }
        updateWorkingDirectory(resolution.path)
    }

    private func updateWorkingDirectory(_ directory: String) {
        workingDirectory = directory
        if reportedTitle == nil {
            updateTitle(fallbackTitle)
        }
        onDirectoryChanged?(directory)
    }

    private var fallbackTitle: String {
        foregroundExecutableName.map { "\($0) — \(workingDirectory)" } ?? workingDirectory
    }

    func beginObservingProcessTitle() {
        stopObservingProcessTitle()
        guard !terminated, let process = terminalView.process, process.running,
            process.shellPid > 0
        else {
            return
        }
        let observer = DispatchSource.makeProcessSource(
            identifier: process.shellPid, eventMask: [.fork, .exec, .exit], queue: .main)
        observer.setEventHandler { [weak self] in self?.terminalInputSubmitted() }
        shellTitleObserver = observer
        observer.resume()
        terminalInputSubmitted()
    }

    public func terminalInputSubmitted() {
        guard !terminated, shellTitleObserver != nil else { return }
        titleRefreshDirty = true
        guard titleRefreshTask == nil else { return }
        titleRefreshTask = Task { @MainActor [weak self] in
            while self?.titleRefreshDirty == true {
                self?.titleRefreshDirty = false
                for delay in [50, 150, 400] {
                    do {
                        try await Task.sleep(for: .milliseconds(delay))
                    } catch {
                        if !Task.isCancelled {
                            Self.logger.error("Could not schedule a process-title refresh.")
                            self?.titleRefreshTask = nil
                        }
                        return
                    }
                    guard let session = self, !session.terminated else { return }
                    session.refreshProcessTitle()
                }
            }
            self?.titleRefreshTask = nil
        }
    }

    private func stopObservingProcessTitle() {
        shellTitleObserver?.cancel()
        foregroundTitleObserver?.cancel()
        titleRefreshTask?.cancel()
        shellTitleObserver = nil
        foregroundTitleObserver = nil
        foregroundTitlePID = nil
        titleRefreshTask = nil
        titleRefreshDirty = false
        foregroundExecutableName = nil
    }

    private func refreshProcessTitle() {
        guard let process = terminalView.process, process.running else { return }
        let shellPID = process.shellPid
        guard shellPID > 0, getsid(shellPID) == shellPID else {
            Self.logger.debug("Shell session unavailable while refreshing the process title.")
            return
        }
        let descriptor: Int32
        switch process.duplicatePrimaryDescriptor() {
        case .success(let value?):
            descriptor = value
        case .success(nil):
            Self.logger.debug("PTY descriptor unavailable while refreshing the process title.")
            return
        case .failure(let error):
            Self.logger.error(
                "Could not inspect the PTY for a process title: \(String(describing: error))")
            return
        }
        defer { close(descriptor) }
        let group = tcgetpgrp(descriptor)
        guard group > 0, let pid = Self.titleProcess(in: group, sessionID: shellPID) else {
            Self.logger.debug("Foreground process unavailable while refreshing the title.")
            observeForegroundTitleProcess(nil, shellPID: shellPID)
            foregroundExecutableName = nil
            foregroundPID = nil
            foregroundArguments = []
            if reportedTitle == nil { updateTitle(fallbackTitle) }
            publishActivity()
            return
        }
        let executable = Self.processExecutable(pid)
        guard process.running, process.shellPid == shellPID, getsid(pid) == shellPID,
            getpgid(pid) == group, tcgetpgrp(descriptor) == group
        else {
            return
        }
        observeForegroundTitleProcess(pid, shellPID: shellPID)
        if executable == nil {
            Self.logger.debug("Could not inspect the foreground executable for its title.")
        }
        foregroundExecutableName = executable.flatMap { path in
            let name = URL(fileURLWithPath: path).lastPathComponent
            guard !name.isEmpty,
                !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { return nil }
            return name
        }
        foregroundArguments = readForegroundArguments(
            pid: pid, executable: foregroundExecutableName)
        foregroundPID = pid
        // A program that exited without cleaning up leaves its last status behind; once the
        // shell is back in front, that status no longer describes anything.
        if PaneProcessClassifier.isShell(foregroundExecutableName),
            !terminalView.programStatusRecords.isEmpty
        {
            terminalView.clearProgramStatus()
        }
        _ = refreshWorkingDirectory()
        if reportedTitle == nil { updateTitle(fallbackTitle) }
        publishActivity()
    }

    private static func titleProcess(in group: pid_t, sessionID: pid_t) -> pid_t? {
        func isLiveMember(_ pid: pid_t) -> Bool {
            guard pid > 0, getpgid(pid) == group, getsid(pid) == sessionID else { return false }
            var info = proc_bsdinfo()
            let size = MemoryLayout<proc_bsdinfo>.size
            return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(size)) == size
                && info.pbi_status != UInt32(SZOMB)
        }
        if isLiveMember(group) { return group }
        do {
            return try ProcessList.all().first { $0 != group && isLiveMember($0) }
        } catch {
            logger.error("Could not inspect a foreground process group for its title.")
            return nil
        }
    }

    private func observeForegroundTitleProcess(_ pid: pid_t?, shellPID: pid_t) {
        let target = pid == shellPID ? nil : pid
        guard target != foregroundTitlePID else { return }
        foregroundTitleObserver?.cancel()
        foregroundTitleObserver = nil
        foregroundTitlePID = target
        guard let target else { return }
        let observer = DispatchSource.makeProcessSource(
            identifier: target, eventMask: [.fork, .exec, .exit], queue: .main)
        observer.setEventHandler { [weak self] in self?.terminalInputSubmitted() }
        foregroundTitleObserver = observer
        observer.resume()
    }

    private func updateTitle(_ title: String) {
        guard self.title != title else { return }
        self.title = title
        onTitleChanged?(title)
    }

    private static func localDirectory(from report: String) -> String? {
        if report.hasPrefix("/") {
            return report
        }
        guard let components = URLComponents(string: report),
            components.scheme?.lowercased() == "file",
            components.user == nil, components.password == nil, components.port == nil,
            components.query == nil, components.fragment == nil,
            let url = components.url, url.isFileURL, url.path.hasPrefix("/")
        else {
            return nil
        }
        let host = components.host?.lowercased() ?? ""
        let localHosts = [
            "", "localhost", "127.0.0.1", "::1", "[::1]",
            ProcessInfo.processInfo.hostName.lowercased(),
        ]
        guard localHosts.contains(host) else {
            return nil
        }
        return url.path
    }

    private static func processWorkingDirectory(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = MemoryLayout<proc_vnodepathinfo>.size
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(size)) == size else {
            return nil
        }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            let path = bytes.prefix { $0 != 0 }
            guard path.count < bytes.count else {
                return nil
            }
            return String(bytes: path, encoding: .utf8)
        }
    }

    private static func processExecutable(_ pid: pid_t) -> String? {
        var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &path, UInt32(path.count)) > 0,
            let end = path.firstIndex(of: 0)
        else {
            return nil
        }
        return String(bytes: path[..<end], encoding: .utf8)
    }

    private static func resolvedExecutable(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    public func processTerminated(source: TerminalView, exitCode: Int32?) {
        guard !terminated else {
            return
        }
        stopObservingProcessTitle()
        foregroundPID = nil
        foregroundArguments = []
        processExited = true
        if reportedTitle == nil { updateTitle(fallbackTitle) }
        publishActivity()
        onProcessTerminated?(exitCode)
    }

    fileprivate func writeTerminalClipboard(_ data: Data) {
        guard !terminated, allowsTerminalClipboardWrites else {
            Self.logger.debug("Blocked a terminal clipboard write.")
            return
        }
        guard let text = String(data: data, encoding: .utf8) else {
            Self.logger.error("Rejected a terminal clipboard write with invalid UTF-8.")
            return
        }
        guard clipboardWriter(text) else {
            Self.logger.error("Failed to write terminal text to the clipboard.")
            NSSound.beep()
            return
        }
    }
}

@MainActor
private final class PaneTerminalDelegate: TerminalViewDelegate {
    weak var session: PaneSession?

    init(session: PaneSession) {
        self.session = session
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard let session else {
            return
        }
        session.terminalView.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func setTerminalTitle(source: TerminalView, title: String) {
        guard let session else {
            return
        }
        session.setTerminalTitle(source: session.terminalView, title: title)
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        session?.hostCurrentDirectoryUpdate(source: source, directory: directory)
    }

    func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        session?.programStatusDidChange()
    }

    func bell(source: TerminalView) {
        session?.onBell?()
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        session?.terminalView.send(source: source, data: data)
        if data.contains(0x0a) || data.contains(0x0d) {
            session?.terminalInputSubmitted()
        }
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        session?.writeTerminalClipboard(content)
    }

    func clipboardRead(source: TerminalView) -> Data? {
        nil
    }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        request.openDefault()
    }
}
