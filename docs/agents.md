# Agent support

The navigator recognizes eight agent CLIs. Each one plugs in through the same adapter contract,
so every card uses the same states, the same five mode levels, and the same shortcuts.
[Decision 0008](decisions/0008-agent-adapters.md) records why and what was verified,
[decision 0009](decisions/0009-agent-session-readers.md) covers the session readers,
[decision 0010](decisions/0010-agent-icons.md) covers the agents' icons,
[decision 0012](decisions/0012-opencode.md) covers OpenCode,
[decision 0013](decisions/0013-grok-build.md) covers Grok Build, and
[decision 0014](decisions/0014-muse-code.md) covers Muse Code.

## What each agent shows

| | Copilot CLI | Claude Code | Codex | Antigravity CLI | Kiro CLI | OpenCode | Grok Build | Muse Code |
| :- | :- | :- | :- | :- | :- | :- | :- | :- |
| Recognized as | `copilot` | `claude`, or `app=claude-code` | `codex` | `agy` or `antigravity` | `kiro-cli`, or `kiro-cli-chat` and its `bun`/`node` runtime processes | `opencode`, or `opencode.exe` from npm | `grok`, or `agent-host-<version>-…`, the file the Homebrew cask links it to | `muse-bin-<version>`, the file its launcher script runs, or `muse` |
| State comes from | OSC 7501 report, then its session file | OSC 7501 report | OSC 7501 report, then its rollout file | OSC 7501 report | OSC 7501 report, then its session file | OSC 7501 report | OSC 7501 report | OSC 7501 report |
| Says why it is waiting | Yes | As reported | Yes | As reported | As reported | Yes | As reported | As reported |
| Done | Reported | Reported | Reported | Reported | Reported | When a turn ends, since it reports Ready instead | Reported while its pane is out of focus; in focus, when a turn ends, since it reports Ready instead | Reported |
| Mode from launch flags | Yes | Yes | When both the approval and sandbox flags are given | Yes, except Default | Only `chat -a` and `--cloud` | Only `--auto` and its aliases | Yes, except Accept Edits and Don't Ask | Yes, except Launch overrides |
| Mode after a change, and the configured default | Yes | From its transcript after each turn | Plan as soon as it is chosen, approvals and sandbox after each turn, and the default from `config.toml` | Not recorded in a file it can read | Plan and Spec agent modes; no default | Auto Accept from `cli.json`, within about 30 seconds; not Plan | Not recorded in a file it can read | From its session log as soon as it changes, and the starting profile the same way |
| Intent (first prompt) | Yes | Yes | Yes | Yes | Yes | No | Yes | Yes |
| Session name | Yes | Not yet | Not yet | Not yet | When the operator set the title | From the window title | Not yet | When the operator renamed it |

"Not yet" means the navigator does not read that detail yet. Session files are read for every
agent except OpenCode, only for the session the pane's own process owns. OpenCode keeps its
sessions in a SQLite database that is never opened, so its card has no first prompt; its reader
reads only its permission setting. The Claude Code, Codex, Antigravity CLI, and Kiro CLI readers
were run against a test Mac's own files but have not been checked against live sessions yet
([decision 0009](decisions/0009-agent-session-readers.md)). The Grok Build reader was run
against a live session ([decision 0013](decisions/0013-grok-build.md)), and so was the Muse Code
reader ([decision 0014](decisions/0014-muse-code.md)). The operator's own pane name and intent
note work for every agent.

The state rows for Claude Code, Codex, Antigravity CLI, and Kiro CLI follow the OSC 7501
protocol and vendor code or notes. Not every state has been watched in a live turn yet;
decision 0008 lists what has. Before a workspace is trusted or signed in, Kiro CLI has no
active session and its card stays at Ready. OpenCode's working, permission, and end-of-turn
states were watched in a live pane ([decision 0012](decisions/0012-opencode.md)), and so were
Grok Build's, including its request to trust a new folder, which shows as Needs permission
([decision 0013](decisions/0013-grok-build.md)). Grok Build reports `done` only while the
terminal tells it, through focus reports, that its pane is out of focus. When a turn ends in the
pane the operator is using, it reports Ready straight after Working, and the card shows Done and
plays the Work done sound as it does for the other agents. A turn stopped with Ctrl+C and a `!`
shell command end in Ready without a sound.

