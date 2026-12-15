# 0013: Grok Build

Date: 2026-12-13

Status: implemented. Recognition, state, the end of a turn, the launch-flag modes, and the
first prompt were checked against Grok Build 2.0.21, installed from Homebrew, under SwiftTerm's
emulator at the commit Ottno pins and with Ottno's terminal identity, and then in Ottno's own
pane session started from a login shell. The end of a turn in a focused pane was added on
2026-12-14. "Still to verify" lists the rest.

## Decision

The navigator recognizes Grok Build through the adapter contract from
[decision 0008](0008-agent-adapters.md). Its chip and card say **Grok**; the docs call the
product Grok Build. Grok Build needs two things the other agents don't, so the contract gains
two members. Their defaults leave every other agent as it was:

- **`versionedExecutables`** (default empty). The Homebrew cask links `grok`, `agent`, and
  `agent-host` to one file named for its version, `agent-host-<version>-macos-<arch>`, and the
  pane's process carries that file's name. A versioned base matches a name that is the base, a
  hyphen, and a digit, so `agent-host-2.0.21-macos-aarch64` matches and `agent-host` alone or
  `agent-host-daemon` doesn't. `agent` is too generic to claim.
- **`idleEndsTurn(after:)`** (default: only for an agent that never reports `done`). Grok Build
  reports `done` only while its pane is out of focus (see [End of a turn](#end-of-a-turn)), so
  its adapter says which `idle` reports end a turn. Without this, a turn that ended in the pane
  the operator was using showed as Ready and played no Work done sound.

The adapter reads the mode from launch flags only, as Antigravity CLI's does. A session reader
ties the pane's process to its entry in `active_sessions.json` and reads the first prompt from
the working folder's prompt history. `ProcessInspecting` gains `startTime(of:)`, read with
libproc, so a later process that reuses an ID cannot match an older entry.

## What Grok Build does

Observed on 2026-12-13 with Grok Build 2.0.21 on macOS, in a pseudo-terminal run by SwiftTerm
with `TERM_PROGRAM=OttnoTerminal`. The prompts were short and sent from disposable folders, one
with a space in its name. No prompt text, paths, or tokens were recorded.

| Signal | Observed |
| :- | :- |
| Processes | One process runs the interface; `proc_pidpath` gives `agent-host-2.0.21-macos-aarch64`, and `argv[0]` is the link that was run. It starts a `/bin/sh` child in its own session, so the child is never the pane's foreground. `agent --help` shows the same interface. |
| OSC 7501 | At startup, the capability query and an XTVERSION query; SwiftTerm answers both and reports follow with Grok's default settings. In a folder it does not trust yet, `blocked` with `kind=permission` and "Trust this folder?". Then `state=idle:app=grok`. While a turn runs, `working` with messages such as "Thinking", "Responding", "Running <tool> …", and "Waiting for subagent…". At a permission request, `blocked` with `kind=permission` and the request, such as "Allow Edit to <path>?" or "Start subagent "<task>"?". At the end of a turn, `done` with "Turn complete in <time>." while the pane is out of focus, and `idle` while it is in focus (see [End of a turn](#end-of-a-turn)). A `!` shell command ends with `idle`. `state=clear` on exit. |
| Subagents | A child record with `id=s0/<32 hex digits>`, its `title` the subagent's task: `working`, then `done` with "Finished", while the root reports `working`. The child is cleared right after the root reports `done`. The terminal reports the most urgent record, so the card follows the root unless the child waits for the operator. |
| Window title | `grok` when ready before a session has a title. While working, `<spinner> - <activity> - grok`, and `<spinner> - <activity> - <session title> - grok` once a title exists; the spinner is one braille character. Waiting for the operator adds `⚠ Action required - ` in front. Ready after a turn, `<session title> - grok`. Long items are cut to about 40 characters with `…`. |
| `active_sessions.json` | One entry per running interface: `session_id`, `pid`, `pid_start`, `cwd`, `opened_at`. `pid` is the interface's own process, `pid_start` is its start time in microseconds since 1970 (equal to libproc's), and `cwd` is the resolved working folder. The entry is removed when Grok quits. |
| Prompt history | `sessions/<percent-encoded cwd>/prompt_history.jsonl`, one line per prompt with `timestamp`, `session_id`, `prompt`, and `is_bash`. A `!` shell command has `is_bash` true. No per-session folder sits beside it; the sessions are in SQLite databases. |

In Ottno's pane session, with a login shell that ran `grok --permission-mode plan`, the pane's
foreground was `agent-host-2.0.21-macos-aarch64` and its status read **Grok · Plan**, Ready,
then Working with the first prompt found by the reader, then Done.

These come from Grok Build's own documentation, shipped with the CLI:

- A folder name longer than 255 bytes is shortened to a slug and hash, with the working folder in
  a `.cwd` file inside it. `GROK_HOME` moves the whole folder.
- `[ui.notifications] program_status` turns the reports off with `off`, or on in any terminal
  with `on`; the default `auto` reports when the terminal answers the capability query.
- Inside tmux, Grok reports only the root record, and only with passthrough on.

## End of a turn

Observed on 2026-12-14 with Grok Build 2.0.21, in Ottno's pane session and window with session
files on, from a login shell. Grok turns on focus reports (`CSI ? 1004 h`) at startup. The
window was not made key; the checks sent the focus reports a pane sends when it gains or loses
focus, and marked the window active for the navigator. The prompts were short; no prompt text,
paths, or tokens were recorded.

| Turn | Last reports |
| :- | :- |
| Ends while the pane is out of focus | `working` "Responding", then `done` "Turn complete in <time>." Focus returning afterwards leaves `done` in place. |
| Ends while the pane is in focus | `working` "Responding", then `idle` |
| Stopped with Ctrl+C | `working` "Cancelling", then `idle`, in focus or not |
| `!` shell command | `working` "Working", then "<command>…", then "Working", then `idle` |
| Trusting a new folder | `blocked` with `kind=permission`, then `idle` |

The pane the operator types in is the focused one, so before this change a Grok turn there
showed as Ready, never Done, and played no Work done sound; the Work started sound is muted in
the focused pane for every agent, so the turn made no sound at all. The other agents report
`done` whether or not they have focus.

`idleEndsTurn(after:)` for Grok reads `idle` from the same process as the end of a turn when it
follows `working`, unless the last `working` message was "Cancelling" or "Working", and keeps
Done for an `idle` that follows Done, until the next turn. An `idle` after a request or an error
stays Ready. A message Grok renames later makes a stopped turn or a `!` command read as Done,
which is the safer mistake. The Done comes while the operator is looking at the pane, so the
focused pane marks it seen at once, as it does for every agent, and the Dock badge does not count
it.

Alternatives considered:

- **Treat Grok like OpenCode (`reportsDone` false)**, so every `idle` after another state ends
  a turn. Rejected: trusting a new folder, a stopped turn, and a `!` command would each show
  Done and play the Work done sound.
- **Withhold focus reports from Grok.** Rejected: the terminal answers DECSET 1004 for every
  program, and Grok also uses focus for its own notifications.
- **Ask operators to change a Grok setting.** No `[ui.notifications]` setting is documented to
  change the report, and the fix belongs in the adapter.

## Modes

| Launch | Prompt border | Behavior seen | Claimed |
| :- | :- | :- | :- |
| `--permission-mode default` | no label | Asked before an edit and before a subagent; the subagent request says "Permission mode: Ask" | Ask, Ask first |
| `--permission-mode plan` | `plan` | | Plan |
| `--permission-mode auto` | `auto-review` | | Auto-review, Autonomous |
| `--always-approve`, `--yolo`, `--permission-mode bypassPermissions` | `always-approve` | | Always-approve, Unrestricted |
| `--permission-mode acceptEdits` | no label | Still asked before an edit | Nothing |
| `--permission-mode dontAsk` | no label | Still asked before an edit | Nothing |
| No flag | `auto-review` here | | Nothing |

- **Auto-review is Autonomous.** A safety check runs what it allows and asks about the rest, like
  Claude Code's Auto and Codex's Approve for me.
- **Always-approve is Unrestricted.** Tools run without asking; deny rules and hooks still apply,
  as Claude Code's Bypass Permissions keeps its deny rules.
- **`acceptEdits` and `dontAsk` claim nothing.** Grok's documentation applies `acceptEdits` only
  to its agent server, and the interface asked before an edit under both.
- **No flag claims nothing.** The starting mode comes from `config.toml`, managed configuration,
  an administrator's `requirements.toml`, Claude Code's settings, or Grok's servers. Not all of
  them can be read, so none is.
- `--permission-mode` values are case-sensitive; Grok rejects `Plan`, `ask`, and
  `always-approve`, and so does the adapter. `--yolo` is accepted though `--help` omits it.
- Nothing is claimed for a subcommand, help, version, `-r`/`--resume`, `-c`/`--continue`, or
  `--fork-session`, since a resumed session keeps its saved mode, nor for `--always-approve`
  beside a different `--permission-mode`, or Plan beside `--no-plan`. Words after a flag that
  takes a value, and after `-p`, `-r`, and `-w` when they take one, are not taken as
  subcommands.
- Shift+Tab cycles from the default to `plan`, `ask`, `auto-review`, and `always-approve`. That
  change, and the agent's own switch to Plan, is recorded only in the session's SQLite database,
  so the header and card keep the launch flag's mode until Grok exits. No launch flag selects
  the `ask` stop.

## Session details

The reader opens two kinds of file and nothing else in `~/.grok`:

- `active_sessions.json`, at most 256 KiB. The pane's process must match exactly one entry by
  `pid`; when both start times are known they must be equal. Of each entry only `session_id`,
  `pid`, `pid_start`, and `cwd` are read, and `cwd` is used only to find the history folder.
- `sessions/<folder>/prompt_history.jsonl`, the last 1 MiB. The folder is the one whose name
  percent-decodes to the working folder, or whose `.cwd` file (at most 4 KiB) holds it; exactly
  one must match. The first entry for the session that is not a `!` shell command and does not
  start with `/` is the first prompt.

The reader's files hold nothing after the first prompt that it reads, so `followsChanges` is
false and the history is not read again once the prompt is known. Before the first prompt, the
session is found and has no prompt; the model reads it again until one appears.

The window title's session name is not read. Grok generates it from the first prompt and
regenerates it in early turns, and after `/rename` the title shows the new name, so the title
cannot say whether the operator named the session. The title's activity is read only while the
spinner shows, up to the first separator.

Alternatives considered:

- **Read the session's SQLite database read-only** for the mode after Shift+Tab and the title.
  Rejected, as for OpenCode ([decision 0012](0012-opencode.md)): readers never open SQLite
  databases, and Grok's agent host writes them while they are read.
- **Read `[ui] permission_mode` from `config.toml`** as the configured default. Rejected: other
  layers Ottno cannot read can change the mode, so the claim could be wrong.

## Icon

The icon is Lobe Icons' `grok.svg` at the commit pinned in
[decision 0010](0010-agent-icons.md): one path with an even-odd fill. Its two arcs used the
compact flag form; their flags are written as separate numbers, as for every icon, and nothing
else changed. AppKit draws this path the same either way, so no probe point depends on the arc
fix. The probe points were checked against an independent render of the unchanged upstream path
in headless Chrome.

## Trademarks

Grok is a trademark of SpaceXSI. The notice in the README, `TRADEMARKS.md`,
`THIRD_PARTY_NOTICES.md`, and the About window names SpaceXSI.

## Still to verify

- The app's window by hand: the header chip, the card, the icon in light and dark appearance,
  the Dock badge, and the Settings switch, as the [QA checklist](../qa.md) describes.
- `blocked` with `kind=question` or `kind=auth`, and `error`, which were not seen.
- The Work done sound by ear in the app's window, in the focused pane and in another pane. The
  sound path was checked with a silent player in Ottno's pane session and window.
- A turn that ends while background commands or subagents it started still run, and one stopped
  with Esc, in focus and out of it.
- Two Grok panes at once, and one Grok process with several sessions open from its dashboard,
  where the child records name sessions.
- Grok's shared leader process (`--leader`), whose sessions no pane may own.
- Grok inside tmux, and over SSH, where the report names the agent but no local file applies.
- A working folder long enough for Grok to shorten its history folder's name.
- In two `--permission-mode plan` sessions the first text typed reached Grok with a leading `:`.
  The cause was not found; the card shows what Grok stored.

## Privacy

The reader opens `active_sessions.json` and one `prompt_history.jsonl`, and a `.cwd` file when a
folder has one, each as a regular file without following a symbolic link, with a size bound,
and only while the Settings switch is on. `auth.json`, the session databases, sockets, locks,
remote settings, process records, and `meta.json` are never opened. The first prompt, the
window title, and the reports are sanitized as untrusted text, as before.
