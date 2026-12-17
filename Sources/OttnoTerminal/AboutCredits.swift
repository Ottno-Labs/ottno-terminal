import AppKit

/// The About window's copyright, license, trademark notice, and where the notices are.
enum AboutCredits {
    static let copyright = "Copyright 2026 OttnoAI Inc. Licensed under the Apache License 2.0."
    static let trademarks =
        "GitHub Copilot is a trademark of GitHub, Inc. Claude and Claude Code are trademarks of "
        + "Anthropic, PBC. Codex is a trademark of OpenAI. Antigravity is a trademark of Google LLC. "
        + "Kiro is a trademark of Amazon.com, Inc. or its affiliates. OpenCode is a trademark of "
        + "Anomaly. Grok is a trademark of SpaceXSI. Muse Code is a trademark of Meta Platforms, "
        + "Inc. Ottno Terminal uses these names and icons only to identify which agent runs in a "
        + "pane. Ottno Terminal and OttnoAI are not affiliated with, sponsored by, or endorsed by "
        + "these companies."
    static let notices =
        "The license, trademark policy, and third-party notices are inside the app, in "
        + "Contents/Resources: LICENSE, NOTICE, TRADEMARKS.md, THIRD_PARTY_NOTICES.md, and "
        + "ThirdPartyLicenses."

    /// The panel shows the bundle's `NSHumanReadableCopyright` on its own line, so the credits
    /// repeat the copyright only when the bundle has none, as when run with `swift run`.
    static func credits(bundleCopyright: String?) -> NSAttributedString {
        var paragraphs = [trademarks, notices]
        if bundleCopyright?.isEmpty ?? true {
            paragraphs.insert(copyright, at: 0)
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.paragraphSpacing = 6
        return NSAttributedString(
            string: paragraphs.joined(separator: "\n"),
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style,
            ])
    }

    static func panelOptions(bundle: Bundle = .main) -> [NSApplication.AboutPanelOptionKey: Any] {
        let bundleCopyright = bundle.object(forInfoDictionaryKey: "NSHumanReadableCopyright")
        return [.credits: credits(bundleCopyright: bundleCopyright as? String)]
    }
}