Muse Code's ready, working, question, sign-in, error, and end-of-turn states were watched in a
live pane ([decision 0014](decisions/0014-muse-code.md)); its permission request was not, because
the account's usage limit stopped the turns that would have asked. Muse reports `done` when a
turn ends whether or not its pane has focus, and also when a `!` shell command ends. A turn
stopped with Esc ends in Ready. Its request to trust a new folder comes before the interface
starts and reports nothing, so the card shows Muse at Ready until the folder is trusted.

## Mode levels

Every agent pane's header and navigator card name the agent and its mode, in both Compact and
Detailed density. The chip and badge lead with the agent's own icon, then the shared level's
symbol once the mode is known, then the words, as in **Copilot · Autopilot** or **Kiro · Spec**.
The icons are monochrome and take the label color, so they follow light and dark appearance and
imported profiles like the symbols do.
The words are the agent's own name for the mode when it has at most 16 characters. Longer names,
which describe a mode rather than name it (Codex's approval and sandbox pairs, and Claude Code's
Bypass Permissions), show the shared level instead, as in **Codex · Auto-edit**. The tooltip and
VoiceOver say both, as in "Copilot autonomous mode (Autopilot)". A narrow header first drops the
agent chip's words, leaving only its two glyphs: the icon and the mode's symbol. On a Compact
card the first prompt keeps its room: when fewer than about 20 characters of it would fit beside
the mode's words, the badge shows only the agent's icon, the mode's symbol, and the agent's
name. The header and the card get this from the shared status, so a new adapter's modes appear
there without view changes.

| Level | Copilot CLI | Claude Code | Codex | Antigravity CLI | Kiro CLI | OpenCode | Grok Build | Muse Code |
| :- | :- | :- | :- | :- | :- | :- | :- | :- |
| Ask first | Interactive | Manual | On request, read-only | Default | Default | | Ask (`--permission-mode default`) | Read only, Ask me |
| Plan | Plan | Plan | Plan | Plan | Plan, Spec | | Plan | |
| Auto-edit | | Accept Edits | On request, workspace-write | Accept Edits | | | | |
| Autonomous | Autopilot | Auto, Don't Ask | Never ask (read-only or workspace-write), Approve for me | Auto | Cloud sandbox (`--cloud`) | | Auto-review (`--permission-mode auto`) | Auto-review |
| Unrestricted | All permissions (`--allow-all`, `--yolo`) | Bypass Permissions | Never ask with full access, Bypass approvals and sandbox | Always Proceed | Trust all tools (`-a`) | Auto Accept (`--auto`) | Always-approve (`--always-approve`, `--yolo`, `--permission-mode bypassPermissions`) | YOLO (`--yolo`, `--permission-profile :unrestricted`) |

A command line that does not settle the mode, or gives conflicting flags, claims no mode. Unless
a session file supplies one, the header and card then show only the agent's name. A mode a
session file records outranks the launch flags. No launch flag selects Codex's or Kiro CLI's
Plan; it comes only from their session files. A Kiro CLI session in any agent mode other than
Plan or Spec (such as `vibe`) claims nothing, so `-a` and `--cloud` keep their claim. Kiro CLI's
`autopilot` session setting is not a mode here: the CLI turns it on for every session, and it
decides only whether file changes wait for review, not whether the agent asks before it acts.
Antigravity CLI's Default mode is chosen in `/config` rather than on the command line.
Kiro CLI's `--mode spec` and `--mode default` are not claimed, because `--agent` or a default
agent set with `kiro-cli agent set-default` selects the mode instead. For the same reason, `-a`
and `--cloud` claim nothing next to `--agent`, a resume flag (`-r`, `--resume`, `--resume-id`,
`--resume-picker`, or the top-level alias `--list`), a non-chat subcommand (such as `crew` or
`mcp`), or `chat` flags that do not enter a chat (`--sessions`, `-l`/`--list-sessions`,
`--list-models`, `-d`/`--delete-session`).

