# 0011 — Open-source release

Date: 2026-12-06

Status: accepted. Supersedes the "Product license" and "Distribution" parts of
[0001](0001-product-defaults.md).

## Decision

Ottno Terminal is published as source code in a new public repository,
`Ottno-Labs/ottno-terminal`. It starts from one reviewed commit; earlier history, branches, pull requests, and issues are not published.

- **License:** Apache License 2.0, "Copyright 2026 OttnoAI Inc." (`LICENSE`, `NOTICE`). The app
  bundle carries `LICENSE`, `NOTICE`, `TRADEMARKS.md`, `THIRD_PARTY_NOTICES.md`, and every file
  in `ThirdPartyLicenses/`, and its Info.plist has an `NSHumanReadableCopyright`.
  `scripts/check-notices.sh` checks both in CI.
- **Third-party notices:** SwiftTerm compiles two files adapted from Ghostty on macOS, so
  Ghostty's MIT notice is listed and bundled. `lobe-icons-MIT.txt` matches upstream at commit
  `5034719`.
- **Ottno marks:** kept. [TRADEMARKS.md](../../TRADEMARKS.md) lets forks use the Ottno name, logo,
  and icon as long as they don't imply OttnoAI endorses them. Only `Resources/Brand/ottno.svg` is
  kept; the two unused logo files were removed.
- **Agent icons:** kept, with a trademark notice in the README, `TRADEMARKS.md`, and the About
  window. Replacing them is out of scope.
- **Bundle identifier:** `ai.ottno.terminal` stays. Forks set `OTTNO_BUNDLE_ID`.
- **Distribution:** source only. Binary releases, Developer ID signing, notarization, and a
  Homebrew cask are not planned.
- **Privacy:** the app makes no network connections of its own, and CI enforces this with
  `scripts/check-no-network.sh`.
- **Contributions:** commits are signed off under the Developer Certificate of Origin, checked
  in CI.

## Trademark owners and guidelines

Checked on 2026-12-06:

| Mark | Owner | What the owner's guidelines say |
|---|---|---|
| GitHub Copilot | GitHub, Inc. | Don't use the marks in a way that misleads about affiliation. |
| Claude, Claude Code | Anthropic, PBC | Plain-text references are fine. Other use of the names or logos needs written permission. |
| Codex | OpenAI | Use the logo only for OpenAI services, unmodified and credited, without implying endorsement. |
| Antigravity | Google LLC | Name Google LLC as the owner wherever the mark is used. |
| Kiro | Amazon.com, Inc. or its affiliates | Fair use is plain text only. Logo use needs a license from AWS. |
| OpenCode | Anomaly | Don't suggest endorsement or sponsorship, and don't recolor the logo. Added on 2026-12-08 ([decision 0012](0012-opencode.md)). |

The notice names each owner and says Ottno Terminal is not affiliated with, sponsored by, or
endorsed by them. Anthropic and AWS ask for permission before their logos are used, and the
Lobe Icons artwork redraws the marks, so some trademark risk remains. If an owner objects, the
icon can fall back to the agent's name; the chip and card already show it.

## Alternatives considered

- **Make the existing repository public.** Rejected: it would publish the full history, pull
  requests, issues, and CI logs.
- **Transfer or fork it.** Rejected for the same reason.
- **MIT license.** Apache-2.0 was chosen for its explicit patent grant and trademark clause.
