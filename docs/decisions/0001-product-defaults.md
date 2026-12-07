# 0001 — Product defaults and release gates

Date: 2026-11-22

## Settled defaults

- **Bundle identifier:** `ai.ottno.terminal` for the installed app. Keep this stable to preserve
  preferences and TCC state. Development builds use a checkout-specific identifier.
- **Architecture:** Apple Silicon (`arm64`) for v1. Intel is a non-goal; revisit universal support
  only if a team requirement emerges.
- **Icon mark:** the maintainer chose the white mark (`Resources/Brand/ottno.svg`) with a minimal
  cursor on a dark tile in place of the previous transparent stealth icon. Preserve its proportions
  and colors; do not redraw or distort it. Use a conventional `.icns` asset with the Command Line
  Tools workflow because Icon Composer requires Xcode, which is not installed here.
- **Default handlers:** register `.command` and `ssh://` capabilities without claiming either as
  the user's default. Do not change Launch Services preferences.
- **VoiceOver:** on 2026-11-23 the maintainer removed VoiceOver-specific terminal work from the current
  scope. Existing terminal accessibility limitations remain documented in the specification.
- **Product license:** superseded by [0011](0011-open-source-release.md). Until then the
  repository had no `LICENSE` and shipped only the audited third-party notices.

## Deferred until evidence or maintainer action

- **Layout metrics:** ideal/minimum cell sizes and hysteresis remain provisional until measured
  font metrics and `layout-lab` comparisons are available.
- **Distribution:** superseded by [0011](0011-open-source-release.md). On 2026-11-23 the
  Developer ID, notarization, and Homebrew-cask work was removed from scope; it remains out of
  scope.

## Rationale

These defaults keep v1 aligned with the available Apple Silicon development and CI environments,
avoid taking over file or URL defaults, and preserve the selected Ottno brand.
