# Product specification

## Purpose

Ottno Terminal is a standalone native macOS terminal. Its core behavior is that ⌘T adds a shell
pane to a balanced grid in one window, keeping existing pane positions stable unless the grid
must gain or lose a row.

## Product decisions

- Native AppKit application using Swift 6 and SwiftPM; macOS 26 or later.
- SwiftTerm is the terminal emulator and PTY dependency, pinned to the upstream revision documented
  in [decision 0005](decisions/0005-pty-descriptor-isolation.md).
- v1 targets Apple Silicon (`arm64`); Intel support is a non-goal.
- The app icon pairs the white Ottno mark (`Resources/Brand/ottno.svg`) with a baseline cursor
  on a near-black rounded tile, preserving the mark's proportions.
- `.command` and `ssh://` are supported capabilities but are not claimed as the user's defaults.
- Panes keep permanent numbers; the lowest free number is reused after closing a pane.
- The window title follows the focused pane. The subtitle shows the pane count only when there
  are multiple panes. Single-pane windows have no pane header; native window tabs are disabled.
- The default layout is balanced rows with stable placement and a 0.08 row-count hysteresis.
- Terminal sessions start fresh on relaunch; shell processes are never resumed.
- VoiceOver-specific terminal work is not currently prioritized; existing limitations are
  documented below.
- No telemetry. The app starts an SSH connection only after confirming a user-requested SSH URL;
  shell commands and other applications can make their own network connections.
- The source is public under the Apache License 2.0 and distributed as source only; see
  [decision 0011](decisions/0011-open-source-release.md).

## Core behavior

- ⌘T creates a shell in the focused pane's working directory; ⌘N creates a window.
- ⌘W closes the focused pane, with confirmation when a non-shell process is active.
- ⌘⇧W closes the window; ⌘⇧T reopens the most recently closed pane in that window.
- Rows differ in pane count by at most one. A new pane goes to the shortest row (bottommost on a
  tie); only a row-count change relocates existing panes.
- Closing a pane closes its gap and balances the rows. Reopening restores the prior layout if it
  has not changed; otherwise the pane is added using the normal add rule.
- Resizing reevaluates row count with hysteresis and applies terminal dimensions after resize settles.
- Minimum-size overflow opens a pane in a new window.
- Interactive window resizing checks the actual reflowed pane minimums; some programmatic sizing
  and font changes can still produce undersized panes.
- Keyboard and pointer access are baseline requirements. The grid also exposes accessibility
  roles and labels.
- Each window has a left navigator beside the grid. Every pane has a card with its name, intent,
  the agent running in it and that agent's mode, agent state (working, needs you, done, error,
  ready), folder, git branch, and time in that state. An agent pane's header also shows the
  agent's icon, name, and mode beside the state; a narrow header drops words before it hides
  either.
  Panes that need an answer are listed first, then finished work to review.
  The Dock badge counts panes that need you across all windows. ⌃⌘S shows or hides the navigator
  and ⇧⌘U jumps to the next pane that needs you.
- Copilot CLI, Claude Code, Codex, Antigravity CLI, Kiro CLI, OpenCode, Grok Build, and Muse
  Code are recognized through one adapter contract and share those states and five mode levels: Ask
  first, Plan, Auto-edit, Autonomous, and Unrestricted. Agent state comes from the agent's own
  terminal status report, then its window title, then its session files, then the foreground
  process. [Agent support](agents.md) lists what each agent shows; see decisions
  [0007](decisions/0007-pane-navigator.md), [0008](decisions/0008-agent-adapters.md),
  [0009](decisions/0009-agent-session-readers.md), [0010](decisions/0010-agent-icons.md),
  [0012](decisions/0012-opencode.md), [0013](decisions/0013-grok-build.md), and
  [0014](decisions/0014-muse-code.md).
- Operators can name a pane and write an intent note. Both are saved with the layout. Prompts
  and other terminal-supplied text are shown only in the navigator and are never saved,
  logged, or sent in notifications. Session files are read for Copilot CLI, Claude Code, Codex,
  Antigravity CLI, Kiro CLI, Grok Build, and Muse Code, only for the session a pane's own process
  owns, and
  OpenCode's permission setting is read from its settings file. All of that can be turned off in
  Settings.
- A read-only accessibility text area exposes the visible terminal and selected text, including
  potentially sensitive content, independently of the announcement setting. Selection ranges
  and accessibility-driven selection are not supported.
- Opt-in focused-pane output announcements share sampled, potentially sensitive terminal text
  with accessibility clients; changes may be omitted or repeated.

## Security and privacy

Use the user's login shell and validate working directories before spawning. Deny terminal
clipboard reads; make clipboard writes opt-in, confirm multiline paste, safely handle terminal
links and SSH URLs, and do not send title-report responses. The app does not initiate a network
connection without a user-confirmed SSH request. Shell commands and other applications can use
the network independently, and dependency resolution may require network access. Telemetry and
distribution credentials are not part of development by default.

## Deferred decisions

The bundle identifier, v1 architecture, icon mark, default-handler stance, VoiceOver scope, and
product-license posture are recorded in `docs/decisions/0001-product-defaults.md`; the license
and open-source release are in `docs/decisions/0011-open-source-release.md`. Final layout
metrics remain provisional pending `layout-lab` evidence.
