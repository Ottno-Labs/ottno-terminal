# 0008 — Agent adapters for Claude Code, Codex, Antigravity CLI, and Kiro CLI

Date: 2026-12-04

Status: recognition, state, and launch-flag modes are implemented. Session files for every agent
are read as of [decision 0009](0009-agent-session-readers.md), which keeps its own list of what
still needs a live check.

## Decision

The navigator supports Copilot CLI, Claude Code, Codex, Antigravity CLI, and Kiro CLI through
one contract, `AgentAdapter`. Antigravity CLI replaces Google's earlier Gemini CLI, which is no
longer supported here. The status resolver, the navigator model, and the terminal reach agents
only through the contract. [Decision 0007](0007-pane-navigator.md) still holds: signals are
layered, nothing is written to an agent's folder, and no hook scripts are installed.

Every agent uses the same five states and the same five mode levels. Where an agent cannot
supply a detail, its card leaves the detail out. [Agent support](../agents.md) has the tables.

## State

Signals, highest first:

1. An OSC 7501 report from the program.
2. The state shown in the window title, for an agent whose adapter declares that source.
3. Turn state from the agent's session files.
4. The foreground process alone.

Claude Code, Codex, Antigravity CLI, and Kiro CLI all report over OSC 7501, as Copilot CLI
does, so recognizing them and their `app` names is all their state needed.

Kiro CLI's launcher binary embeds its V3 runtime rather than emitting OSC 7501 itself; its
bundled `tui.js` (run by `~/Library/Application Support/kiro-cli/bun`) writes OSC 7501 with
`app=kiro-cli` once a chat session is active, reporting `idle`, `working`, `done`, `error`,
and `blocked` (`kind=permission` or `kind=question`), per-member records when one process hosts several sessions, and
`state=clear` on exit except after `done` or `error` (which `TerminalKit` clears when the shell
returns to the foreground). Before a workspace is trusted or signed in, no session is active
and the card stays at Ready.

The adapter contract keeps the window-title state fallback for future agents that do not send
OSC 7501. Because a title is weaker than a report, three rules apply when an adapter uses it:

- A title is honored only while the recognized agent is the pane's foreground process. Title
  text alone never makes a pane an agent.
- A title cannot say whether the agent wants a permission or an answer. The card says
  "Needs you".
- A title has no "done". When the same agent process goes from working or waiting back to ready,
  the card shows Done until its next turn, and it is acknowledged on focus like any other Done.

## Modes

