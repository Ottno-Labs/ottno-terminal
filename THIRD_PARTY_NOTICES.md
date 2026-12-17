# Third-party notices

The resolved SwiftPM graph includes the following packages:

| Package | Version | License and attribution |
|---|---:|---|
| SwiftTerm | `fc9c33a9e9fb3a9eb3db57b3fada7b959fc332f9` | MIT; see `ThirdPartyLicenses/SwiftTerm-MIT.txt`. |
| swift-argument-parser | 1.8.2 | Apache-2.0 with runtime library exception; see `ThirdPartyLicenses/swift-argument-parser-Apache-2.0.txt`. |
| swift-png | 4.5.2 | Apache-2.0; see `ThirdPartyLicenses/swift-png-Apache-2.0.txt` and `ThirdPartyLicenses/swift-png-NOTICE.txt`. |
| h | 1.0.1 | Apache-2.0; see `ThirdPartyLicenses/h-Apache-2.0.txt` and `ThirdPartyLicenses/h-NOTICE.txt`. |

Upstream projects:

- <https://github.com/migueldeicaza/SwiftTerm>
- <https://github.com/apple/swift-argument-parser>
- <https://github.com/tayloraswift/swift-png>
- <https://github.com/rarestype/h>

The corresponding license texts and attribution notices are included in the repository and copied
into the app bundle by `scripts/build-app.sh`. `scripts/check-notices.sh` fails CI if this table
doesn't match `Package.resolved` or the app bundle is missing a license file. Re-audit the
licenses themselves whenever the resolved graph changes.

## Code adapted from Ghostty

SwiftTerm compiles two files on macOS that are adapted from Ghostty's untrusted URL policy and
alert, at commit `77537c8065f3055d214144caab7d137543a6e133`:
`Sources/SwiftTerm/Mac/TerminalLinkOpening.swift` and
`Sources/SwiftTerm/Mac/UntrustedTerminalLink.swift`. License: MIT, Copyright (c) 2024 Mitchell
Hashimoto, Ghostty contributors; see `ThirdPartyLicenses/ghostty-MIT.txt`. Upstream:
<https://github.com/ghostty-org/ghostty>.

## Bundled artwork

The pane header and navigator card show each agent's icon. The icons come from
[Lobe Icons](https://github.com/lobehub/lobe-icons), folder `packages/static-svg/icons/`, at
commit `5034719d101444e1e5931831bdc1a858c9111f8a`. License: MIT; see
`ThirdPartyLicenses/lobe-icons-MIT.txt`.

| Agent | Upstream file |
|---|---|
| Copilot CLI | `githubcopilot.svg` |
| Claude Code | `claudecode.svg` |
| Codex | `codex.svg` |
| Antigravity CLI | `antigravity.svg` |
| Kiro CLI | `kiro.svg` |
| OpenCode | `opencode.svg` |
| Grok Build | `grok.svg` |
| Muse Code | `muse.svg` |

Each icon's path data is embedded in `Sources/OttnoTerminal/AgentIcons.swift`. The only change
is that each arc command's two flags are written as separate numbers, because AppKit misreads
the compact form; no other number changed.

GitHub Copilot is a trademark of GitHub, Inc. Claude and Claude Code are trademarks of Anthropic,
PBC. Codex is a trademark of OpenAI. Antigravity is a trademark of Google LLC. Kiro is a trademark
of Amazon.com, Inc. or its affiliates. OpenCode is a trademark of Anomaly. Grok is a trademark of
SpaceXSI. Muse Code is a trademark of Meta Platforms, Inc. The icons only identify which agent runs
in a pane. Ottno Terminal and OttnoAI are not affiliated with, sponsored by, or endorsed by these
companies. See [TRADEMARKS.md](TRADEMARKS.md).

### Font Awesome Free interface icons

Settings categories, audio controls, and sidebar quick-action controls use monochrome vector path
data from [Font Awesome Free](https://fontawesome.com) (`@fortawesome/free-solid-svg-icons`
version `6.7.2`, <https://github.com/FortAwesome/Font-Awesome>), Copyright 2024 Fonticons, Inc.
Icons are licensed under Creative Commons Attribution 4.0 International (CC BY 4.0); see
`ThirdPartyLicenses/fontawesome-free-LICENSE.txt`.

Embedded icons in `Sources/OttnoTerminal/UIIcons.swift`: `fa-sliders`, `fa-palette`,
`fa-keyboard`, `fa-bell`, `fa-bell-slash`, `fa-universal-access`, `fa-table-columns`,
`fa-terminal`, `fa-i-cursor`, `fa-shield-halved`, `fa-volume-high`, `fa-volume-xmark`, `fa-play`,
`fa-stop`, `fa-bolt`, `fa-circle-check`, `fa-wave-square`, `fa-folder-open`, `fa-plus`, and
`fa-gear`. Each icon's SVG path is centered in a square viewBox with space-separated arc
parameters for AppKit's SVG parser.
