# Quality assurance

This is a checklist for native testing, not a record that every check has passed. For each test, record the commit, build type, macOS version, hardware, display scale, date,
results, and any issue links.
Use synthetic terminal output and a disposable test account or session. Do not record private
paths, clipboard contents, commands, credentials, or customer data in findings.

## Automated baseline

From the intended checkout, run:

```sh
swift build
swift test
swift format lint --recursive --strict Sources Tests Package.swift scripts/make-app-icon.swift
scripts/build-app.sh
```

The last command builds and verifies a debug, ad-hoc-signed bundle at
`.build/OttnoTerminal.app`. It is not notarized; see the [build guide](building.md)
for Gatekeeper and sharing limitations. CI runs these checks on hosted macOS; a local pass does not replace
checks on the PR's current head.

## Native interaction

- Open the development app and verify a login shell, typing, copy, paste, and Select All.
  Exercise multiline-paste cancellation and confirmation with synthetic clipboard text.
- Choose Ottno Terminal > About Ottno Terminal. The panel should show the trademark notice and
  where the license files are, with "Copyright 2026 OttnoAI Inc. Licensed under the Apache
  License 2.0." shown once, legibly in light and dark appearance.
- Drag local files and folders with spaces, quotes, and shell metacharacters onto an unfocused
  pane; confirm it becomes focused, the paths are pasted without executing a command, and
  multiple items preserve their order. Check that invalid or remote file URLs are not accepted.
- With shell-reported titles disabled, run a foreground command and change folders; check the
  pane and window title fallback. Check that an explicit terminal title takes precedence and an
  empty title returns to the fallback.
- Create, focus, swap, zoom, close, and reopen panes using the documented keyboard commands and
  pointer interactions. Check pane numbers, focus, divider resizing, and balancing. Test adding
  panes when the window is too small. Drag an existing window toward its minimum with balanced
  and manually weighted panes, including a reflow and a zoomed pane. Separately check reopening,
  font changes, and system-managed or programmatic sizing, which can still leave panes undersized.
- Check closing a pane, window, and app with and without a foreground or background job; confirm
  that cancelling preserves the session. Reopen a closed pane and verify it starts a fresh shell.
- Quit and relaunch with several windows and panes; verify one fresh pane opens and no previous
  output, process, or connection is resumed.
- Exercise all Settings sections, sound-cue previews, Option-as-Meta modes, cursor styles,
  scrollback presets, `⌘F` find in scrollback, the font panel, system light and dark appearances,
  Reduce Transparency, and a synthetic profile import. Check that Default Profile in Appearance
  Settings affects new windows without changing existing ones.
- In an isolated test session with explicit permission for system changes, check Secure Keyboard
  Entry while focus and app activation change. Separately test notification permission, opt-in,
  background completion, and disabling; detection is best effort, not a guarantee for every job.
- Check Finder and Dock integration and cancel `.command` and `ssh://` requests before execution.
  Do not change default handlers. Use an approved isolated target if testing a real SSH connection.

## Navigator

Use a disposable folder and a real session of each agent (Copilot CLI, Claude Code, Codex,
Antigravity CLI, Kiro CLI, OpenCode, Grok Build, and Muse Code) in each state; do not record
prompts or private paths in findings.

- Open several panes. In some run `copilot`, `copilot --plan`, and `copilot --autopilot`; leave
  others as plain shells. Check each card's agent and mode, state, intent, folder, branch, and
  elapsed time in both Compact and Detailed card detail. Each agent pane's header should name the
  agent and its mode in the agent's own words (for example **Copilot · Plan** and
  **Copilot · Autopilot**) beside the state chip, with the shared level in the tooltip; plain
  shells, other commands, and exited panes show neither chip.
- Check each agent's icon in the pane header and on its card in both Compact and Detailed card
  detail: it should lead the chip and badge, followed by the mode's symbol once the mode is
  known. Check it in light and dark mode, with Increase Contrast, and with a light and a dark
  imported profile. The icon should stay legible and take the text color, never a brand color.
- In Compact card detail at the default sidebar width, give an agent a long first prompt or
  intent note. The card should show the agent's icon, mode symbol, and name with most of the
  intent; widen the sidebar and the mode's words should return once about 20 characters of the
  intent still fit beside them.
