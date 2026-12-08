# 0012: OpenCode

Date: 2026-12-08

Status: implemented. Recognition, state, the end of a turn, the session name, and the Auto
Accept mode were checked against OpenCode 2.4.6, first in a pseudo-terminal and then in the
app's own pane session. "Still to verify" lists the rest.

## Decision

The navigator recognizes OpenCode through the adapter contract from
[decision 0008](0008-agent-adapters.md). OpenCode needs two things the other agents don't, so
the contract gains two members. Their defaults leave every other agent as it was:

- **`reportsDone`** (default true). OpenCode reports `idle`, never `done`, when a turn ends.
  For an adapter that sets it to false, a report of `idle` after the same agent process was
  working or waiting reads as Done until its next turn, and is acknowledged on focus like any
  other Done. This is the rule decision 0008 already applies to window titles.
- **`sessionName(fromTitle:)`** (default nil). OpenCode puts its session's title in the window
  title, so that is the card's session name. A name read from a session file would outrank it;
  OpenCode has none.

No session file is read, because none can be tied to a pane (see "Session details"). The
adapter's reader reads one settings file, `cli.json`, for the configured permission mode. It
sits behind the same Settings switch as every reader.

## What OpenCode does

Observed on 2026-12-08 with OpenCode 2.4.6, installed from Homebrew, on macOS. The prompts were
sent to a free model from a disposable folder, and a fake `.env` file there triggered a
permission request. No prompt text, paths, or tokens were recorded.

| Signal | Observed |
| :- | :- |
| Processes | `opencode` is the foreground process-group leader. A separate `opencode` background service, in its own session, serves every interface on the Mac. Apart from its executable and system libraries, the interface's only open regular file was the shared log, `log/opencode.log`. |
| OSC 7501 | The capability query at startup, then `state=idle:app=opencode`. While a prompt runs, `working` with `title` set to the session's title, sent twice: once as the root record and once with `id` set to the session ID. At the permission request, `blocked` with `kind=permission` and the message "Permission needs input". When the turn ended, `clear` for the session's record and `idle` for the root. `state=clear` on exit. No `done` or `error` was sent. |
| Window title | `OpenCode` at the home screen and while a session has its default title, then `OC \| <session title>` once OpenCode has generated one, and empty on exit. |
| `cli.json` | With `session.permissions` set to `autoaccept` in a `cli.json` that also held a comment and trailing commas, under `OPENCODE_CONFIG_DIR`, the permission request showed `blocked` for less than a second and was accepted without input. |

In the app's own pane session, `opencode --auto` read as **OpenCode · Auto Accept**, Ready, then
Working, then Working with the session's name, then Done waiting for review, and a shell again
after it quit.

These come from the code embedded in the 2.4.6 binary:

- The root record covers every session open in the interface's tabs. One waiting session gives
  its own record; several give "N sessions need input", and several working give "N sessions
  working". A session waiting on a question form reports `kind=question` with "Input needs
  response". Session IDs that are not 1 to 32 letters, digits, `_`, `.`, `+`, or `-` are hashed
  into the record's `id`.
- The window title is cut to 37 characters and an ellipsis when it is longer than 40. A plugin
  view titles the window `OC | <plugin name>`.
- `--auto`, `--yolo`, and `--dangerously-skip-permissions` set the same option; `opencode --help`
  lists only `--auto`. The interface's permission mode is `autoaccept` when the option is set,
  and otherwise its `session.permissions` setting (`prompt`, the default, or `autoaccept`),
  which it reads again when the setting changes. In `autoaccept` it accepts every permission
  request "once", except requests marked as required.
- An agent's default permissions allow everything except reading `.env` files other than
  `.env.example`, which asks.
- `cli.json` is read from `OPENCODE_CONFIG_DIR`, otherwise `$XDG_CONFIG_HOME/opencode`, otherwise
  `~/.config/opencode`. `OPENCODE_CLI_CONFIG_CONTENT` can supply the settings instead.
- A new session's default title is `New session - <ISO time>` (`Child session - …` for a
  subagent's). The window title shows `OpenCode` instead, and so names no session.

The `opencode-ai` npm package's install script copies the same native binary to
`bin/opencode.exe`, so that name is recognized too. An npm install was not run.

## Modes

