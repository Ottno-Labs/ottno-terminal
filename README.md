# Ottno Terminal

Ottno Terminal is a native macOS terminal that keeps several shells visible in one auto-tiling
window, with a navigator that shows what each coding agent in them is doing.

[![Ottno Terminal showing six tiled panes and a navigator with waiting, completed, and working agents](docs/images/workspace.png)](docs/images/workspace.png)

*Keep your agents in view. Select an image to see it at full size.*

<details>
<summary>See the navigator in action</summary>

**Know when an agent needs you.** Questions and permission requests move to the top of the
navigator, so they're easy to find.

[![The navigator highlights a Copilot question and a Kiro permission request](docs/images/needs-you.png)](docs/images/needs-you.png)

**See progress at a glance.** The navigator shows which agents are working and which are ready.

[![A full workspace showing one working agent and other panes ready](docs/images/at-a-glance.png)](docs/images/at-a-glance.png)

</details>

## Privacy

Ottno Terminal makes no network connections of its own. It has no telemetry, analytics, crash
reporting, or update checks, and nothing it reads leaves your Mac. Programs you run in its
shells, such as `ssh`, `curl`, or AI agents, use the network as they normally would; the app
doesn't see or relay that traffic.

CI enforces this: `scripts/check-no-network.sh` fails any change that adds networking code to the
app, to the SwiftTerm library it uses, or to the built binary.

### What Ottno Terminal reads on your Mac

- **Agent session files.** To show each agent's first prompt, mode, and whether it is working or
  waiting, the navigator reads the session the pane's own agent has open in one of these folders,
  or for OpenCode a settings file:

  | Folder | Agent |
  |---|---|
  | `~/.copilot` | Copilot CLI |
  | `~/.claude` | Claude Code |
  | `~/.codex` | Codex |
  | `~/.gemini/antigravity-cli` | Antigravity CLI |
  | `~/.kiro` | Kiro CLI |
  | `~/.config/opencode/cli.json` | OpenCode, only its permission setting |
  | `~/.grok` | Grok Build, only its list of running sessions and its prompt history |
  | `~/.local/share/muse` | Muse Code, only the session log its process has open |

  OpenCode keeps its sessions in a database the app never opens, so its cards show no first
  prompt. The first prompt you gave any other agent appears on the pane's card, so anyone who
  can see your screen can read it. Nothing is written to these folders, saved, or sent anywhere.
  This is on by default; turn off **Settings > Navigator > Read agent session details** and the
  navigator uses only what the terminal itself reports. [Agent support](docs/agents.md) has the
  details.
- **Process information** about each pane's shell and the programs it runs: names, arguments,
  working folders, open file paths, parent processes, and start times. This identifies agents and
  sets pane titles.
- **The current git branch** of each pane's folder, read from `.git/HEAD` without running `git`.
- **Terminal.app profiles**, only when you choose to import them.

Clicked links in terminal output open in your browser or the app registered for them; Ottno
Terminal doesn't fetch them. `ssh://` links and `.command` files run only after you confirm.
Visible and selected terminal text, which may be sensitive, is available to accessibility clients
such as VoiceOver, even when output announcements are off.

## Using Ottno Terminal

The app opens with a login shell. Press ⌘T to add a pane in the focused pane's folder, ⌘W to close
a pane, ⇧⌘T to reopen one, and ⇧⌘Return to zoom the focused pane. Use ⌘N for another window and
⌘, for Settings. The [shortcut guide](docs/keyboard-shortcuts.md) lists focus, divider, and other
commands.

Each launch opens one fresh pane. Previous windows, panes, commands, connections, and terminal
output are not restored.

The navigator on the left lists every pane with its name, intent, the agent running in it and its
mode (for example **Copilot · Plan**), and whether the agent is working, done, or needs you. Agent
pane headers show the agent's icon and mode as well. It recognizes Copilot CLI, Claude Code, Codex,
Antigravity CLI, Kiro CLI, OpenCode, Grok Build, and Muse Code. By default it appears when an agent
is present. Use ⌃⌘S to keep it shown or hidden, or View > Show Navigator Automatically to restore
that behavior. Jump to the next waiting pane with ⇧⌘U.

Secure Keyboard Entry, Option-as-Meta behavior, cursor style, scrollback depth, studio-balanced
notification sound cues, and background command completion notifications can be configured in
Settings (`⌘,`). Use `⌘F` to search terminal scrollback in the focused pane. Accessibility
Settings can announce recent output from the focused pane. Accessibility selection ranges and
selection actions are not supported yet.

## Requirements

- An Apple Silicon Mac with macOS 26 or later
- Swift 6.2 or later, from Xcode or the Command Line Tools

## Building from source

```sh
git clone https://github.com/Ottno-Labs/ottno-terminal.git
cd ottno-terminal
scripts/run.sh          # build and open a development copy
scripts/install.sh      # install ~/Applications/Ottno Terminal.app
```

There are no prebuilt downloads. Builds are signed ad hoc and not notarized, so build on each Mac
where you use the app. The [build guide](docs/building.md) covers the Command Line Tools and
Xcode, `OTTNO_BUNDLE_ID` and `OTTNO_VERSION`, and Gatekeeper.

## Documentation

- [Public landing page source and deployment](docs/website.md)
- [Product specification](docs/spec.md), [tile layout](docs/layout.md), and
  [keyboard shortcuts](docs/keyboard-shortcuts.md)
- [Build guide](docs/building.md), [development guide](docs/development.md),
  [agent support](docs/agents.md), and [profile import](docs/profiles.md)
- [QA checklist](docs/qa.md) and [technical decisions](docs/decisions/)

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains the toolchain, the rules
the code follows, and how to sign off your commits. Everyone taking part follows the
[code of conduct](CODE_OF_CONDUCT.md). Ask questions in
[Discussions](https://github.com/Ottno-Labs/ottno-terminal/discussions).

## Security

Report vulnerabilities privately, as described in [SECURITY.md](SECURITY.md), not in a public
issue.

## License

Ottno Terminal is licensed under the [Apache License 2.0](LICENSE). Copyright 2026 OttnoAI Inc.
Third-party code and artwork are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Trademarks

Ottno and the Ottno logo are trademarks of OttnoAI Inc.; [TRADEMARKS.md](TRADEMARKS.md) explains how
forks can use them. GitHub Copilot is a trademark of GitHub, Inc. Claude and Claude Code are
trademarks of Anthropic, PBC. Codex is a trademark of OpenAI. Antigravity is a trademark of Google
LLC. Kiro is a trademark of Amazon.com, Inc. or its affiliates. OpenCode is a trademark of Anomaly.
Grok is a trademark of SpaceXSI. Muse Code is a trademark of Meta Platforms, Inc. Ottno Terminal
uses these names and icons only to identify which agent runs in a pane. Ottno Terminal and OttnoAI
are not affiliated with, sponsored by, or endorsed by these companies.
