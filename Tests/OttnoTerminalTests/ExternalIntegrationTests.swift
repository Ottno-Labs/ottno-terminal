import AppKit
import Foundation
import Testing

@testable import OttnoTerminal
@testable import TerminalKit

@Test func sshRequestsAcceptOnlySafeDestinations() throws {
    let url = try #require(URL(string: "ssh://alice@example.com:2200"))
    let request = try ExternalRequest(url: url)
    let configuration = try request.validatedLaunch()
    #expect(configuration.launch == .ssh(host: "example.com", user: "alice", port: 2200))
    #expect(configuration.workingDirectory == nil)
    let process = configuration.launch.processConfiguration(shell: "/bin/zsh")
    #expect(process.executable == "/usr/bin/ssh")
    #expect(process.arguments == ["-p", "2200", "-l", "alice", "--", "example.com"])

    let ipv6URL = try #require(URL(string: "ssh://[2001:db8::1]:22"))
    let ipv6 = try SSHDestination(url: ipv6URL)
    #expect(ipv6.host == "2001:db8::1")
    #expect(ipv6.displayName == "[2001:db8::1]:22")

    let rejected = [
        "ssh://-bad.example",
        "ssh://example.com:",
        "ssh://example.com:0",
        "ssh://example.com:65536",
        "ssh://alice:password@example.com",
        "ssh://alice%0Abob@example.com",
        "ssh://example.com/path",
        "ssh://example.com?command=id",
        "ssh://example.com#fragment",
        "ssh://[fe80::1%25en0]",
        "https://example.com",
    ]
    for value in rejected {
        let candidate = try #require(URL(string: value))
        #expect(throws: ExternalRequestError.self) {
            try ExternalRequest(url: candidate)
        }
    }
}

@MainActor
@Test func finderServiceAcceptsExactlyOneAccessibleLocalFolder() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Could not remove the Finder service test directory.")
        }
    }
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("ai.ottno.test.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }

    #expect(pasteboard.writeObjects([root as NSURL]))
    #expect(try ExternalRequest.folder(from: pasteboard) == root.standardizedFileURL.path)
    pasteboard.clearContents()
    #expect(pasteboard.writeObjects([root as NSURL, root as NSURL]))
    #expect(throws: ExternalRequestError.self) {
        try ExternalRequest.folder(from: pasteboard)
    }
    pasteboard.clearContents()
    let remote = try #require(URL(string: "file://remote.example/tmp"))
    #expect(pasteboard.writeObjects([remote as NSURL]))
    #expect(throws: ExternalRequestError.self) {
        try ExternalRequest.folder(from: pasteboard)
    }
}

@MainActor
@Test func commandFilesRunDirectlyAndAreRevalidated() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer {
        do {
            try FileManager.default.removeItem(at: root)
        } catch {
            Issue.record("Could not remove the command file test directory.")
        }
    }
    let command = root.appendingPathComponent("script;touch INJECTED.command")
    try Data("#!/bin/sh\nsleep 1\nprintf 'OTTNO_COMMAND_OK\\n'\n".utf8).write(to: command)
    #expect(throws: ExternalRequestError.self) {
        try ExternalRequest(url: command)
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    let request = try ExternalRequest(url: command)
    let configuration = try request.validatedLaunch()
    let controller = TerminalWindowController.forTesting(
        workingDirectory: configuration.workingDirectory, launch: configuration.launch)
    let window = try #require(controller.window)
    defer { window.close() }
    let pane = try #require(controller.grid.subviews.compactMap { $0 as? TerminalPaneView }.first)
    let session = pane.session
    for _ in 0..<200 where !session.terminalView.process.running {
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(session.closeRisk() == .activeProcess)
    var output = ""
    for _ in 0..<300 {
        output =
            session.terminalView.terminalContentSnapshot(region: .viewport)?.rows.map(\.text)
            .joined(separator: "\n") ?? ""
        if output.contains("Command exited with status 0") { break }
        try await Task.sleep(for: .milliseconds(10))
    }
    #expect(output.contains("OTTNO_COMMAND_OK"))
    #expect(output.contains("Command exited with status 0"))
    #expect(controller.grid.subviews.contains { $0 === pane })
    #expect(
        !FileManager.default.fileExists(
            atPath: root.appendingPathComponent("INJECTED.command").path))

    try FileManager.default.removeItem(at: command)
    #expect(throws: ExternalRequestError.self) { try request.validatedLaunch() }
}

@MainActor
@Test func externalRequestsWaitForLaunchAndIndividualConfirmation() async throws {
    let application = NSApplication.shared
    let controller = TerminalWindowController.forTesting()
    let window = try #require(controller.window)
    defer { window.close() }
    let delegate = AppDelegate.forTesting()
    delegate.windows = [controller]
    var confirmations: [(Bool) -> Void] = []
    var presented: [ExternalRequest] = []
    var launched: [ExternalRequest] = []
    delegate.externalConfirmationHandler = { request, completion in
        presented.append(request)
        confirmations.append(completion)
    }
    delegate.externalLaunchHandler = { launched.append($0) }

    let first = try #require(URL(string: "ssh://first.example"))
    let second = try #require(URL(string: "ssh://second.example"))
    delegate.application(application, open: [first, second])
    #expect(presented.isEmpty)
    delegate.prepareExternalRequests()
    #expect(presented.count == 1)
    #expect(launched.isEmpty)
    confirmations[0](false)
    for _ in 0..<100 where confirmations.count < 2 {
        try await Task.sleep(for: .milliseconds(10))
    }
    try #require(confirmations.count == 2)
    confirmations[0](true)
    #expect(launched.isEmpty)
    confirmations[1](true)
    #expect(launched == [try ExternalRequest(url: second)])

    let menu = try #require(delegate.applicationDockMenu(application))
    let newWindow = try #require(menu.item(withTitle: "New Window"))
    #expect(newWindow.target === delegate)
    #expect(newWindow.action != nil)
}