OpenCode's `--auto`, `--yolo`, and `--dangerously-skip-permissions` all select Auto Accept,
for the interface or `run`; other subcommands (such as `mini` or `serve`) claim nothing.
Without the flag, `session.permissions` set to `autoaccept` in its `cli.json` selects it, and
OpenCode applies a change to that setting at once. Its default, `prompt`, claims no mode, because
how often it asks depends on permission rules that are not read. The plan agent, chosen with
Tab, is not recorded anywhere the navigator can read, so Plan is not shown.

Grok Build's mode comes only from `--permission-mode` (`default`, `plan`, `auto`, or
`bypassPermissions`, spelled exactly so) and from `--always-approve` or its alias `--yolo`.
`acceptEdits` and `dontAsk` claim nothing: the interface still asked before an edit under both.
Without a flag, Grok starts in a mode its settings, an administrator's requirements, or its
servers choose (Auto-review unless one of them says otherwise), so no mode is claimed. A change
made with Shift+Tab, or the agent's own switch to Plan, is recorded only in its SQLite session
database, so the header and card keep the launch flag's mode until the agent exits. Nothing is
claimed next to a subcommand (such as `agent` or `dashboard`), help or version, `-r`/`--resume`,
`-c`/`--continue`, or `--fork-session` (a resumed session keeps its saved mode),
`--always-approve` beside a different `--permission-mode`, or Plan beside `--no-plan`.

Muse Code's mode is its permission profile. At launch, `--permission-profile` with `:read-only`,
`:ask-me`, `:auto-review`, or `:unrestricted` (spelled exactly so) selects one, and `--yolo`
selects Unrestricted, which Muse's footer calls YOLO. Read only reads files only and refuses
writes, so it is Ask first like Ask me. Without a flag, Muse starts in the profile its settings
or an administrator's policy choose (Auto-review unless one says otherwise). Its session log
records the profile in force as soon as the session opens and again after each change in
`/permissions`, and that record outranks the launch flag. Launch overrides (`--approval-mode`,
`--approval-judge`, or `--disable-approval`, which the footer shows as Launch overrides) and
profiles an administrator defines claim nothing. Nothing is claimed next to a subcommand (such
as `resume` or `exec`), help or version, two profiles, or a profile beside `--yolo`; Muse refuses
the last two. Shift+Tab does not change the profile.

## Adding an agent

1. Add a case to `AgentKind` in `Sources/PaneNavigator/AgentStatus.swift` and return its adapter.
2. Write the adapter in `Sources/PaneNavigator/Adapters/`. It supplies:
   - how the agent is recognized: executable names, versioned executable names (a base such
     as `agent-host` followed by `-` and a version, for a package manager that links a short
     command to a file named for its version), script names and package paths when a
     JavaScript runtime hosts it, and the `app` name it reports;
   - where its state comes from, and the title-to-state mapping if that is the window title;
   - whether its OSC 7501 reports include `done` (`reportsDone`); one that reports only `idle`
     when a turn ends has that shown as Done until its next turn. One that reports `done` only
     some of the time says, in `idleEndsTurn(after:)`, which earlier states and messages make
     an `idle` the end of a turn;
   - its modes, each mapped to a shared level, and how its launch flags select one;
   - title rules: what part of the title is activity, whether the first title is the prompt,
     and whether the title names the session (`sessionName(fromTitle:)`);
   - a session reader, if it has local session files, and how it ties the pane's process to
     exactly one session: a file named after the process ID (Copilot CLI, Claude Code), the one
     session file the process holds open (Codex, Antigravity CLI, Muse Code), a lease that
     names the process or one of its descendants (Kiro CLI), or an entry that records the
     process's ID and start time (Grok Build). Readers that need process facts take a
     `ProcessInspecting`, so tests can pass a stub.
