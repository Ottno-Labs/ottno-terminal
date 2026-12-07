# Agent support

The navigator recognizes five agent CLIs. Each one plugs in through the same adapter contract,
so every card uses the same states, the same five mode levels, and the same shortcuts.
[Decision 0008](decisions/0008-agent-adapters.md) records why and what was verified,
[decision 0009](decisions/0009-agent-session-readers.md) covers the session readers, and
[decision 0010](decisions/0010-agent-icons.md) covers the agents' icons.

## What each agent shows

| | Copilot CLI | Claude Code | Codex | Antigravity CLI | Kiro CLI |
| :- | :- | :- | :- | :- | :- |
| Recognized as | `copilot` | `claude` | `codex` | `agy` or `antigravity` | `kiro-cli`, or `kiro-cli-chat` and its `bun`/`node` runtime processes |
| State comes from | OSC 7501 report, then its session file | OSC 7501 report | OSC 7501 report, then its rollout file | OSC 7501 report | OSC 7501 report, then its session file |
| Says why it is waiting | Yes | As reported | Yes | As reported | As reported |
| Done | Reported | Reported | Reported | Reported | Reported |
| Mode from launch flags | Yes | Yes | When both the approval and sandbox flags are given | Yes, except Default | Only `chat -a` and `--cloud` |
| Mode after a change, and the configured default | Yes | From its transcript after each turn | Plan as soon as it is chosen, approvals and sandbox after each turn, and the default from `config.toml` | Not recorded in a file it can read | Plan and Spec agent modes; no default |
| Intent (first prompt) | Yes | Yes | Yes | Yes | Yes |
| Session name | Yes | Not yet | Not yet | Not yet | When the operator set the title |

"Not yet" means the navigator does not read that detail yet. Session files are read for every
agent, only for the session the pane's own process owns. The Claude Code, Codex, Antigravity CLI,
and Kiro CLI readers were run against a test Mac's own files but have not been checked against live
sessions yet ([decision 0009](decisions/0009-agent-session-readers.md)). The operator's own pane
name and intent note work for every agent.

The state rows for Claude Code, Codex, Antigravity CLI, and Kiro CLI follow the OSC 7501
protocol and vendor code or notes. Not every state has been watched in a live turn yet;
decision 0008 lists what has. Before a workspace is trusted or signed in, Kiro CLI has no
active session and its card stays at Ready.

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

| Level | Copilot CLI | Claude Code | Codex | Antigravity CLI | Kiro CLI |
| :- | :- | :- | :- | :- | :- |
| Ask first | Interactive | Manual | On request, read-only | Default | Default |
| Plan | Plan | Plan | Plan | Plan | Plan, Spec |
| Auto-edit | | Accept Edits | On request, workspace-write | Accept Edits | |
| Autonomous | Autopilot | Auto, Don't Ask | Never ask (read-only or workspace-write), Approve for me | Auto | Cloud sandbox (`--cloud`) |
| Unrestricted | | Bypass Permissions | Never ask with full access, Bypass approvals and sandbox | Always Proceed | Trust all tools (`-a`) |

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

## Adding an agent

1. Add a case to `AgentKind` in `Sources/PaneNavigator/AgentStatus.swift` and return its adapter.
2. Write the adapter in `Sources/PaneNavigator/Adapters/`. It supplies:
   - how the agent is recognized: executable names, script names and package paths when a
     JavaScript runtime hosts it, and the `app` name it reports;
   - where its state comes from, and the title-to-state mapping if that is the window title;
   - its modes, each mapped to a shared level, and how its launch flags select one;
   - title rules: what part of the title is activity and whether the first title is the prompt;
   - a session reader, if it has local session files, and how it ties the pane's process to
     exactly one session: a file named after the process ID (Copilot CLI, Claude Code), the one
     session file the process holds open (Codex, Antigravity CLI), or a lease that names the
     process or one of its descendants (Kiro CLI). Readers that need process facts take a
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

Readers never open SQLite databases, Claude Code's `.key` files, or anything outside the
agent's own folder, and they keep no value from a Kiro CLI lease other than its two process IDs.
`COPILOT_HOME`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME` move a folder only when Ottno itself starts
with them; one set only in a shell profile reaches the agent but not Ottno.

The navigator model looks a pane's agent up again, at most every 15 seconds, for as long as the
agent runs without a session, so a session that appears long after launch is still found. The
first prompt stays shown for the life of the agent process, even when a later read misses it.
The mode stays shown while the session is the same and a later read does not reach the record
of it, as late in a long turn. A reader that finds a record claiming no mode says so, which
clears it. A reader whose files record nothing after the first prompt (Antigravity CLI) sets
`followsChanges` to false, and its session is not read again once the prompt is known.
