import AppKit
import Darwin
import Foundation
import PaneNavigator
import SwiftTerm
import Testing

@testable import TerminalKit

private final class PTYTestDelegate: LocalProcessDelegate {
    private let outputLock = NSLock()
    private var bytes: [UInt8] = []

    var output: String {
        outputLock.lock()
        defer { outputLock.unlock() }
        return String(decoding: bytes, as: UTF8.self)
    }

    func processTerminated(_ source: LocalProcess, exitCode: Int32?) {}
    func dataReceived(slice: ArraySlice<UInt8>) {
        outputLock.lock()
        bytes.append(contentsOf: slice)
        outputLock.unlock()
    }
    func getWindowSize() -> winsize {
        winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    }
}

@MainActor
private final class TerminalResponseCapture: TerminalViewDelegate {
    var responses: [[UInt8]] = []

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        responses.append(Array(data))
    }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func bell(source: TerminalView) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func kittyClipboardCapabilities(source: TerminalView) -> KittyClipboardCapabilities { [] }
    func kittyClipboardAvailableMimeTypes(
        source: TerminalView, location: KittyClipboardLocation
    ) -> [String]? { nil }
    func kittyClipboardRead(
        source: TerminalView, location: KittyClipboardLocation, mimeType: String
    ) -> KittyClipboardReadResult? { nil }
    func kittyClipboardWrite(
        source: TerminalView, location: KittyClipboardLocation, content: KittyClipboardWriteContent
    ) -> KittyClipboardWriteResult { .unsupported }
    func kittyClipboardRequestPermission(
        source: TerminalView, request: KittyClipboardPermissionRequest
    ) -> KittyClipboardPermissionResult { .deny }
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
}

@MainActor
final class OutputSignalCount {
    var value = 0
}

@MainActor
@Test func directoryFallbackNoticeSignalsOutput() async throws {
    let session = PaneSession(
        workingDirectory: "/ottno-missing-\(UUID().uuidString)", launch: .commandFile("/bin/cat"))
    defer { session.terminate() }
    let signals = OutputSignalCount()
    session.setOutputHandler {
        Task { @MainActor in signals.value += 1 }
    }
    session.start()
    for _ in 0..<100 where signals.value == 0 {
        try await Task.sleep(for: .milliseconds(10))
    }
    let snapshot = try #require(
        session.terminalView.terminalContentSnapshot(region: .history(maximumScrollbackRows: 100)))
    #expect(session.didFallbackToHome)
    #expect(
        snapshot.rows.map(\.text).joined(separator: "\n")
            .contains("Requested folder was unavailable"))
    #expect(signals.value > 0)
}

@MainActor
@Test func osc52ClipboardWritesRequireOptInAndReadsAreDenied() async throws {
    let session = PaneSession()
    defer { session.terminate() }
    let view = session.terminalView
    let delegate = try #require(view.terminalDelegate)
    var writes: [String] = []
    session.clipboardWriter = {
        writes.append($0)
        return true
    }
    let text = "terminal clipboard text"
    delegate.clipboardCopy(source: view, content: Data(text.utf8))
    #expect(writes.isEmpty)
    #expect(delegate.clipboardRead(source: view) == nil)

    session.allowsTerminalClipboardWrites = true
    let encoded = Data(text.utf8).base64EncodedString()
    view.feed(text: "\u{1b}]52;c;\(encoded)\u{7}")
    for _ in 0..<200 where writes.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(writes == [text])
    delegate.clipboardCopy(source: view, content: Data([0xff]))
    #expect(writes == [text])
    #expect(delegate.clipboardRead(source: view) == nil)
    session.allowsTerminalClipboardWrites = false
    delegate.clipboardCopy(source: view, content: Data("blocked".utf8))
    #expect(writes == [text])
    session.allowsTerminalClipboardWrites = true
    session.terminate()
    delegate.clipboardCopy(source: view, content: Data("after termination".utf8))
    #expect(writes == [text])
}

@MainActor
@Test func titleReportsAreSuppressedWithoutBlockingOtherTerminalReplies() async throws {
    let guarded = GuardedTerminalView(frame: .zero)
    let capture = TerminalResponseCapture()
    guarded.terminalDelegate = capture
    guarded.feed(text: "\u{1b}[20t\u{1b}[21t\u{1b}[5n")
    for _ in 0..<200 where capture.responses.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(capture.responses == [[0x1b, 0x5b, 0x30, 0x6e]])

    capture.responses.removeAll()
    guarded.feed(text: "\u{1b} G\u{1b}[20t\u{1b}[21t\u{1b}[5n")
    for _ in 0..<200 where capture.responses.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(capture.responses == [[0x9b, 0x30, 0x6e]])
}