3. Add the agent's rows to the fixtures at the top of
   `Tests/OttnoTerminalTests/AgentAdapterContractTests.swift`. The shared checks then run
   against it. Do not add agent-specific branches to the resolver, the model, or the views.
4. Add the agent's icon to `Sources/OttnoTerminal/AgentIcons.swift` (its `switch` is exhaustive,
   so the app does not build without one) and probe points for it in
   `Tests/OttnoTerminalTests/AgentIconTests.swift`. Use 24 x 24 monochrome path data with arc
   flags written as separate numbers, and add its source, license, and trademark to
   [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) and its trademark to
   [TRADEMARKS.md](../TRADEMARKS.md).
5. Update the tables above and the navigator section of the [QA checklist](qa.md).

Only claim what was observed. A mode, state, or title rule that has not been seen from the real
CLI should be left out and listed in the decision record until it has.

## Session readers

A reader implements `AgentSessionReader` and must:

- only read; never create, change, or delete anything in the agent's folder;
- open regular files only and never follow symbolic links;
- bound every read: read the head of a log, or search back from its end a bounded number of
  bytes, rather than the whole file;
- return details only for the session owned by the pane's own process, and nothing when the
  pane cannot be tied to exactly one session;
- ignore records it does not understand.

Text from session files is sanitized before it is shown, like any other untrusted text. One
Settings switch turns every reader off.

How each reader ties a pane's process to one session:

| Agent | Tie | Read from the session |
| :- | :- | :- |
| Copilot CLI | `inuse.<pid>.lock` in the session's folder | First prompt, mode changes, turn state, a name the operator set, configured default |
| Claude Code | `sessions/<pid>.json`, whose `pid` must match | First prompt, permission mode after each turn, configured default |
| Codex | The one `sessions/**/rollout-*.jsonl` the process holds open | First prompt, Plan, approvals and sandbox per turn, turn state, configured default |
| Antigravity CLI | The one `presence/<conversation>.lock` the process holds open | First prompt, from the shared `history.jsonl` |
| Kiro CLI | The one `session-leases/<session>.lease` whose `pid`, `parentPid`, or a parent at most three levels above `parentPid` is the pane's process | First prompt, Plan or Spec, turn state, a title the operator set |
| OpenCode | None: its sessions are in a SQLite database its background service owns | Nothing; `cli.json` supplies only the configured default |
| Grok Build | The one `active_sessions.json` entry whose `pid` is the pane's process and whose `pid_start` matches its start time | First prompt, from `sessions/<working folder>/prompt_history.jsonl` |
| Muse Code | The one `sessions/<year>/<month>/<day>/<session>/session.jsonl` the process holds open | First prompt, permission profile after each change, a name the operator gave |

Readers never open SQLite databases (including OpenCode's `opencode.db`, Grok Build's
session databases, and Muse Code's `session-index.db`), Claude Code's `.key` files, Grok Build's
`auth.json`, Muse Code's registry of running sessions, or anything outside the agent's own
folder. They keep no value from a Kiro CLI lease other than its two process IDs, and
none from a Grok Build entry other than its session ID, process ID, and start time; its working
folder is used only to find the prompt history. `COPILOT_HOME`, `CLAUDE_CONFIG_DIR`,
`CODEX_HOME`, `OPENCODE_CONFIG_DIR`, `XDG_CONFIG_HOME`, `GROK_HOME`, and `XDG_DATA_HOME` (for
Muse Code) move a folder only when
Ottno itself starts with them; one set only in a shell profile reaches the agent but not Ottno.

The navigator model looks a pane's agent up again, at most every 15 seconds, for as long as the
agent runs without a session, so a session that appears long after launch is still found. The
first prompt stays shown for the life of the agent process, even when a later read misses it.
The mode stays shown while the session is the same and a later read does not reach the record
of it, as late in a long turn. A reader that finds a record claiming no mode says so, which
clears it. A reader whose files record nothing after the first prompt (Antigravity CLI, Grok
Build) sets `followsChanges` to false, and its session is not read again once the prompt is
known.