- Narrow an agent tile slowly. The header should first drop the agent chip's words, leaving its
  icon and mode symbol, then the state chip's words, then hide the agent chip, then the state
  chip, and the title should stay readable. Check this in light and dark mode and with Increase
  Contrast.
- Click a different tile, switch with ⌘1–⌘9, then choose a sidebar card. Exactly one tile should
  have the thick focus outline and its matching card should say **Active**. Arrowing through
  the sidebar without activating a card should move the keyboard outline, not the badge.
  Check narrow tiles in light and dark mode.
- Make an agent ask for permission and ask a question. Check it moves to **Needs you**, the pane
  header chip and ring match, the Dock badge counts it, and answering it clears all three.
- Let an agent finish while another pane has focus. Check **Ready to review**, then focus the pane
  and confirm it clears only while the window is active.
- Repeat the three checks above with `claude`, `codex`, `agy`, `kiro-cli`, `opencode`, `grok`, and
  `muse`, using the mode flags in [agent support](agents.md). Each pane header and card names its
  agent and shows the agent's own mode name, or the shared level for Codex's approval and sandbox
  pairs and Claude Code's Bypass Permissions, with both in the tooltip. A Kiro CLI card stays at
  **Ready** until its workspace is trusted and a signed-in session starts.
- Start `opencode` and type a prompt. The card should say **Working**, take the session's title
  as its name once OpenCode titles the window `OC | …`, and say **Done** when the turn ends,
  since OpenCode reports only Ready. Make it ask a question and run two sessions in tabs, and
  note what the card shows. Start `opencode --auto`, and separately set the permission setting
  to auto accept in OpenCode's settings: the header and card should show **OpenCode · Auto
  Accept**, the second within about 30 seconds. Note whether the brief permission request that
  Auto Accept answers makes the card, the ring, or the Dock badge flicker.
- Start `grok` in a folder it does not trust yet. The card should say **Needs permission** until
  the folder is trusted, then **Ready**. Type a prompt: the card should say **Working**, show the
  prompt as its intent, and say **Done** when the turn ends. Check the end of a turn both in the
  focused pane and while another pane or app has focus: each time the card should say **Done**
  and the Work done sound should play. Stop a turn with Ctrl+C and run a `!` shell command: each
  should end at **Ready** without the Work done sound. Start `grok --permission-mode plan`
  and `grok --yolo`: the header and card should show **Grok · Plan** and
  **Grok · Always-approve**; plain `grok` shows only **Grok**. Under
  `grok --permission-mode default`, ask for a file edit and a subagent, and check each request
  shows as **Needs permission**. Run two `grok` panes and check that no card shows another pane's
  prompt.
- With session files on, start `muse` in a folder it does not trust yet: the card should say
  **Ready** while Muse asks about the folder. Type a prompt: the card should say **Working**,
  show the prompt as its intent, and say **Done** when the turn ends, in the focused pane and
  while another pane or app has focus, with the Work done sound each time. Stop a turn with Esc:
  it should end at **Ready** without the sound. Start `muse --permission-profile :read-only`,
  `muse --permission-profile :ask-me`, and `muse --yolo`: the header and card should show
  **Muse · Read only**, **Muse · Ask me**, and **Muse · YOLO**; plain `muse` should show
  **Muse · Auto-review** once its session log is read. Change the profile in `/permissions`: the
  header and card should follow within about 20 seconds. Run `/rename` and check the card takes
  the name. Under `:ask-me`, ask for a change outside the workspace and check the request shows
  as **Needs permission**; ask Muse to ask you a question and check **Has a question**. Run two
  `muse` panes and check that no card shows another pane's prompt, mode, or name.
- With session files on, start each of `claude`, `codex`, `agy`, and `kiro-cli` in its own pane
  and type a first prompt. Within about 20 seconds each card's intent should show that prompt,
  and it should stay after later prompts. For Codex, Antigravity CLI, and Kiro CLI also note
  whether the intent appears at all, since their readers tie a pane to a session through the
  files the agent holds open or its session lease, which was not checked live
  ([decision 0009](decisions/0009-agent-session-readers.md)). Run two `kiro-cli` panes, and a
  pane where one Kiro CLI process hosts several sessions, and check that no card shows another
  pane's prompt.
