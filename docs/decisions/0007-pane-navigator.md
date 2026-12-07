# 0007 — Pane navigator (left sidebar) and agent status

Date: 2026-11-23

## Decision

Each window has a collapsible left sidebar, the navigator, beside the unchanged tiling grid. It
lists every pane as a card: operator name, intent, Copilot CLI mode, agent state, folder, git
branch, and how long the pane has been in that state. Panes that need an answer are listed first.
The same state appears on the pane header and the Dock icon.

## Where the status comes from

A spike against Copilot CLI 1.0.114 showed that it already reports its own state to the terminal
with OSC 7501 program-status sequences: `idle`, `working`, `done`, and `blocked` with a `question`
or `permission` kind. SwiftTerm parses them and Copilot clears them on exit. Its terminal title is
`<prompt> - GitHub Copilot`.

Because Copilot emits the state itself, **no hook script or installer is needed**, and nothing is
written to `~/.copilot`. The planned opt-in hook installer was dropped.

Signals are layered, highest first:

1. OSC 7501 reported by the program.
2. Turn state read from the agent's session files.
3. The foreground process alone (`copilot`, launch flags, shell versus command).

Mode comes from the session file, then launch flags (`--plan`, `--autopilot`, `--mode`), then the
default in `~/.copilot/settings.json`. Every status records its source so the UI does not overstate
certainty.

## Session files

The reader opens only the session that a pane's own Copilot process owns, found through
`inuse.<pid>.lock`. It is read-only, size-bounded, and tolerant of an undocumented format. It
supplies the first prompt (the intent), mode, and turn state. It can be turned off in Settings
under Navigator, which leaves the terminal signals in place.

## Privacy

- Prompts, titles, and labels from the terminal are untrusted: control, bidirectional, and
  invisible characters are removed, whitespace is folded, and length is capped.
- Prompts are shown only in the sidebar. They are never saved, logged, or put in notifications.
- Nothing leaves the machine and there is no telemetry.

## Operator labels and persistence

The operator can rename a pane and write an intent note. They are saved with the window layout as
optional `name` and `note` fields. They are additive, so the restoration version stays at 1, older
builds ignore them, and snapshots saved before they existed still load. Labels are sanitized when
they are set and when they are restored. Shells still start fresh on relaunch.

## Window shell

The window content is a split view with the sidebar and the grid. The grid sizes itself from its
own bounds, so showing, hiding, or resizing the sidebar changes only the space it is given. The
window minimum size adds the sidebar to the grid minimum and is updated after layout settles,
never from inside the split view's resize callback. Visibility and width are remembered per
operator, and the width is saved only when the operator drags the divider.

## Build constraint

With only the Command Line Tools, SwiftUI's `@State` fails to compile: it is a macro whose plugin
ships only with Xcode. The sidebar uses `LocalState`, a small property wrapper over
`State(initialValue:)`. `@Observable`, `@Bindable`, `@FocusState`, and `@Environment` compile
normally. Replace `LocalState` with `@State` if Xcode becomes part of the toolchain.

## Not in this change

Other agent CLIs (the model is provider-agnostic), history or analytics views, and any network
or ACP integration. The live checks of the sidebar's glass material, title-bar clearance, and
keyboard handling in `docs/qa.md` still need a person on a Mac.
