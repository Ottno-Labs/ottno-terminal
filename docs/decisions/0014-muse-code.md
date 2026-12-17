# 0014: Muse Code

Date: 2026-12-16

Status: implemented. Recognition, state, the launch-flag modes, the session reader's tie, first
prompt, profile, and name were checked against Muse Code 1.5.0 (`1.5.0-R11039.1`), installed
with Meta's launcher script, under SwiftTerm's emulator at the commit Ottno pins and with
Ottno's terminal identity. The reader was also run, with the system's process inspector, against
a live Muse process and against every session log on the test Mac. "Still to verify" lists the
rest.

## Decision

The navigator recognizes Muse Code through the adapter contract from
[decision 0008](0008-agent-adapters.md). Its chip and card say **Muse**; the docs call the
product Muse Code. Muse Code needs nothing the contract lacks:

- **Recognition.** The launcher, `~/.local/bin/muse`, is a Bash script that checks for updates
  and then runs `exec` on one native file beside it named for its version,
  `muse-bin-<version>`, so the pane's process carries that name. The adapter claims the
  versioned base `muse-bin` (matching `muse-bin-1.5.0-R11039.1` but not `muse-bin` alone), the
  `muse` command, and the `app=muse` reports.
- **State** comes from Muse's OSC 7501 reports. It reports `done` at the end of every turn, in
  focus or not, so the default `reportsDone` and `idleEndsTurn(after:)` apply.
- **Mode** comes from the permission profile: from `--permission-profile` or `--yolo` at launch,
  and from the session log, which records the profile in force from the start and after every
  change.
- **A session reader** ties the pane's process to the one session log it holds open, as the
  Codex reader does, and reads the first prompt, the latest profile, and a name the operator
  gave the session.

## What Muse Code does

Observed on 2026-12-16 with Muse Code 1.5.0 on macOS, in a pseudo-terminal run by SwiftTerm with
`TERM_PROGRAM=OttnoTerminal`, mostly with Muse's offline `echo` provider. Two turns used Meta's
model, from a disposable folder with short prompts; the account's usage limit then stopped
further turns. No prompt text, paths, or tokens were recorded.

