import AppKit
import Testing

@testable import OttnoTerminal

@Test func aboutCreditsIncludeCopyrightLicenseAndTrademarkNotice() {
    let credits = AboutCredits.credits(bundleCopyright: nil).string
    #expect(credits.contains("Copyright 2026 OttnoAI Inc."))
    #expect(credits.contains("Apache License 2.0"))
    #expect(credits.contains("Claude and Claude Code are trademarks of Anthropic, PBC."))
    #expect(credits.contains("Kiro is a trademark of Amazon.com, Inc. or its affiliates."))
    #expect(credits.contains("OpenCode is a trademark of Anomaly."))
    #expect(credits.contains("Grok is a trademark of SpaceXSI."))
    #expect(credits.contains("Muse Code is a trademark of Meta Platforms, Inc."))
    #expect(credits.contains("not affiliated with, sponsored by, or endorsed by these companies"))
    #expect(credits.contains("THIRD_PARTY_NOTICES.md"))
}

@Test func aboutCreditsLeaveTheBundleCopyrightToThePanel() {
    let credits = AboutCredits.credits(bundleCopyright: AboutCredits.copyright).string
    #expect(!credits.contains("Copyright 2026"))
    #expect(credits.contains("not affiliated with, sponsored by, or endorsed by these companies"))
    #expect(AboutCredits.copyright.contains("Apache License 2.0"))
}

@MainActor
@Test func appMenuOpensTheAboutPanel() throws {
    let application = NSApplication.shared
    let previousMenu = application.mainMenu
    defer { application.mainMenu = previousMenu }
    let delegate = AppDelegate.forTesting()
    delegate.makeMainMenu()
    let appMenu = try #require(application.mainMenu?.items.first?.submenu)
    let about = try #require(appMenu.items.first)
    #expect(about.title == "About Ottno Terminal")
    #expect(about.action == NSSelectorFromString("showAbout:"))
    #expect(about.target === delegate)
    #expect(AboutCredits.panelOptions()[.credits] is NSAttributedString)
}