@MainActor
@Test func titleReportsAreSuppressedForRealPTYOutput() async throws {
    let session = PaneSession()
    defer { session.terminate() }
    let script = #"""
        export LC_ALL=C
        stty raw -echo
        printf '\033[20t\033[21t\033[5n'
        IFS= read -r -n 4 -t 15 reply
        printf '\r\nREPLY:'
        sleep 0.2
        printf '%s:END\r\n' "$(printf %s "$reply" | od -An -tx1 | tr -d ' \n')"
        sleep 1
        """#
    session.terminalView.startProcess(
        executable: "/bin/bash", args: ["-c", script],
        environment: ["PATH=/usr/bin:/bin", "LC_ALL=C"])
    var output = ""
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(20))
    while clock.now < deadline {
        output =
            session.terminalView.terminalContentSnapshot(region: .viewport)?.rows.map(\.text)
            .joined(separator: "\n") ?? ""
        if output.contains(":END") {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(output.contains("REPLY:1b5b306e:END"))
}

@Test func loginShellReceivesInheritedEnvironmentAndWorkingDirectory() async throws {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .resolvingSymlinksInPath()
    try fileManager.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
        do {
            try fileManager.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove test directory: \(error)")
        }
    }
    try Data("export OTTNO_PROFILE_LOADED=loaded\n".utf8)
        .write(to: root.appendingPathComponent(".zprofile"))

    let environment = await PaneSession.shellEnvironment(
        inherited: [
            "HOME": root.path,
            "ZDOTDIR": root.path,
            "SHELL": "/bin/zsh",
            "PATH": "/usr/bin:/bin",
            "CUSTOM_SETTING": "preserved",
            "SSH_AUTH_SOCK": "/tmp/test-agent.sock",
        ],
        workingDirectory: root.path
    )
    let command = #"""
        if [[ -o login ]]; then print 'LOGIN=yes'; else print 'LOGIN=no'; fi
        printf 'CUSTOM=%s\nSOCK=%s\nPWD=%s\nPROFILE=%s\nDONE\n' \
          "$CUSTOM_SETTING" "$SSH_AUTH_SOCK" "$PWD" "$OTTNO_PROFILE_LOADED"
        """#
    let delegate = PTYTestDelegate()
    let process = LocalProcess(delegate: delegate)
    defer { process.terminate() }
    try process.startProcessChecked(
        executable: "/bin/zsh",
        args: ["-c", command],
        environment: environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" },
        execName: "-zsh",
        currentDirectory: root.path
    ).get()
    for _ in 0..<300 {
        if delegate.output.contains("DONE") {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    let output = delegate.output
    #expect(output.contains("LOGIN=yes"))
    #expect(output.contains("CUSTOM=preserved"))
    #expect(output.contains("SOCK=/tmp/test-agent.sock"))
    #expect(output.contains("PWD=\(root.path)"))
    #expect(output.contains("PROFILE=loaded"))
    #expect(output.contains("DONE"))
}

@Test func serialPTYSpawnsDoNotInheritEarlierMaster() async throws {
    let firstDelegate = PTYTestDelegate()
    let secondDelegate = PTYTestDelegate()
    let first = LocalProcess(delegate: firstDelegate)
    let second = LocalProcess(delegate: secondDelegate)
    try first.startProcessChecked(executable: "/bin/sleep", args: ["15"]).get()
    defer { first.terminate() }
    let firstFD = first.childfd
    try #require(firstFD > 2)
    let flags = fcntl(firstFD, F_GETFD)
    try #require(flags >= 0)
    #expect(flags & FD_CLOEXEC != 0)

    try second.startProcessChecked(executable: "/bin/sleep", args: ["15"]).get()
    defer { second.terminate() }
    let secondPID = second.shellPid
    try #require(secondPID > 0)
    try await Task.sleep(for: .milliseconds(100))
    let inspector = Process()
    inspector.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    inspector.arguments = ["-n", "-p", "\(secondPID)", "-Ff"]
    let output = Pipe()
    let errors = Pipe()
    inspector.standardOutput = output
    inspector.standardError = errors
    try inspector.run()
    inspector.waitUntilExit()
    let stdout = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let stderr = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    let fields = stdout.split(separator: "\n")
    #expect(inspector.terminationStatus == 0)
    #expect(fields.contains("f0"))
    #expect(!fields.contains("f\(firstFD)"))
    #expect(stderr.isEmpty)
}

@MainActor
@Test func terminatingBeforeQueuedStartDoesNotLaunchShell() async throws {
    let session = PaneSession()
    defer { session.terminate() }
    session.start()
    session.terminate()
    session.start()
    try await Task.sleep(for: .milliseconds(100))
    #expect(!session.terminalView.process.running)
    #expect(session.terminalView.process.shellPid == 0)
}

@MainActor
@Test func shellExitIsReportedAndExplicitTerminationIsNot() async throws {
    let exited = PaneSession()
    defer { exited.terminate() }
    var exitCodes: [Int32?] = []
    exited.onProcessTerminated = { exitCodes.append($0) }
    exited.terminalView.startProcess(executable: "/bin/sh", args: ["-c", "exit 42"])
    for _ in 0..<200 where exitCodes.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(exitCodes.count == 1)
    #expect(exitCodes.first == 42)

    let stopped = PaneSession()
    defer { stopped.terminate() }
    var didReportExit = false
    stopped.onProcessTerminated = { _ in didReportExit = true }
    stopped.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    let process = try #require(stopped.terminalView.process)
    try #require(process.running)
    stopped.terminate()
    for _ in 0..<200 where process.running {
        try await Task.sleep(for: .milliseconds(10))
    }
    try await Task.sleep(for: .milliseconds(50))
    #expect(!process.running)
    #expect(!didReportExit)
}

@MainActor
@Test func closeRiskDetectsForegroundBackgroundAndExecProcesses() async throws {
    let session = PaneSession()
    defer { session.terminate() }
    #expect(session.closeRisk() == .idle)
    let unstartedDelegate = PTYTestDelegate()
    let unstarted = LocalProcess(delegate: unstartedDelegate)
    #expect(
        PaneSession.inspectCloseRisk(process: unstarted, shellExecutable: "/bin/zsh") == .unknown)
    session.terminalView.startProcess(
        executable: "/bin/zsh",
        args: ["-f", "-i"],
        environment: ["TERM=xterm-256color", "PATH=/usr/bin:/bin", "HOME=/tmp"]
    )
    let process = try #require(session.terminalView.process)
    try #require(process.running)

    func waitForRisk(_ expected: PaneCloseRisk) async throws -> Bool {
        for _ in 0..<200 {
            if PaneSession.inspectCloseRisk(process: process, shellExecutable: "/bin/zsh")
                == expected
            {
                return true
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    try #require(await waitForRisk(.idle))
    process.send(data: Array("sleep 15\n".utf8)[...])
    try #require(await waitForRisk(.activeProcess))
    process.send(data: [3][...])
    try #require(await waitForRisk(.idle))

    process.send(data: Array("sleep 15 &\n".utf8)[...])
    try #require(await waitForRisk(.activeProcess))
    process.send(data: Array("kill %1\n".utf8)[...])
    try #require(await waitForRisk(.idle))

    let shellPID = process.shellPid
    process.send(data: Array("exec /bin/sleep 15\n".utf8)[...])
    try #require(await waitForRisk(.activeProcess))
    #expect(process.shellPid == shellPID)
}

@MainActor
@Test func processMonitorObservesIndependentBackgroundJobs() async throws {
    let session = PaneSession()
    defer { session.terminate() }
    session.terminalView.startProcess(
        executable: "/bin/zsh", args: ["-f", "-i"],
        environment: ["PATH=/usr/bin:/bin", "HOME=/tmp", "TERM=xterm-256color"])
    let process = try #require(session.terminalView.process)
    var pendingTarget = session.processMonitoringTarget
    for _ in 0..<500 where pendingTarget == nil {
        try await Task.sleep(for: .milliseconds(10))
        pendingTarget = session.processMonitoringTarget
    }
    let target = try #require(pendingTarget)
    process.send(data: Array("sleep 30 & sleep 30 &\n".utf8)[...])
    var groups: Set<TerminalProcessGroup> = []
    var observedGroups: Set<TerminalProcessGroup> = []
    func stopObservedJobs() {
        for group in observedGroups {
            let pid = group.groupID
            guard group.targetID == target.id, pid > 0,
                getsid(pid) == target.sessionID, getpgid(pid) == pid
            else { continue }
            if kill(pid, SIGTERM) != 0 && errno != ESRCH {
                Issue.record("Could not terminate an observed test job.")
            }
        }
    }
    defer { stopObservedJobs() }
    for _ in 0..<100 {
        let snapshot = try TerminalProcessMonitor.sample([target])
        groups = snapshot.groups
        observedGroups.formUnion(groups)
        if groups.count >= 2 { break }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(groups.count >= 2)
    stopObservedJobs()
    for _ in 0..<300 {
        if try TerminalProcessMonitor.sample([target]).groups.isEmpty { break }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(try TerminalProcessMonitor.sample([target]).groups.isEmpty)
}

@MainActor
@Test func multilinePasteRequiresConfirmationAndUsesTheCapturedText() throws {
    _ = NSApplication.shared
    let view = GuardedTerminalView(frame: .zero)
    var clipboard = "single line"
    var pasted: [String] = []
    view.clipboardReader = { clipboard }
    view.pasteTextHandler = { pasted.append($0) }

    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    defer { window.close() }
    view.setMarkedText(
        "composing", selectedRange: NSRange(location: 0, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(view.hasMarkedText())
    view.paste(view)
    #expect(!view.hasMarkedText())
    #expect(pasted == ["single line"])

    var reply: ((Bool) -> Void)?
    view.confirmationHandler = { _, completion in reply = completion }

    clipboard = "first line\r\nsecond line"
    view.paste(view)
    try #require(reply != nil)
    #expect(pasted == ["single line"])
    clipboard = "changed after confirmation\n"
    reply?(true)
    #expect(pasted == ["single line", "first line\r\nsecond line"])

    reply = nil
    view.paste(view)
    try #require(reply != nil)
    reply?(false)
    #expect(pasted.count == 2)

    reply = nil
    view.paste(view)
    try #require(reply != nil)
    window.contentView = NSView()
    reply?(true)
    #expect(pasted.count == 2)
}

@MainActor
@Test func fileDropsQuoteLocalPathsAndRejectInvalidItems() throws {
    _ = NSApplication.shared
    let view = GuardedTerminalView(frame: .zero)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    let drag = TestDraggingInfo(window: window)
    drag.draggingSourceOperationMask = .copy
    defer {
        drag.draggingPasteboard.releaseGlobally()
        window.close()
    }

    let first = URL(fileURLWithPath: "/tmp/space 'quote' $(echo WRONG);file")
    let second = URL(fileURLWithPath: "/tmp/unicode-é")
    let third = try #require(URL(string: "file:///tmp/a/link/../target"))
    #expect(
        drag.draggingPasteboard.writeObjects([first as NSURL, second as NSURL, third as NSURL]))
    var pasted: String?
    view.pasteTextHandler = { pasted = $0 }
    view.clipboardReader = {
        Issue.record("A file drop must not read the clipboard.")
        return nil
    }
    view.setMarkedText(
        "composing", selectedRange: NSRange(location: 0, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(view.draggingEntered(drag) == .copy)
    #expect(view.prepareForDragOperation(drag))
    #expect(view.performDragOperation(drag))
    #expect(!view.hasMarkedText())

    let shell = Process()
    let output = Pipe()
    shell.executableURL = URL(fileURLWithPath: "/bin/sh")
    let quoted = try #require(pasted)
    shell.arguments = ["-c", "printf '%s\\n' \(quoted)"]
    shell.standardOutput = output
    try shell.run()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    shell.waitUntilExit()
    #expect(shell.terminationStatus == 0)
    #expect(
        String(decoding: result, as: UTF8.self)
            == "\(first.path)\n\(second.path)\n\(third.path)\n")

    let remote = try #require(URL(string: "file://remote.example/tmp/file"))
    let control = URL(fileURLWithPath: "/tmp/name\nother")
    for rejected in [[remote], [first, remote], [control]] {
        drag.draggingPasteboard.clearContents()
        #expect(drag.draggingPasteboard.writeObjects(rejected.map { $0 as NSURL }))
        #expect(view.draggingEntered(drag).isEmpty)
        #expect(!view.prepareForDragOperation(drag))
    }
    drag.draggingPasteboard.clearContents()
    #expect(drag.draggingPasteboard.writeObjects([first as NSURL]))
    drag.draggingSourceOperationMask = .move
    #expect(view.draggingEntered(drag).isEmpty)
    drag.draggingSourceOperationMask = .copy
    #expect(view.prepareForDragOperation(drag))
    drag.draggingPasteboard.clearContents()
    #expect(drag.draggingPasteboard.writeObjects([remote as NSURL]))
    #expect(!view.performDragOperation(drag))
    #expect(pasted == quoted)

    drag.draggingPasteboard.clearContents()
    #expect(drag.draggingPasteboard.writeObjects([first as NSURL]))
    var reply: ((Bool) -> Void)?
    view.clipboardReader = { "first\nsecond" }
    view.confirmationHandler = { _, completion in reply = completion }
    view.paste(view)
    try #require(reply != nil)
    #expect(view.draggingEntered(drag).isEmpty)
    reply?(false)
    #expect(pasted == quoted)
}

@MainActor
@Test func fileDropsUseBracketedTerminalPaste() async throws {
    _ = NSApplication.shared
    let view = GuardedTerminalView(frame: .zero)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    let drag = TestDraggingInfo(window: window)
    drag.draggingSourceOperationMask = .copy
    defer {
        drag.draggingPasteboard.releaseGlobally()
        window.close()
    }
    let capture = TerminalResponseCapture()
    view.terminalDelegate = capture
    view.feed(text: "\u{1b}[?2004h")
    for _ in 0..<200 where view.terminalInputStateSnapshot()?.bracketedPasteMode != true {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(view.terminalInputStateSnapshot()?.bracketedPasteMode == true)
    let url = URL(fileURLWithPath: "/tmp/drop target")
    #expect(drag.draggingPasteboard.writeObjects([url as NSURL]))
    #expect(view.performDragOperation(drag))
    for _ in 0..<200 where capture.responses.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(capture.responses == [Array("\u{1b}[200~'/tmp/drop target'\u{1b}[201~".utf8)])
}

@MainActor
@Test func confirmedMultilinePasteReachesThePTY() async throws {
    _ = NSApplication.shared
    let view = GuardedTerminalView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    defer {
        view.terminate()
        window.close()
    }
    view.clipboardReader = { "paste first line\npaste second line" }
    view.confirmationHandler = { _, reply in reply(true) }
    view.startProcess(executable: "/bin/cat")
    try #require(view.process.running)
    view.paste(view)

    var output = ""
    for _ in 0..<200 {
        output =
            view.terminalContentSnapshot(region: .viewport)?.rows.map(\.text)
            .joined(separator: "\n") ?? ""
        if output.contains("paste first line") && output.contains("paste second line") {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(output.contains("paste first line"))
    #expect(output.contains("paste second line"))
}

@MainActor
@Test func releasingBeforeQueuedStartDoesNotLaunchShell() async throws {
    var session: PaneSession? = PaneSession()
    let view = try #require(session?.terminalView)
    defer {
        if view.process.running {
            view.terminate()
        }
    }
    session?.start()
    session = nil
    try await Task.sleep(for: .milliseconds(100))
    #expect(!view.process.running)
    #expect(view.process.shellPid == 0)
}

@MainActor
@Test func terminatingSixteenSessionsReapsTheirChildren() async throws {
    let sessions = (0..<16).map { _ in PaneSession() }
    defer {
        for session in sessions {
            session.terminate()
        }
    }

    for session in sessions {
        session.terminalView.startProcess(executable: "/bin/sleep", args: ["15"])
    }
    let processes = try sessions.map { try #require($0.terminalView.process) }
    try #require(processes.allSatisfy { $0.running && $0.shellPid > 0 })
    try #require(Set(processes.map(\.shellPid)).count == sessions.count)

    for session in sessions {
        session.terminate()
    }
    for _ in 0..<100 {
        if processes.allSatisfy({ !$0.running }) {
            break
        }
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(processes.allSatisfy { !$0.running })
    #expect(processes.allSatisfy { $0.shellPid == 0 })
}

@MainActor
@Test func releasingSixteenSessionsTerminatesForegroundJobs() async throws {
    var sessions = (0..<16).map { _ in PaneSession() }
    defer {
        for session in sessions {
            session.terminate()
        }
    }
    for session in sessions {
        session.terminalView.startProcess(
            executable: "/bin/zsh",
            args: ["-f", "-i"],
            environment: ["TERM=xterm-256color", "PATH=/usr/bin:/bin", "HOME=/tmp"]
        )
    }
    var processes = try sessions.map { try #require($0.terminalView.process) }
    let shellPIDs = processes.map(\.shellPid)
    try #require(shellPIDs.allSatisfy { $0 > 0 })
    try #require(Set(shellPIDs).count == sessions.count)
    for process in processes {
        process.send(data: Array("sleep 25\n".utf8)[...])
    }

    var foregroundPIDs = Array(repeating: pid_t(0), count: processes.count)
    for _ in 0..<200 {
        for (index, process) in processes.enumerated() where foregroundPIDs[index] == 0 {
            let descriptor = try #require(try process.duplicatePrimaryDescriptor().get())
            let foregroundGroup = tcgetpgrp(descriptor)
            close(descriptor)
            if foregroundGroup > 0 && foregroundGroup != shellPIDs[index] {
                foregroundPIDs[index] = foregroundGroup
            }
        }
        if foregroundPIDs.allSatisfy({ $0 > 0 }) {
            break
        }
        try await Task.sleep(for: .milliseconds(50))
    }
    try #require(foregroundPIDs.allSatisfy { $0 > 0 })
    let childPIDs = shellPIDs + foregroundPIDs
    try #require(Set(childPIDs).count == sessions.count * 2)
    for session in sessions {
        session.terminate()
    }
    sessions.removeAll()
    processes.removeAll()

    for _ in 0..<200 {
        if childPIDs.allSatisfy({ kill($0, 0) == -1 && errno == ESRCH }) {
            break
        }
        try await Task.sleep(for: .milliseconds(50))
    }
    for pid in childPIDs {
        #expect(kill(pid, 0) == -1 && errno == ESRCH)
    }
}

@MainActor
@Test func shellEnvironmentIncludesTerminalIdentityAndLoginShellDefaults() {
    let environment = PaneSession.shellEnvironment(inherited: ["HOME": "/tmp/user", "USER": "test"])

    #expect(environment["HOME"] == "/tmp/user")
    #expect(environment["SHELL"] == "/bin/zsh")
    #expect(environment["TERM"] == "xterm-256color")
    #expect(environment["COLORTERM"] == "truecolor")
    #expect(environment["TERM_PROGRAM"] == "OttnoTerminal")
    #expect(environment["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
}

@MainActor
@Test func shellEnvironmentPreservesInheritedSettingsAndOverridesTerminalIdentity() {
    let environment = PaneSession.shellEnvironment(
        inherited: [
            "HOME": "/tmp/user",
            "PATH": "/custom/bin:/usr/bin",
            "SSH_AUTH_SOCK": "/tmp/agent.sock",
            "LC_CTYPE": "en_US.UTF-8",
            "CUSTOM_SETTING": "value",
            "TERM": "old-term",
            "TERM_PROGRAM": "OtherTerminal",
            "TERM_PROGRAM_VERSION": "old-version",
            "COLORTERM": "old-color",
            "TERM_SESSION_ID": "parent-session",
            "PWD": "/previous",
            "OLDPWD": "/older",
        ],
        workingDirectory: "/tmp/current")

    #expect(environment["PATH"] == "/custom/bin:/usr/bin")
    #expect(environment["SSH_AUTH_SOCK"] == "/tmp/agent.sock")
    #expect(environment["LC_CTYPE"] == "en_US.UTF-8")
    #expect(environment["CUSTOM_SETTING"] == "value")
    #expect(environment["TERM"] == "xterm-256color")
    #expect(environment["TERM_PROGRAM"] == "OttnoTerminal")
    #expect(environment["TERM_PROGRAM_VERSION"] != "old-version")
    #expect(environment["COLORTERM"] == "truecolor")
    #expect(environment["TERM_SESSION_ID"] == nil)
    #expect(environment["PWD"] == "/tmp/current")
    #expect(environment["OLDPWD"] == nil)
}

@MainActor
@Test func oscSevenUpdatesWorkingDirectoryFromLocalFileURL() async throws {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("folder #1%")
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        do {
            try fileManager.removeItem(at: directory.deletingLastPathComponent())
        } catch {
            Issue.record("Failed to remove test directory: \(error)")
        }
    }

    let session = PaneSession()
    var changedDirectory: String?
    session.onDirectoryChanged = { changedDirectory = $0 }
    let url = directory.absoluteString
    session.terminalView.feed(text: "\u{1b}]7;\(url)\u{7}")
    for _ in 0..<100 where changedDirectory == nil {
        try await Task.sleep(for: .milliseconds(10))
    }
    let expected = directory.standardizedFileURL.path
    #expect(session.workingDirectory == expected)
    #expect(changedDirectory == expected)

    for host in ["localhost", ProcessInfo.processInfo.hostName] {
        var components = try #require(
            URLComponents(url: directory, resolvingAgainstBaseURL: false))
        components.host = host
        guard let url = components.url else {
            Issue.record("Could not construct a local file URL.")
            return
        }
        changedDirectory = nil
        session.hostCurrentDirectoryUpdate(
            source: session.terminalView,
            directory: url.absoluteString
        )
        #expect(changedDirectory == expected)
    }
}

@MainActor
@Test func terminalReportedTitlesTakePrecedenceOverDirectoryChanges() async throws {
    let session = PaneSession(workingDirectory: "/private/tmp")
    defer { session.terminate() }
    let temporaryDirectory = URL(fileURLWithPath: "/private/tmp").standardizedFileURL.path
    var titles: [String] = []
    session.onTitleChanged = { titles.append($0) }
    #expect(session.title == temporaryDirectory)

    session.terminalView.feed(text: "\u{1b}]0;Build task\u{7}")
    for _ in 0..<100 where session.title != "Build task" {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(session.title == "Build task")
    session.hostCurrentDirectoryUpdate(source: session.terminalView, directory: "/")
    #expect(session.workingDirectory == "/")
    #expect(session.title == "Build task")

    session.terminalView.feed(text: "\u{1b}]0;\u{7}")
    for _ in 0..<100 where session.title != "/" {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(session.title == "/")
    session.hostCurrentDirectoryUpdate(source: session.terminalView, directory: "/private/tmp")
    #expect(session.title == temporaryDirectory)
    #expect(titles == ["Build task", "/", temporaryDirectory])
}

@MainActor
@Test func startedPaneSessionObservesItsProcessTitle() async throws {
    let session = PaneSession(workingDirectory: "/private/tmp", launch: .commandFile("/bin/cat"))
    defer { session.terminate() }
    session.start()
    let expected = "cat — \(session.workingDirectory)"
    for _ in 0..<300 where session.title != expected {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(session.title == expected)
}

@MainActor
@Test func processTitleTracksForegroundJobsAndShellDirectories() async throws {
    let session = PaneSession(workingDirectory: "/private/tmp")
    session.terminalView.startProcess(
        executable: "/bin/zsh", args: ["-f", "-i"],
        environment: ["PATH=/usr/bin:/bin", "HOME=/tmp", "TERM=xterm-256color"],
        currentDirectory: "/private/tmp")
    let process = try #require(session.terminalView.process)
    defer {
        let shellPID = process.shellPid
        if shellPID > 0, getsid(shellPID) == shellPID,
            case .success(let descriptor?) = process.duplicatePrimaryDescriptor()
        {
            let group = tcgetpgrp(descriptor)
            close(descriptor)
            if group > 0, group != shellPID {
                do {
                    for pid in try ProcessList.all()
                    where pid > 0 && getpgid(pid) == group && getsid(pid) == shellPID {
                        if kill(pid, SIGTERM) != 0 && errno != ESRCH {
                            Issue.record("Could not terminate a test foreground process.")
                        }
                    }
                } catch {
                    Issue.record("Could not inspect test foreground processes.")
                }
            }
        }
        session.terminate()
    }
    try #require(process.running)
    session.beginObservingProcessTitle()

    func waitForTitle(_ expected: String) async throws {
        for _ in 0..<300 where session.title != expected {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(session.title == expected)
    }

    let directory = session.workingDirectory
    try await waitForTitle("zsh — \(directory)")
    process.send(data: Array("sleep 15\n".utf8)[...])
    try await waitForTitle("sleep — \(directory)")

    session.setTerminalTitle(source: session.terminalView, title: "Reported title")
    process.send(data: [3][...])
    try await Task.sleep(for: .milliseconds(700))
    #expect(session.title == "Reported title")
    session.setTerminalTitle(source: session.terminalView, title: "")
    try await waitForTitle("zsh — \(directory)")

    process.send(data: Array("printf x | sleep 15\n".utf8)[...])
    try await waitForTitle("sleep — \(directory)")
    process.send(data: [3][...])
    try await waitForTitle("zsh — \(directory)")

    process.send(data: Array("cd /\n".utf8)[...])
    session.terminalInputSubmitted()
    try await waitForTitle("zsh — /")
    process.send(data: Array("exec /bin/sleep 15\n".utf8)[...])
    try await waitForTitle("sleep — /")
}

@MainActor
@Test func processTitleRefreshDoesNotRetainAReleasedSession() async throws {
    var session: PaneSession? = PaneSession()
    let view = try #require(session?.terminalView)
    view.startProcess(executable: "/bin/sleep", args: ["15"])
    defer { view.terminate() }
    try #require(view.process.running)
    session?.beginObservingProcessTitle()
    try await Task.sleep(for: .milliseconds(10))
    let isReleased = { [weak session] in session == nil }
    session = nil
    #expect(isReleased())
}

@MainActor
@Test func discoversShellAndForegroundWorkingDirectoriesWithoutOSCSeven() async throws {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let shellDirectory = root.appendingPathComponent("shell folder")
    let foregroundDirectory = root.appendingPathComponent("foreground folder")
    try fileManager.createDirectory(at: shellDirectory, withIntermediateDirectories: true)
    try fileManager.createDirectory(at: foregroundDirectory, withIntermediateDirectories: true)
    defer {
        do {
            try fileManager.removeItem(at: root)
        } catch {
            Issue.record("Failed to remove test directory: \(error)")
        }
    }

    let session = PaneSession(workingDirectory: root.path)
    defer { session.terminate() }
    session.terminalView.startProcess(
        executable: "/bin/zsh",
        args: ["-f", "-i"],
        environment: ["TERM=xterm-256color", "PATH=/usr/bin:/bin", "HOME=/tmp"],
        currentDirectory: root.path
    )
    let process = try #require(session.terminalView.process)
    try #require(process.running)
    var changedDirectory: String?
    session.onDirectoryChanged = { changedDirectory = $0 }

    let shellPath = shellDirectory.path.replacingOccurrences(of: "'", with: "'\\''")
    process.send(data: Array("cd -- '\(shellPath)'\n".utf8)[...])
    let expectedShell = shellDirectory.resolvingSymlinksInPath().standardizedFileURL.path
    for _ in 0..<200 {
        if session.refreshWorkingDirectory() == expectedShell {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.workingDirectory == expectedShell)
    #expect(changedDirectory == expectedShell)

    let foregroundPath = foregroundDirectory.path.replacingOccurrences(of: "'", with: "'\\''")
    process.send(data: Array("(cd -- '\(foregroundPath)' && exec /bin/sleep 15)\n".utf8)[...])
    let expectedForeground = foregroundDirectory.resolvingSymlinksInPath().standardizedFileURL.path
    for _ in 0..<200 {
        if session.refreshWorkingDirectory() == expectedForeground {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.workingDirectory == expectedForeground)
    #expect(changedDirectory == expectedForeground)

    process.send(data: [3][...])
    for _ in 0..<200 {
        if session.refreshWorkingDirectory() == expectedShell {
            break
        }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.workingDirectory == expectedShell)
    #expect(changedDirectory == expectedShell)
}

@MainActor
@Test func workingDirectoryReportsRejectNonLocalFileURLs() {
    let directory = FileManager.default.temporaryDirectory.standardizedFileURL.path
    let session = PaneSession(workingDirectory: directory)
    var didNotify = false
    session.onDirectoryChanged = { _ in didNotify = true }
    for report in [
        "file://remote.invalid\(directory)",
        "https://localhost\(directory)",
        "file://localhost\(directory)?unexpected=1",
    ] {
        session.hostCurrentDirectoryUpdate(source: session.terminalView, directory: report)
    }

    #expect(session.workingDirectory == directory)
    #expect(!didNotify)
}

@MainActor
@Test func inaccessibleWorkingDirectoryFallsBackToHome() {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let resolution = PaneSession.resolveDirectory("/path/that/does/not/exist", home: home)

    #expect(resolution.path == URL(fileURLWithPath: home).standardizedFileURL.path)
    #expect(resolution.didFallback)
}

@MainActor
@Test func readableDirectoryIsPreserved() {
    let directory = FileManager.default.temporaryDirectory.path
    let resolution = PaneSession.resolveDirectory(directory, home: "/")

    #expect(resolution.path == URL(fileURLWithPath: directory).standardizedFileURL.path)
    #expect(!resolution.didFallback)
}

@MainActor
@Test func nonTraversableDirectoryFallsBackToHome() throws {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
    defer {
        do {
            try fileManager.removeItem(at: directory)
        } catch {
            Issue.record("Failed to remove test directory: \(error)")
        }
    }
    try fileManager.setAttributes([.posixPermissions: 0o400], ofItemAtPath: directory.path)
    try #require(fileManager.isReadableFile(atPath: directory.path))
    try #require(!fileManager.isExecutableFile(atPath: directory.path))

    let resolution = PaneSession.resolveDirectory(directory.path, home: "/")

    #expect(resolution.path == "/")
    #expect(resolution.didFallback)
}

@MainActor
@Test func programStatusReportsAndTitlesBecomeActivitySignals() async throws {
    let session = PaneSession(workingDirectory: "/private/tmp")
    defer { session.terminate() }
    var received: [PaneSignals] = []
    session.onActivityChanged = { received.append($0) }

    session.terminalView.feed(
        text: "\u{1b}]0;Fix tests - GitHub Copilot\u{7}"
            + "\u{1b}]7501;state=blocked:app=copilot:kind=permission\u{7}")
    for _ in 0..<200 where session.activitySignals.reportedStatus == nil {
        try await Task.sleep(for: .milliseconds(10))
    }
    let reported = try #require(session.activitySignals.reportedStatus)
    #expect(reported.state == .blocked)
    #expect(reported.kind == .permission)
    #expect(reported.app == "copilot")
    #expect(session.activitySignals.terminalTitle == "Fix tests - GitHub Copilot")
    #expect(!received.isEmpty)
    #expect(received.last == session.activitySignals)
}

@MainActor
@Test func staleProgramStatusIsClearedWhenTheShellIsInFrontAgain() async throws {
    let session = PaneSession(workingDirectory: "/private/tmp")
    session.terminalView.startProcess(
        executable: "/bin/zsh", args: ["-f", "-i"],
        environment: ["PATH=/usr/bin:/bin", "HOME=/tmp", "TERM=xterm-256color"],
        currentDirectory: "/private/tmp")
    defer { session.terminate() }
    try #require(session.terminalView.process?.running == true)
    session.beginObservingProcessTitle()
    for _ in 0..<300 where session.activitySignals.foregroundExecutable != "zsh" {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(session.activitySignals.foregroundExecutable == "zsh")
    #expect(session.activitySignals.foregroundPID != nil)

    session.terminalView.feed(text: "\u{1b}]7501;state=working:app=copilot\u{7}")
    for _ in 0..<200 where session.terminalView.programStatusRecords.isEmpty {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(!session.terminalView.programStatusRecords.isEmpty)

    session.terminalInputSubmitted()
    for _ in 0..<300 where !session.terminalView.programStatusRecords.isEmpty {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(session.terminalView.programStatusRecords.isEmpty)
    #expect(session.activitySignals.reportedStatus == nil)
}

@MainActor
@Test func exitedProcessIsReportedInActivitySignals() async throws {
    let session = PaneSession(
        workingDirectory: "/private/tmp", launch: .commandFile("/usr/bin/true"))
    defer { session.terminate() }
    session.start()
    for _ in 0..<300 where !session.activitySignals.hasExited {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(session.activitySignals.hasExited)
    #expect(session.activitySignals.foregroundPID == nil)
}

@Test func processArgumentsAreReadFromARunningProcessAndParsedDefensively() throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sleep")
    process.arguments = ["30"]
    try process.run()
    defer {
        process.terminate()
        process.waitUntilExit()
    }
    let arguments = try #require(ProcessArguments.read(pid: process.processIdentifier))
    #expect(arguments.count == 2)
    #expect(arguments.first?.hasSuffix("sleep") == true)
    #expect(arguments.last == "30")
    #expect(ProcessArguments.read(pid: Int32.max) == nil)

    var buffer: [UInt8] = []
    withUnsafeBytes(of: Int32(2)) { buffer += $0 }
    buffer += Array("/bin/x".utf8) + [0, 0, 0] + Array("x".utf8) + [0] + Array("--plan".utf8) + [0]
    #expect(ProcessArguments.parse(buffer) == ["x", "--plan"])
    #expect(ProcessArguments.parse([1, 0]) == nil)
    var truncated: [UInt8] = []
    withUnsafeBytes(of: Int32(5)) { truncated += $0 }
    truncated += Array("/bin/x".utf8) + [0, 0] + Array("only".utf8)
    #expect(ProcessArguments.parse(truncated) == ["only"])
}