| Signal | Observed |
| :- | :- |
| Processes | The pane's foreground is `muse-bin-1.5.0-R11039.1`; the launcher script `exec`s it. `MUSE_NO_AUTO_UPDATE=1` skips the launcher's update check. |
| OSC 7501 | At startup, the capability query and a primary device attributes query, and focus reports (`CSI ? 1004 h`) turned on. Then `state=idle:app=muse`, with no message. `working` while a turn or a `!` shell command runs, and `done` when either ends, whether or not the pane has focus. A turn stopped with Esc goes from `working` to `idle`. The sign-in screen reports `blocked` with `kind=auth`; a question from the agent's question tool, `blocked` with `kind=question`, and dismissing it `working` then `idle`. A turn stopped by the account's usage limit reports `error`. `state=clear` on `/quit`. The binary also carries `blocked` with `kind=permission`, which was not seen (see [Still to verify](#still-to-verify)). |
| Workspace trust | A folder Muse does not trust yet shows a trust prompt before the interface starts, with no report. `--trust-workspace` trusts it for one run without saving. |
| Window title | The working folder's name. While working, a braille spinner and a space come first. After `/rename`, the session's name replaces the folder's. The title names no activity. |
| Footer | The provider, the folder, the profile (**Read only**, **Ask me**, **Auto-review**, **YOLO** for Unrestricted, or **Launch overrides**), and the session's name once the operator gives one. |
| Session log | `~/.local/share/muse/sessions/<year>/<month>/<day>/<session>/session.jsonl`, compact JSON lines, held open by the interface for the life of the session along with `.session.lock` beside it. `XDG_DATA_HOME` moves the whole folder. |
| Registry | `runtime/muse/sessions/<session>.json` names a running session's process as `process_generation_hint: pid=<pid>`. An entry outlived its process after the process was stopped with SIGTERM, until the next Muse started. |

### Session log records

Every record carries a `stream` with the session's ID, a `payload_type`, and a `payload`:

- **Profile.** `runtime.session.permission_profile_committed`, written inside a
  `session_permission_transaction` frame whose `children` carry each record as JSON text in
  `record_json`. Its `source` is `{kind: built_in, id: ":auto-review"}` (or `:read-only`,
  `:ask-me`, `:unrestricted`), or `{kind: launch_overrides}`. One is written when the session
  opens (`cause` `new_session_default`, `launch_cli`, `yolo`, or `launch_overrides`) and one for
  every change in `/permissions` (`live_picker`).
- **Prompt.** A `runtime.session` record with `payload.kind` `run`, a `run_id`, and an
  `event` of `{kind: started, prompt: <text>}`. A `!` shell command is a `user_shell.command`
  record and starts no run; a slash command is a `command.invoked` record. A turn stopped with
  Esc before any output is followed by an `event` of `{kind: run_retracted}` for the same run,
  and Muse puts the prompt back in the composer.
- **Name.** `session.name.changed` with `new_name` and `source`. Muse names every session
  itself (`automatic`, as in two random words); `/rename` records `user`. Muse stores names in
  lowercase.
- **Process.** `runtime.session.route_facts` records the interface's `pid` and working folder.

## Modes

| Launch | Footer | `/permissions` says | Claimed |
| :- | :- | :- | :- |
| `--permission-profile :read-only` | Read only | Reads files only. | Read only, Ask first |
| `--permission-profile :ask-me` | Ask me | Edits workspace and temporary files; requires approval for protected writes, new network targets, and other restricted actions. | Ask me, Ask first |
| `--permission-profile :auto-review` | Auto-review | Same access as Ask me; AI reviews eligible actions. | Auto-review, Autonomous |
| `--permission-profile :unrestricted`, `--yolo` | YOLO | No filesystem sandbox or approval prompts. | YOLO, Unrestricted |
| `--approval-mode never` or `untrusted`, `--disable-approval` | Launch overrides | | Nothing |
| `--disable-sandbox` | Auto-review | | From the log: Auto-review |
| No flag | Auto-review here | | From the log |

- **Read only is Ask first.** It is Muse's most restrictive profile. Under it, a request to write
  a file was refused by policy rather than asked about, so its level says the agent does nothing
  on its own beyond reading, as Codex's on-request, read-only pair does.
- **Auto-review is Autonomous**, like Grok Build's Auto-review and Codex's Approve for me: an AI
  reviewer decides the requests it can and asks about the rest.
- **YOLO is Unrestricted.** The profile's ID and the picker say Unrestricted, and the footer says
  YOLO. The card uses the footer's word, so the tooltip reads "Unrestricted (YOLO)".
- **Launch overrides claim nothing.** They change approval without naming a profile, and the
  footer shows no mode name. A profile an administrator defines claims nothing either.
- **No flag claims nothing from the command line.** Muse starts in `permissions.default_profile`
  from its settings, which `/permissions` writes, or in what an administrator's policy allows;
  the session log records the result as soon as the session opens, so the card shows it from
  the start and no configured default is read.
- `--permission-profile` values are case-sensitive and need their colon; Muse refuses `ask-me`
  and `:Ask-Me`, two profiles, and a profile beside `--yolo`, and so does the adapter. Nothing is
  claimed for a subcommand (such as `resume` or `exec`), help, or version, or beside
  `--approval-mode`, `--approval-judge`, or `--disable-approval`. Words after a flag that takes a
  value, and after `-w`/`--worktree` when it names a mode, are not taken as subcommands.
- Shift+Tab does not change the profile. A change in `/permissions` is in the session log at
  once, and the card follows it at the next read.

## Session details

The reader opens one file in Muse's data folder: the session log the pane's process holds
open. It is tied by the open file rather than the registry, because a registry entry can
outlive its process and a later process can reuse its ID. The path must be a regular file named
`session.jsonl` in `sessions/<year>/<month>/<day>/<session>/`, with numeric date folders and an
identifier as the session's folder, found without following a symbolic link; a process holding
two such logs is tied to neither.

- **First prompt.** The first 1 MiB of the log is read. The first run's prompt is taken, skipping
  runs Muse retracted and text that starts with `/`.
- **Profile and name.** The log is searched back from its end, 256 KiB at a time and at most
  4 MiB, for the latest profile record and the latest name record of the session's own stream.
  When that search ends before the start of the log, the first 1 MiB is searched too, but only
  when the two together cover the whole log. A built-in profile gives its mode; any other claims
  none, which clears a launch-flag mode. A name is shown only when its record's source is
  `user`; a later automatic name hides it.

The reader follows changes, so the model reads the log again on its slow timer.

Alternatives considered:

- **Tie the pane through the registry entry's process ID**, as the Grok Build reader does with
  its active sessions. Rejected: entries outlive their process, and they record no start time.
- **Read the session index** (`session-index.db`) for the name and state. Rejected: readers
  never open SQLite databases.
- **Read `permissions.default_profile` from `settings.json`** as the configured default.
  Rejected: an administrator's policy can change it, and the log already records the profile in
  force.
- **Take the name from the window title.** Rejected: until the operator renames the session, the
  title is the folder's name, which no rule can tell apart from a session's name.
- **Read the mode from the snapshot's rules** (approval, reviewer, and filesystem access).
  Rejected: Read only and Ask me share their approval and reviewer, launch overrides can produce
  the same values as a built-in profile, and the profile's ID says which one Muse chose.

## Icon

The icon is Lobe Icons' `muse.svg` at the commit pinned in
[decision 0010](0010-agent-icons.md), titled "Muse (Meta)" there: the mark of Meta's Muse, for
which Muse Code is named, rather than Meta's company logo. It is one path with no arc commands,
so its data is unchanged. The probe points were chosen from an independent render of the
unchanged upstream file in headless Chrome, each at least 0.4 units from an edge.

## Trademarks

Muse Code is a trademark of Meta Platforms, Inc. The notice in the README, `TRADEMARKS.md`,
`THIRD_PARTY_NOTICES.md`, and the About window names Meta Platforms, Inc.

## Still to verify

- The app's window by hand: the header chip, the card, the icon in light and dark appearance,
  the Dock badge, the Work done sound, and the Settings switch, as the
  [QA checklist](../qa.md) describes.
- `blocked` with `kind=permission`. The usage limit stopped the turns that would have asked;
  under Read only a write was refused without asking.
- A turn that ends in a reminder agent's double check, which kept `working` for about 20
  seconds after the echo provider answered.
- Subagents: whether their records share the root's log, and whether the interface then holds
  other session logs open.
- Two Muse panes at once, `muse resume`, `muse attach`, and `MUSE_SESSIONS_DIR`, which may move
  the session logs out of the data folder.
- Muse inside tmux, and over SSH, where the report names the agent but no local file applies.

## Privacy

The reader opens one session log, as a regular file without following a symbolic link, with a
size bound, and only while the Settings switch is on. The session index, the registry, sockets,
locks, tracing logs, settings, the trust list, and credentials are never opened. Of the log it
keeps only the session ID, the first prompt, the profile's ID, and a name the operator gave.
The first prompt, the name, the window title, and the reports are sanitized as untrusted text,
as before.
