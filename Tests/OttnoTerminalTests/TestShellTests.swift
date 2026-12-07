import AppKit
import Foundation
import Testing

@testable import OttnoTerminal
@testable import TerminalKit

@Test func testShellEnvironmentReplacesHomeAndZshStartupFolder() {
    let environment = TestShell.environment(inheriting: [
        "HOME": "/Users/someone", "ZDOTDIR": "/Users/someone/.config/zsh", "PATH": "/usr/bin:/bin",
    ])
    #expect(environment["HOME"] == TestShell.home)
    #expect(environment["ZDOTDIR"] == TestShell.home)
    #expect(environment["PATH"] == "/usr/bin:/bin")
    #expect(TestShell.defaults !== UserDefaults.standard)
}

@MainActor
@Test func testWindowsPassTheTestEnvironmentToTheirShells() {
    _ = NSApplication.shared
    let controller = TerminalWindowController.forTesting(startInitialPane: false)
    defer { controller.window?.close() }
    #expect(controller.grid.sessionEnvironment?["HOME"] == TestShell.home)
    #expect(controller.grid.sessionEnvironment?["ZDOTDIR"] == TestShell.home)
}

/// A contributor's zsh profile that prints and sleeps must not run in a test's login shell.
@MainActor
@Test func testLoginShellsSkipTheContributorsZshProfile() async throws {
    let fileManager = FileManager.default
    let noisy = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fileManager.createDirectory(at: noisy, withIntermediateDirectories: false)
    defer { try? fileManager.removeItem(at: noisy) }
    for name in [".zshenv", ".zprofile", ".zshrc"] {
        try Data("print OTTNO_NOISY_PROFILE\nsleep 1\n".utf8)
            .write(to: noisy.appendingPathComponent(name))
    }
    let session = PaneSession(
        environment: TestShell.environment(inheriting: [
            "HOME": noisy.path, "ZDOTDIR": noisy.path, "SHELL": "/bin/zsh",
            "PATH": "/usr/bin:/bin",
        ]))
    defer { session.terminate() }
    session.start()
    for _ in 0..<500 where session.terminalView.process?.running != true {
        try await Task.sleep(for: .milliseconds(10))
    }
    let process = try #require(session.terminalView.process)
    // The arithmetic keeps the expected words out of the echoed command line.
    let check = "[[ $HOME == '\(TestShell.home)' && $ZDOTDIR == $HOME ]]"
    process.send(
        data: Array("\(check) && print RESULT_$((40+2)) || print RESULT_$((40+3))\n".utf8)[...])
    var output = ""
    let deadline = ContinuousClock.now.advanced(by: .seconds(15))
    while ContinuousClock.now < deadline {
        output =
            session.terminalView.terminalContentSnapshot(region: .viewport)?.rows.map(\.text)
            .joined(separator: "\n") ?? ""
        if output.contains("RESULT_42") || output.contains("RESULT_43") {
            break
        }
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(output.contains("RESULT_42"))
    #expect(!output.contains("RESULT_43"))
    #expect(!output.contains("OTTNO_NOISY_PROFILE"))
}
