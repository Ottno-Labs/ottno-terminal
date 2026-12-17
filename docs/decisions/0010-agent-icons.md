# 0010: Agent icons

Date: 2026-12-06

Status: implemented for Copilot CLI, Claude Code, Codex, Antigravity CLI, Kiro CLI, OpenCode, Grok
Build, and Muse Code ([decision 0012](0012-opencode.md) added OpenCode's,
[decision 0013](0013-grok-build.md) Grok Build's, and [decision 0014](0014-muse-code.md) Muse
Code's). The icons are checked by tests and
reference renders; "Still to check by hand" lists the rest.

## Decision

Wherever a pane names its agent, the agent's own icon leads: the agent chip in the pane header
and the agent badge on navigator cards. The shared mode level's symbol follows once the mode is
known, then the words, as in **Copilot · Autopilot**. The narrowest header form shows only the
two glyphs, and the tightest Compact card form shows the icon, the mode's symbol, and the
agent's name. The tooltip and VoiceOver label are unchanged ("Agent: Copilot plan mode"); the
icons are decorative inside a chip that is already labeled, so VoiceOver skips them.

## Source

Every icon comes from [Lobe Icons](https://github.com/lobehub/lobe-icons), MIT, pinned at
commit `5034719d101444e1e5931831bdc1a858c9111f8a` (folder `packages/static-svg/icons/`). One set
gives every agent the same 24 x 24 monochrome style, single path, and even-odd fill. Each vendor's
own mark would differ in size, weight, and color. GitHub's Octicons Copilot mark is also MIT, but
using it beside Lobe Icons for the others would mix styles.
[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md) lists the files, the license, and the
trademarks.

## Which mark

Each icon names the CLI product that runs in the pane, not its company:

- Claude Code uses the Claude Code mascot (`claudecode.svg`), not the general Claude spark.
- Codex uses the Codex mark (`codex.svg`), not the OpenAI logo.
- Copilot CLI uses the GitHub Copilot mark (`githubcopilot.svg`).
- Antigravity CLI and Kiro CLI use their product marks (`antigravity.svg`, `kiro.svg`).
- OpenCode uses its frame logo (`opencode.svg`), not its wordmark (`opencode-text.svg`).
- Grok Build uses the Grok mark (`grok.svg`).
- Muse Code uses the Muse mark (`muse.svg`, titled "Muse (Meta)" upstream), not Meta's logo.

## Monochrome template images

The icons are template images in the label color rather than brand colors. Brand colors would
need their own contrast check against every light, dark, and imported profile background.
Template images follow the appearance like SF Symbols do, so the
icon, the mode's symbol, and the words read as one unit. The header icon is 12 x 12 points,
slightly larger than the 9-point mode symbol, so the artwork's detail stays visible.

## Path data embedded in Swift

The path data is stored in `Sources/OttnoTerminal/AgentIcons.swift` and turned into an image
with `NSImage(data:)` from a minimal SVG document. It is not a SwiftPM resource: for an
executable target, the generated `Bundle.module` expects its resource bundle beside the app
bundle's root, which `scripts/build-app.sh` does not populate, and codesign rejects files there.
Embedding also keeps the icons in the same file as the exhaustive `switch` over `AgentKind`, so a
new agent cannot build without one. Each image is made once per agent and cached. If one could
not be drawn, the chip would show the `sparkles` symbol instead of an empty slot.

The data stays inside the OttnoTerminal target. `PaneNavigator`, where `AgentKind` lives, stays
free of AppKit.

## AppKit and compact arc flags

SVG allows an arc command's large-arc and sweep flags to run into the next number, as in
`a6.105 6.105 0 013.046-.415`. AppKit's SVG parser (CoreSVG) reads `013.046` as one number, logs
"A/a command was given the wrong number of floats", and draws the wrong shape. The upstream Codex
icon then loses part of its outline and distorts its `>_` cutout. Copilot and Kiro use the same
compact form. In the embedded data every arc's flags are written as separate numbers
(`0 0 1 3.046-.415`), and nothing else changed. The data is split into pieces at command or
parameter boundaries to fit the line length; the spaces that join them do not change the path.

The upstream files also set `width` and `height` to `1em`, which makes `NSImage` report a size
of 1 x 1. The embedded SVG document sets 24 x 24.

## The level symbol stays

The agent's icon does not replace the mode level's symbol. The symbol is the shared cue for how
much the agent may do, the same for every agent, and the one that marks Unrestricted
(`exclamationmark.shield.fill`). Until the mode is known, the chip shows only the agent's icon.

## What was verified

- `AgentIconTests` checks that every agent has its own artwork rather than the fallback, that
  each image is a valid 24 x 24 template image named for the agent, and that the drawings
  differ. It draws each icon at 48 x 48 pixels and checks its coverage and points that the
  upstream shape fills or leaves empty: the eyes and goggles, the `>_` cutout, the eye slots, and
  the area under the arch. With the arc flags left compact, the Codex points fail.
- The pane header tests check that the chip shows the agent's icon and then the mode's symbol,
  that the narrowest chip fits both glyphs and equals its compact width, and that narrow headers
  give way in the same order as before.
- Each icon drawn by AppKit at 96 pixels was compared with a reference render of the unmodified
  upstream path. Headless Chrome could not run in the environment used for this change, so the
  reference came from a separate parser that follows the SVG 1.1 path grammar, including
  compact flags and the arc conversion in its implementation notes, drawn with Core Graphics.
  No pixel differed by more than half its range for any icon; the as-fetched Codex file
  differed in 1,990 of 9,216 pixels. CoreSVG logged no warnings for the embedded data with
  `CORESVG_VERBOSE=1`.
- Header chips in light and dark appearance, and a copy of the card badge in SwiftUI, were drawn
  to images and viewed: the icons took the label color in both.

## Still to check by hand

- The icons' size and sharpness at 12 points on a Retina display, next to the mode symbol and
  the words.
- Legibility with Increase Contrast, and with light and dark imported profiles.
- The tightest Compact card form at the default sidebar width.

The [QA checklist](../qa.md) covers these.