OpenCode's own modes are its permission mode and its agent (`build` or `plan`, switched with
Tab). Only the permission mode can be seen.

- **Auto Accept is Unrestricted.** It is what `--dangerously-skip-permissions` selects, and
  OpenCode has no sandbox, so the agent may do anything a rule does not deny. Requests marked as
  required still ask, and deny rules still deny, as Claude Code's Bypass Permissions keeps its
  deny rules. Kiro CLI's Trust all tools is the closest equivalent.
- **`prompt` claims nothing.** With the default rules only `.env` reads ask, so Ask first would
  overstate how often it asks, while rules that ask for edits or commands would make Autonomous
  wrong. Rules can come from several `opencode.json` files and from each agent, and they are not
  read.
- **Plan is not shown.** No report, title, or plain-text file says which agent the interface
  has selected. `opencode mini --agent plan` is not claimed, because `mini`'s reports were not
  checked.
- `--auto` counts for the interface and for `run`. Other subcommands, help, version, shell
  completions, and the wizard claim nothing. Words after a top-level flag that takes a value
  (`--session`, `--prompt`, `--server`, `--log-level`) are not taken as subcommands.
- The launch flag outranks `cli.json`, as it does in OpenCode. The model reads `cli.json` again
  every 30 seconds, so a change made in the interface's settings shows within about 30 seconds.

## Session details

Nothing ties a pane to one OpenCode session, so the card shows no first prompt:

- Sessions, messages, and prompts live in `opencode.db`, a SQLite database with a write-ahead
  log, owned by the background service. Readers never open SQLite databases
  ([decision 0009](0009-agent-session-readers.md)). Even read-only, the database holds every
  interface's sessions and records no interface process.
- The interface holds no session file open and writes its process ID nowhere. The service's
  `service.json` records the service's own process ID, its local address, and a password; it is
  never read.
- `prompt-history.jsonl` collects prompts from every interface with no session ID or time, so a
  prompt in it cannot be tied to a pane. `tabs.json` lists tabs per folder, not per process.

The session ID in the OSC 7501 records is not used, since nothing readable is keyed by it.

Alternatives considered:

- **Read `opencode.db` read-only.** Rejected for now. It breaks the readers' rule against
  SQLite, it would race the service's write-ahead log, and it would still need a tie from the
  pane's process to one session, which the database does not record. Changing the rule needs
  its own decision.
- **Ask the background service over its local HTTP API.** Rejected: the app makes no network
  connections, and the API needs the password in `service.json`.

## Icon

The icon is Lobe Icons' `opencode.svg` at the commit pinned in
[decision 0010](0010-agent-icons.md): OpenCode's frame logo, one path with no arcs, so nothing
in it changed. It is the logo, not the wordmark (`opencode-text.svg`). OpenCode's brand page
says the logo should be at least 16 x 20 pixels. In the 12-point header chip the frame is 8 x 10
points, which is 16 x 20 pixels on a Retina display and smaller on a display at 1x.

## Trademarks

Checked on 2026-12-08 at [opencode.ai/brand](https://opencode.ai/brand): OpenCode and the
OpenCode logo are trademarks of Anomaly. The page asks that they not be used to suggest that
Anomaly endorses or sponsors a project, and that the logo not be recolored. The icon follows the
label color like the other agents' icons, so the risk recorded in
[decision 0011](0011-open-source-release.md) applies; the chip can fall back to the agent's
name. The notice in the README, `TRADEMARKS.md`, `THIRD_PARTY_NOTICES.md`, and the About window
names Anomaly.

## Still to verify

- `kind=question` and several sessions in tabs, live.
- An npm install, which runs `bin/opencode.exe`, and OpenCode 1.x, whose flags and reports
  differ.
- Whether a setting turns the window title off, which would hide the session name.
- The brief `blocked` record in Auto Accept: whether the card, the Dock badge, or a
  notification flickers.
- OpenCode over SSH, where the report names the agent and the remote title supplies the name.

## Privacy

The reader opens one file, `cli.json`, at most 256 KiB, as a regular file without following a
symbolic link, and only while the Settings switch is on. `opencode.db`, `service.json`,
`prompt-history.jsonl`, and OpenCode's credentials are never opened. The window title and the
reports are sanitized as untrusted text, as before.