- With session files on, start `claude --permission-mode auto`, wait more than a minute, then
  type a first prompt. The intent should still appear. Switch to Plan with Shift+Tab and let a
  turn finish: the header and card should change to Plan, ahead of the launch flag. Note how
  soon the change shows, whether it shows before a turn ends, and what a `/clear` or `/resume`
  does to the intent. Then ask for a long turn that reads many large files: the header should
  keep showing Plan until the turn ends.
- Start `codex -a never -s workspace-write`, then switch to Plan with Shift+Tab or `/plan`: the
  header and card should change to Plan, ahead of the launch flag, even before the next turn.
  Switch back and check the mode returns to the launch-flag mode. Note the mode shown for
  `codex --approve-for-me` and after `/permissions`.
- Start `kiro-cli chat -a`, then switch to the plan agent: the header and card should change to
  Plan, and back to Trust all tools when the session returns to its default agent. Start a
  `--mode spec` session and note the mode shown. While a Kiro CLI or Codex turn runs, the card
  should say **Working** even if the agent sends no OSC 7501 report.
- Use ⌃⌘S, ⇧⌘U, the Panes Needing You submenu across two windows, ↑/↓/Return in the list,
  double-click rename, Edit Intent, Clear Name and Intent, Copy Path, and Close Pane.
- Quit and relaunch; names, notes, sidebar visibility, and width persist and shells start fresh.
- In Settings, check Navigator card detail and the session-file switch; with it off, cards still
  show terminal-reported state but no agent's prompt or session mode.
- Check the sidebar material and title-bar clearance beside the traffic lights, light and dark,
  Reduce Transparency, Increase Contrast, and Reduce Motion. Resize the divider and the window with
  many panes and confirm the tiles reflow as they do with the navigator hidden.
- With VoiceOver (separately authorized), check each card reads as one sentence and its actions,
  and that each agent pane and its header chips read the agent, its mode, and the state.
  Offscreen tests do not replace this.

## Accessibility

Use keyboard-only navigation and, if testing VoiceOver, a separately authorized session. Inspect
the live accessibility tree and verify reading order, pane labels, close buttons, splitters, focus,
announcements, dialogs, Settings, light/dark contrast, and Reduce Transparency. Report the exact
behavior and failures rather than treating offscreen tests as a VoiceOver pass.

With focused-output announcements disabled and enabled, generate synthetic output in focused
and unfocused panes, including app-generated exit and unavailable-folder notices. Change panes
and windows, and deactivate and reactivate the app. Verify that only output from the focused
terminal is announced, existing content is not replayed on focus, and pending batched requests
are discarded on focus loss. macOS may have already queued earlier announcements. Check rapid
output, terminal redraws, buffer switches, resizing, and the disclosed truncation behavior.

Inspect each terminal text area with announcements disabled and enabled. Test character and line
navigation, mixed-direction and wide text, soft wraps, scrolling into history, insertion point,
selection, and output changes while querying. Text and selected scrollback may be available to
accessibility clients even when announcements are disabled or the pane is unfocused. The selected
range and accessibility-driven selection are not implemented. Verify the frequency and behavior
of SwiftTerm's frame-related value and selection notifications; app-level debounce is not
implemented. VoiceOver-specific terminal work is not currently prioritized.

## Performance and safety

On the same machine and macOS version, record launch time, idle CPU, physical memory, and binary
size for Ottno Terminal and Terminal.app. Measure 1, 4, and 16 live panes, including scrollback,
zoom, sustained finite output, full-screen programs, and real window resizing. Record workload,
window size, build configuration, warmup, sample duration and count, and steady-state and peak
values. Compare against the agreed performance budgets; do not infer a pass from offscreen probes
or from a missing budget. Exploratory results and their limitations are in
[decision 0006](decisions/0006-performance-spike.md).

Use only a disposable account and synthetic data for clipboard, file, and permission checks.
Verify that terminal clipboard reads are denied, writes are disabled until confirmed for the
window, and cancellation of an external request does not execute it. Check the app process for
unexpected network activity using approved inspection tools. Shell commands and other applications
can use the network independently; a confirmed SSH request intentionally starts an SSH process.

Record failures and environmental limitations; do not infer native test results from automated
checks.
