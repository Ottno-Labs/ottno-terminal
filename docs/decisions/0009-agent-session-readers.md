# 0009: Agent session readers

Date: 2026-12-06

Status: readers for Claude Code, Codex, Antigravity CLI, and Kiro CLI are implemented, beside
the Copilot CLI reader from [decision 0007](0007-pane-navigator.md). Their live behavior is not
verified yet; "Still to verify" lists what that needs.

## Decision

The navigator reads each agent's own local session files to show the operator's first prompt
(the card's intent) and the mode the agent is in now, as it already does for Copilot CLI. Every
reader follows the rules in [agent support](../agents.md#session-readers): it only reads, opens
regular files only, never follows symbolic links, bounds every read, and returns details only for
the session that the pane's own process owns. All readers sit behind the existing Settings switch
(Navigator, session files), which turns every one of them off. Nothing is written to an agent's
folder and no hooks are installed.

Copilot CLI and Claude Code write their process ID into their session files. Codex, Antigravity
CLI, and Kiro CLI do not, so their readers tie a pane's process to a session through process
facts: the files the process holds open, or the parent process IDs above a lease's process.
`ProcessInspecting` supplies those facts. Its system implementation uses libproc to list the
process's open file descriptors (at most 4,096) with their paths, and its parent process ID. It
never reads a process's arguments, environment, or memory. Tests inject a stub.

`COPILOT_HOME`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME` move an agent's folder, and the readers
take them from Ottno's own environment. A variable exported only in a shell profile reaches the
agent in the pane but not an Ottno started from the Dock or Finder, so that agent's sessions are
not found, and the model keeps looking them up every 15 seconds without a result. The readers do
not read the agent's environment, for the reason above. For Codex, the folder could be taken from
the path of the rollout the process holds open, but then any process named `codex` could point
the reader at a file outside the folder it was given, and Copilot CLI and Claude Code would still
miss their sessions, so this change does not do it. The Settings description tells the operator
to start Ottno with the variable set.

## Claude Code

### Tying a pane to one session

Claude Code writes `sessions/<pid>.json` in its configuration folder when it starts, before any
prompt. The reader opens only the file named after the pane's foreground process ID, and uses it
only when the `pid` inside is that same process and its `sessionId` has 1 to 128 ASCII letters,
digits, or `-`. A missing file, a `pid` that disagrees, or a file copied under another name gives
no session. The `<pid>.<hash>.key` file beside it holds a secret and is never opened.

The configuration folder is `$CLAUDE_CONFIG_DIR` when Ottno's own environment sets it to an
absolute path, otherwise `~/.claude`.

### What is read

- **Transcript.** `projects/<folder>/<sessionId>.jsonl`, where `<folder>` is the pid file's `cwd`
  with every character other than an ASCII letter or digit replaced by `-`. When that file does
  not exist, at most 2,000 folders in `projects/` are checked for the session's file, and it is
  used only when exactly one folder has it. Linked folders are skipped. The pid file is read again
  on every refresh, because the transcript can appear after the session starts.
- **First prompt.** From the first 1 MiB of the transcript, the first `user` row that is not
  `isMeta` or `isSidechain`, has no `tool_result` part, does not start with a local-command tag,
  and has `origin.kind` or `turnOrigin` set to `human`. A row with neither field counts when its
  text does not start with `<`. The text is sanitized and capped like any other prompt.
- **Mode.** The latest `permissionMode` from `permission-mode` rows and the operator's own `user`
  rows, searched from the end of the transcript back, 256 KiB at a time and at most 4 MiB, so a
  long turn does not hide the mode it started in. `default` and `manual` are Manual; `plan`,
  `acceptEdits`, `auto`, `dontAsk`, and `bypassPermissions` map as the same launch flag values
  do. Unknown values are passed over.
- **Configured default.** `permissions.defaultMode` in `settings.json` (at most 256 KiB).

The precedence from decision 0007 holds: the session's mode, then the launch flags, then the
configured default. The session name and turn state are not taken from Claude Code's files.

### Observed format

Observed on 2026-12-06 with Claude Code 2.1.332 on macOS, by record type and key name only. No
prompt text, paths, or tokens were recorded.

| File or record | Observed |
| :- | :- |
| `sessions/<pid>.json` | Written at startup. Keys `pid` (number, equal to the file name), `sessionId` (UUID), `cwd`, `startedAt`, `procStart`, `version`, `kind` (`interactive`), `entrypoint` (`cli`), `pidDomain` (`darwin`), `name`, `nameSource` (`derived`), `nameSince`, `status` (`idle`), `updatedAt`, `statusUpdatedAt`, `messagingSocketPath`, `peerProtocol`, `peerFeatures`, `asksForConvertedSkills`. |
| `sessions/<pid>.<hash>.key` | A peer token. Never opened. |
| `projects/<folder>/<sessionId>.jsonl` | One JSON object per line. Types `user`, `assistant`, `attachment`, `permission-mode`, `mode`, `last-prompt`, `file-history-snapshot`, `atis-latch`, `api-request`, `api-request-shape`, `api-request-blob`. The folder matched the encoded `cwd`. |
| `user` rows | `message.role`, `message.content`, `isSidechain`, `uuid`, `parentUuid`, `promptId`, `timestamp`, `userType`, `entrypoint`, `cwd`, `sessionId`, `version`, `gitBranch`. Rows before the first prompt have string content starting with `<local-command-caveat` (with `isMeta` true), `<command-name`, or `<local-command-stdout`, and carry `rowSource`. The typed prompt has plain string content and adds `origin.kind` `human`, `promptSource` `typed`, `turnOrigin` `human`, `turnPromptId`, `turnPosition`, and `permissionMode`. |
| `permission-mode` rows | `permissionMode`, at session start and again after each turn. Only `auto` was seen. |
| `mode` rows | `mode`, only `normal` seen. Not used. |
| `settings.json` | `permissions.defaultMode` was not present on a test Mac. |

In 2.1.332's `--help`, `--permission-mode` accepts `acceptEdits`, `auto`, `bypassPermissions`,
`manual`, `dontAsk`, and `plan`. Claude's documentation also calls the ask-first mode `default`,
so recorded values accept it; the launch flag parsing from decision 0008 is unchanged.

Run once against a test Mac's own files, the reader found the pid file, the transcript in its
encoded folder, a first prompt, and the mode Auto.

## Codex

### Tying a pane to one session

Codex writes no process ID into its rollout files. Its `logs_2.sqlite` maps processes to threads,
but it is a live SQLite database and is never opened. Instead, the reader lists the files the
pane's Codex process holds open and keeps those named `rollout-*.jsonl` that are regular files
inside the real `sessions/` folder. The comparison uses the folder's path with its links
resolved, because the system reports open files by their real paths (`/private/var` rather than
`/var`). Exactly one such file is required; none, or two, gives no session.

The Codex folder is `$CODEX_HOME` when Ottno's own environment sets it to an absolute path,
otherwise `~/.codex`. Codex's `--help` names `$CODEX_HOME` for profile files.

### What is read

- **Session ID.** `session_meta.payload.id` in the first 1 MiB, or the thread ID that ends the
  file name.
- **First prompt.** From the first 1 MiB, the first `event_msg` whose payload is an
  `item_completed` `UserMessage` item (its `text` parts joined) or, in older versions, a
  `user_message` with `kind` absent or `plain`. Text starting with `<environment_context` or
  `<user_instructions` is skipped. `response_item` rows with the user role also carry the
  AGENTS.md instructions and environment context, so they are never used.
- **Turn state and mode.** Both come from the latest records, searched from the end of the
  rollout back, 256 KiB at a time and at most 4 MiB, until the turn state, the approvals, and
  the collaboration mode are known, so a long turn does not hide the records written when it
  started.
- **Turn state.** `task_started` starts a turn, and `task_complete` or `turn_aborted` ends it. A
  turn in progress shows as Working when no OSC 7501 report says otherwise.
- **Mode.** The latest collaboration mode comes from
  `task_started.collaboration_mode_kind`, `turn_context.collaboration_mode.mode`, or
  `thread_settings_applied.thread_settings.collaboration_mode.mode`; `plan` is Plan. Otherwise
  the latest `turn_context` maps its string `approval_policy` and `sandbox_policy.type` through
  the same table as the launch flags. An `approvals_reviewer` of `auto_review` with the
  workspace-write sandbox is Approve for me, since `--help` says `--approve-for-me` routes
  approval requests through automatic review with that sandbox. A granular (table) approval
  policy, `untrusted`, `on-failure`, another reviewer, or an unknown value claims nothing.
- **Configured default.** Top-level `approval_policy`, `sandbox_mode`, and `approvals_reviewer`
  string keys in `config.toml` (at most 256 KiB, lines before the first table, multi-line
  strings skipped), through the same mapping. Nothing is claimed while a top-level `profile` is
  set. `-c` and `-p` given on the command line are not seen.

### Evidence for Plan

In Codex 0.174.0's binary, the collaboration mode kind is an enum whose serialized values
include `plan`, `default`, `custom`, `execute`, and `pair_programming`, and the model
instructions say "Known mode names are Default and Plan". The Codex slash-command documentation
lists `/plan`. In a CLI rollout on a test Mac, `thread_settings_applied` recorded
`collaboration_mode.mode` `plan` and then `default` between two turns, so a Plan toggle is
written when it is made, not only at the next turn.

### Observed format

Observed on 2026-12-06 with Codex 0.174.0 on macOS (three rollouts: one from the CLI, two from
VS Code), by record type and key name only.

| File or record | Observed |
| :- | :- |
| `sessions/YYYY/MM/DD/rollout-<time>-<thread>.jsonl` | Types `session_meta`, `turn_context`, `event_msg`, `response_item`, `world_state`, `token_usage_record`. |
| `session_meta` | `id`, `session_id`, `cwd`, `originator` (`codex-tui`), `source` (`cli` or `vscode`), `cli_version`, `base_instructions`, `model_provider`, `history_mode`, and account keys. |
| `turn_context` | `turn_id`, `approval_policy` (a `granular` table in every turn seen), `sandbox_policy.type` (`workspace-write`), `approvals_reviewer` (`user`), `permission_profile`, `active_permission_profile`, `file_system_sandbox_policy`, `model`, `effort`, `cwd`. No `collaboration_mode` key was seen. |
| `event_msg` types | `task_started` (`collaboration_mode_kind` `default`), `task_complete`, `thread_settings_applied` (`thread_settings.collaboration_mode` with `mode` and `settings`; `mode` `default` and `plan`), `item_completed`, `token_count`. |
| `item_completed` `UserMessage` | `item.type`, `id`, `client_id`, `content` parts with `type` `text`, `text`, and `text_elements`. |
| `config.toml` | Only model keys on a test Mac. |

The binary also names the approval policies `untrusted`, `on-failure`, `on-request`, `never`, and
`granular`, the sandboxes `read-only`, `workspace-write`, and `danger-full-access`, and the
reviewers `user`, `auto_review`, and `guardian_subagent`.

Run once against a test Mac's newest rollout, with its path given as if the process held it open,
the reader found it, a first prompt, and no turn in progress. It claimed no mode, because every
turn recorded a granular approval policy and the last collaboration mode was `default`.

## Antigravity CLI

### Tying a pane to one session

Antigravity CLI keeps an empty `presence/<conversation>.lock` file per conversation in
`~/.gemini/antigravity-cli`. The reader lists the files the pane's `antigravity` process holds
open and keeps regular `<uuid>.lock` files directly in the real `presence/` folder. Exactly one
is required. `agy --help` and the documentation name no variable that moves the folder, so none
is honored. Conversations themselves are SQLite databases (`conversations/<uuid>.db`) and are
never opened.

### What is read

- **First prompt.** `history.jsonl` is a prompt history shared by every conversation; its last
  1 MiB is read. Records with a `type` (such as `slash_command`) are skipped. The prompt is the
  earlier of the first record whose `conversationId` is the conversation and the one record
  without a `conversationId` whose `timestamp` falls from 5 seconds before to 2 seconds after the
  lock was created. That second kind counts only once the window has passed and only when
  exactly one record falls in it, so a prompt from another pane started at the same moment is
  not taken. Once the first prompt is known, the history is not read again for that pane, since
  nothing else is taken from it.
- Nothing else. No plain-text file records the mode, the session name, or turn state, so the
  mode still comes from the launch flags only.

### Observed format

Observed on 2026-12-06 with Antigravity CLI 1.5.25 on macOS, by key name only.

| File or record | Observed |
| :- | :- |
| `presence/<uuid>.lock` | Empty files, one per conversation. |
| `history.jsonl` | `display`, `timestamp` (milliseconds), `workspace`, and optionally `conversationId` and `type` (`slash_command`). The prompt that created a conversation had no `conversationId`, and its timestamp was within about a second of the lock's creation (seen twice). Later prompts carried `conversationId`. |
| `settings.json` | `gcp`, `model`, `trustedWorkspaces`. No mode. |
| `jetski_state.pbtxt` | Onboarding and migration fields only. No mode. |

Run once against a test Mac's newest lock, given as if the process held it open, the reader found
the conversation and a first prompt.

## Kiro CLI

### Tying a pane to one session

Kiro CLI writes `session-leases/<session>.lease` while a session is live. A lease names `pid`,
the `@kiro/agent` server run by the bundled `node`, and `parentPid`, the bundled `bun` runtime
that `kiro-cli` runs ([decision 0008](0008-agent-adapters.md)). The reader lists at most 1,000
leases (regular files of at most 16 KiB, named with 1 to 128 ASCII letters, digits, `-`, or `_`)
and decodes only `pid` and `parentPid`. A lease belongs to the pane when the pane's process is
`pid`, `parentPid`, or one of at most three parents above `parentPid`. Exactly one lease must
belong; a Kiro CLI process that hosts several sessions holds several, which gives no session. The session's folder is then
`sessions/<workspace>/<session>/`, found by checking at most 1,000 real workspace folders, and
used only when exactly one has it. `kiro-cli --help` and the documentation name no variable that
moves `~/.kiro`, so none is honored.

A lease also holds a `token`, which is a secret. Only `pid` and `parentPid` are decoded, so the
token is never kept or shown.

### What is read

- **Mode.** `agentMode` in `session.json` (at most 256 KiB): `plan` is Plan and `spec` is Spec.
  Every other value (`vibe`, `autonomous`, `kirocrew`, or a custom agent) claims nothing, so a
  pane started with `chat -a` or `--cloud` keeps the mode its launch flags claim.
- **Turn state.** `status` `in_progress` is a turn in progress; `idle` and `waiting_on_user` are
  not.
- **Session name.** `title`, only when `titleSetByUser` is true.
- **First prompt.** From the first 1 MiB of `messages.jsonl`, the first row whose
  `payload.type` is `user` with string `content`, sanitized and capped.
- **Configured default.** None. A default agent set with `kiro-cli agent set-default` or
  `chat.defaultAgent` is not read.
- **Not `autopilot`.** Kiro CLI 3.8.2's bundled `tui.js` sets the session's `autopilot` option on
  right after it creates a session, and again when it loads a remote one without options, and
  it has no control that turns the option off. The `@kiro/agent` server uses it only to decide
  whether a file change applies at once ("Autopilot") or waits as a pending change
  ("Supervised"). Whether a tool runs without asking comes from the trust settings (`-a`,
  `--trust-tools`) instead. So `autopilot` is the same for every CLI session and says nothing
  about how much the agent may do before it asks; it is not shown as a mode.

### Observed format

Observed on 2026-12-06 with Kiro CLI 3.8.2 on macOS (19 sessions, one live lease), by key name and
value type only.

| File or record | Observed |
| :- | :- |
| `session-leases/<session>.lease` | `v`, `pid`, `parentPid`, `instanceId`, `hostId`, `acquiredAt`, `token`, `clientName` (`kiro-cli`). |
| `sessions/<workspace>/<session>/session.json` | `id`, `title`, `agentMode` (`vibe` in 15, and `plan`, `autonomous`, `kirocrew`, and a custom agent once each), `autopilot` (true in 18, which the CLI sets on), `status` (`idle`, `in_progress`, `waiting_on_user`, or absent), `specWorkflow` (`quick`), `workflowLaunch` (`when-asked`), `specPlanEnabled`, `workspacePaths`, `createdAt`, `lastModifiedAt`, `modelId`, `_meta.kiro` (`executionTarget`, and `modeId` only for `kirocrew` and the custom agent). `titleSetByUser` was not present. |
| `messages.jsonl` rows | `id`, `timestamp`, `payload` with `type` `user`, `assistant`, `turn_start`, `turn_end`, `session_start`, `session_metadata`, `session_event`, `tool_call`, `tool_result`, `pending_interaction`, `interaction_resolved`, `agent_note`, `steering_inclusion`, `usage_summary`, `sub_agent_start`, `sub_agent_complete`. Every `user` payload had string `content` and `_meta.kiro.userMessageTag`. |
| `sessions/cli/<session>.history` | A plain-text prompt history per session. Not read. |

Run once against a test Mac's live lease, with its runtime's parent given as the pane's process,
the reader found the session, its first prompt, and a turn in progress, and claimed no mode
(`vibe`).

## Mode wording

The operator asked to see whether each agent is in Plan, Autopilot, "or whatever each platform
calls it". Decision 0008 showed only the shared level on the card, so Copilot CLI's Autopilot
read as "Autonomous" and Kiro CLI's Spec as "Plan". The header chip and the card badge now show
the agent's own name for its mode when it has at most 16 characters (`AgentMode.shortName`), as
in **Copilot · Autopilot**, **Kiro · Spec**, and **Claude Code · Accept Edits**. Longer names
describe a mode rather than name it, so they show the shared level: Codex's approval and sandbox
pairs (**Codex · Auto-edit** for on-request with workspace-write) and Claude Code's Bypass
Permissions (**Claude Code · Unrestricted**). The level's symbol stays beside the words, and the
tooltip and VoiceOver still say both, as in "Copilot autonomous mode (Autopilot)". The rule is
shared, so no view or resolver code names an agent.

## Navigator model

Three changes apply to every reader:

- A lookup that found no session within about 32 seconds of launch (attempts at 0, 1, 3, 8, and
  20 seconds) used to stop for good. The model now tries again, one attempt at a time and at most
  every 15 seconds, on its 4-second refresh timer, for as long as the agent process stays in a
  pane. A session that first appears minutes after launch is still picked up.
- The first prompt stays for the life of the agent process. A later read without one, such as a
  briefly unreadable file or a log that no longer starts with it, keeps the prompt shown.
- The mode stays while the session stays the same and a later read does not reach the record of
  it, as in a turn that writes more than the readers search, or a briefly unreadable file. A
  reader marks a record it found that claims no mode (a Codex granular approval policy, a Kiro
  CLI `vibe` session), and that clears the mode. A new session ID starts without one. Copilot
  CLI's reader still reads only the last 256 KiB of its log, so this is what keeps its mode
  through a long turn. Every other field follows the latest read.

Once a session is found, the model keeps reading that session for the life of the process.

## Still to verify

These need signed-in agents and prompts, which use account usage, or process inspection that the
build sandbox blocks:

- **Every process tie, live.** The tests use a stub inspector. Open files and parent process IDs
  of another process were not readable here.
- How soon a Claude Code mode changed with Shift+Tab or `/plan` is recorded. `permission-mode`
  rows were seen only at session start and after a turn, so a change made while idle may show
  only after the next turn.
- Whether the Claude Code transcript exists before the first prompt, and so whether the mode
  recorded at start shows before then.
- Claude Code `nameSource` values after `--name` or `/rename`, before `name` is shown as the
  session name, and `status` values while a turn runs or waits, before they are used for turn
  state.
- Claude Code `permissionMode` values other than `auto` in a real transcript, and what `mode` rows
  mean.
- Whether `/clear`, `/resume`, `--continue`, or `--resume` write a new `sessionId` to the same
  Claude Code pid file, and which first prompt a resumed transcript starts with.
- That Claude Code writes `sessions/` and `projects/` under `$CLAUDE_CONFIG_DIR` when it is set,
  the folder name it uses for long or non-ASCII working directories, and project, local, or
  managed settings that can also set `defaultMode`.
- Whether the Codex TUI process holds its rollout file open for the whole session, including
  while an app-server daemon (`app-server-daemon/daemon.pid`) is running, and whether a rollout
  exists before the first prompt. An npm install runs Codex under `node`, which may leave the
  rollout open in a child process rather than the pane's foreground process; only the native
  Homebrew binary was inspected.
- Codex `plan` from Shift+Tab or `/plan` in a live pane, and the `turn_context` values for
  `--approve-for-me` (whether its reviewer is `auto_review`), `-a`, `-s`, and `/permissions`.
  Every turn seen recorded a granular approval policy, which claims nothing; how a granular
  policy compares with `on-request` is not known.
- What a Codex `/new`, `/resume`, or `codex resume` does to the open rollout. The model keeps the
  first rollout it found for the life of the process.
- Whether the `antigravity` process holds its presence lock open (the locks are empty, so they
  may be `flock` targets held by another process), what a resumed conversation's lock and first
  history record look like, and whether any plain-text file records Antigravity CLI's mode.
- Kiro CLI `titleSetByUser` and `status` values while a turn runs and while waiting for
  permission, and `agentMode` for `--mode spec` (`spec` was not seen). The session schema in the
  agent server also allows `approveForMe`, which no session on a test Mac recorded; what sets it
  and what it changes are not known, so it is not read.
- Kiro CLI leases when one process hosts several sessions, and the process chain from `kiro-cli` to the lease's `parentPid` in
  a live pane.
- A session that first appears more than 32 seconds after launch, in a live pane. Only a model
  test covers it.

## Privacy

Session files are read only for the session a pane's own process owns, and only while the
Settings switch is on. Prompts are sanitized, shown only in the navigator, and never saved,
logged, or sent. Claude Code's `.key` files and Codex's and Antigravity CLI's SQLite databases
are never opened. A Kiro CLI lease is read whole, at most 16 KiB, to decode its two process IDs;
its token is never kept or shown. Process inspection reads only a process's open file paths and
parent process ID.

## Not in this change

Session names for Claude Code, Codex, and Antigravity CLI; Antigravity CLI modes and turn state;
following a session switch inside one agent process; and readers over SSH or inside tmux.