An agent's own modes map onto Ask first, Plan, Auto-edit, Autonomous, and Unrestricted. The card
shows the level; the tooltip and the accessibility sentence add the agent's name for it, as in
"Autonomous (Autopilot)". Copilot's badge wording changed with this: Interactive is now Ask
first and Autopilot is now Autonomous. [Decision 0009](0009-agent-session-readers.md#mode-wording)
later brought the agent's own short mode names back to the header and card, keeping the level's
symbol beside them.

Judgment calls:

- Claude Code's `dontAsk` never stops to ask, so it is Autonomous.
- Codex's level depends on both its approval policy and its sandbox. A mode is claimed only
  when the command line gives both, or gives a flag that settles both. One flag alone leaves the
  rest to configuration the command line does not show.
- Antigravity CLI's `--mode` accepts `plan`, `accept-edits`, and `auto`; `Default` is selected
  in `/config`, and omitting `--mode` uses saved settings or `Auto` where available, so no mode
  is claimed without a mode flag. `--dangerously-skip-permissions` selects `Always Proceed`, and
  because it applies on top of `--mode` (for example skipping tool prompts while `plan` still
  waits for plan review), passing both claims no mode.
- Kiro CLI's `chat -a`/`--trust-all-tools` lets the model run any tool without asking, so it is
  Unrestricted (`-a` requires `chat` on `kiro-cli`, while legacy `kiro-cli-chat` accepted it
  directly). `--cloud` is Autonomous, because its `--help` says its tools run without
  approval prompts with or without `--trust-all-tools`. Spec maps to Plan, but `--mode spec`
  and `--mode default` are not claimed, because `--agent` or a default agent set with
  `kiro-cli agent set-default` selects the mode instead and the command line does not show the
  latter. Spec given with `-a` or `--cloud` claims nothing, because the spec workflow still
  stops for review. `-a` given with `--trust-tools` in any form claims nothing, because the two
  disagree about which tools are trusted, and `--trust-tools` alone trusts only some tools.
  For the same reason as Spec, `-a` and `--cloud` claim nothing next to `--agent`, which may
  select Spec, or next to `-r`/`--resume`, `--resume-id`, `--resume-picker`, or the top-level
  alias `--list`, which reopen a session that may keep its saved `agentMode`. Non-chat
  subcommands (such as `crew`, which forwards trailing flags, or `mcp`) and `chat` flags that
  do not enter a chat (`--sessions`, `-l`/`--list-sessions`, `--list-models`,
  `-d`/`--delete-session`, help, or version) also claim nothing. A default agent set with
  `chat.defaultAgent` cannot be seen on the command line, so the `-a` and `--cloud` claims
  accept the risk that it selects Spec on a new session.
- When flags conflict, for example Claude Code's `--dangerously-skip-permissions` with
  `--permission-mode plan`, no mode is claimed. Which one wins was not verified.

## What was verified

On 2026-12-04, with Copilot CLI 1.0.121, Claude Code 2.1.332, Codex 0.174.0, and Antigravity CLI
1.5.24 on macOS. Each CLI was started without a prompt, first in a pseudo-terminal that answers
the OSC 7501 query as SwiftTerm does, then in the app's own pane session.

| Agent | Observed |
| :- | :- |
| Copilot CLI | Reports `state=idle:app=copilot` and titles itself "GitHub Copilot". Used as the control. |
| Claude Code | Runs as `claude`. Sends the OSC 7501 capability query at startup and `state=clear` on exit. Not signed in, so no state reports were seen. |
| Codex | Runs as `codex`. Reports `app=codex` with `idle`, and `blocked` with `kind=permission` and an `id` at its trust prompt. Titles itself with the project folder, with a spinner in front while loading. |
| Antigravity CLI | Launched via `agy`, which `exec`s the native `antigravity` binary. Sends the OSC 7501 capability query and reports `app=antigravity`. Sets no window title by default. |

Kiro CLI 3.8.2 was inspected from the Homebrew cask `kiro-cli`, its extracted runtime in
`~/Library/Application Support/kiro-cli/`, and a controlling-terminal pseudo-terminal launch
without signing in:

| Agent | Observed |
| :- | :- |
| Kiro CLI | `kiro-cli` stays the foreground process-group leader (`tcgetpgrp`) while its bundled `bun` runtime runs `tui.js` (which spawns `node` on `@kiro/agent`'s `acp-server.js` once a local V3 session starts). `tui.js` emits OSC 7501 as `app=kiro-cli` once a chat session is active; stopped at `Trust this workspace?` and not signed in, so no turn reports were seen yet. Sets no window title by default (`chat.terminalTitle` is off unless enabled). Mode and subcommand flags are verified against `kiro-cli --help` and `kiro-cli chat --help`. |

Mode flags and their values are from each CLI's `--help` and release notes. Recognition of
npm-hosted Claude Code and Codex relies on their published package names and was not exercised.

## Still to verify

These need prompts, which use account usage, and Claude Code and Kiro CLI need to be signed in:

- The `app` name, states, and reasons Claude Code reports. Its vendor documentation says it
  reports working, waiting, and done.
- The states Codex, Antigravity CLI, and Kiro CLI report during and after a live turn
  (including Kiro CLI's per-member records when one process hosts several sessions).
- Whether Codex clears its startup record once the trust prompt is answered. If it does not,
  the card would stay at "Needs permission".
- Titles while each agent works (including Antigravity CLI when `/title on` is enabled and
  Kiro CLI when `chat.terminalTitle` is enabled), and whether any of them is the prompt.
- Session file formats, and how a pane's process maps to exactly one session. Decision 0009
  records the formats observed for Claude Code, Codex, Antigravity CLI, and Kiro CLI, how each
  reader ties a pane to one session (Claude Code's pid file, the rollout file or presence lock
  that Codex or Antigravity CLI holds open, and Kiro CLI's lease `pid` and `parentPid`, one hop
  below `kiro-cli`), and what is still to verify live.
- Where each agent keeps its configured default mode or default agent, and whether a resumed
  Kiro CLI session keeps its saved mode.
- Recognition of the legacy `kiro-cli-chat` name, which was not exercised.

Codex, Antigravity CLI, and Kiro CLI now take their intent, and Codex and Kiro CLI their Plan
mode and turn state, from session files (decision 0009). A mode changed inside Antigravity CLI is
still not noticed.

## Privacy

This change read no new files. Decision 0009 adds session readers for Claude Code, Codex,
Antigravity CLI, and Kiro CLI behind the existing Settings switch. Titles and reports are
sanitized as untrusted text, as before.

## Not in this change

Hooks or installers, session readers for the new agents, a card for any other program that
reports OSC 7501, ACP integrations, and status through tmux or over SSH.
