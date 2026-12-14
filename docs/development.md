# Development

## Toolchain

Use the macOS Command Line Tools with SwiftPM. The project is intended to build with `swift build`,
test with Swift Testing via `swift test`, and format-check with
`swift format lint --recursive --strict Sources Tests Package.swift`.

## Package targets

- `TileLayout`: pure layout reducer and frame calculations.
- `Workspace`: pane identity, numbering, focus, undo state, and operator pane labels.
- `PaneNavigator`: AppKit-free agent status model, the agent adapters and their contract
  ([agent support](agents.md)), untrusted-text sanitizing, session-file readers and the process
  inspection some of them use (a process's open file paths, parent process ID, and start time,
  read with libproc), git branch lookup, and the sidebar's ordering and summary rules.
- `TerminalKit`: SwiftTerm integration and process/session lifecycle.
- `ThemeKit`: AppKit theme and profile support.
- `OttnoTerminal`: native application, including the window shell and the SwiftUI navigator.
- `layout-lab`: deterministic, command-line layout inspection tool.

The navigator is SwiftUI hosted in an `NSSplitViewController` item. With only the Command Line
Tools, `@State` does not compile because its macro plugin ships with Xcode, so the navigator uses
`LocalState`; see [decision 0007](decisions/0007-pane-navigator.md).

## Pane sessions

The [QA checklist](qa.md) lists the native behavior that automated tests can't check.

New panes inherit the focused local process's working directory when it can be inspected;
otherwise they use the last validated local directory. Local OSC 7 file URLs also update that
directory, while remote or inaccessible reports are ignored. Login shells inherit the app's
environment with Ottno's terminal identity. Closing a window terminates its sessions. A shell
that exits successfully closes its pane; a failed or signaled shell leaves its output visible.

Closing a pane or window, or quitting the app, asks for confirmation when another live process
is found in a shell's session, including foreground and background jobs, or when the shell has
been replaced with another executable. If process inspection fails, the app confirms
conservatively. The check is a point-in-time snapshot: detached processes in another session
and processes started concurrently with closing cannot be reliably identified. Pane and window
confirmations use window sheets; quitting uses an app-level alert.

Reopening a closed pane starts a fresh shell in its last known local directory; it does not
restore the prior process or terminal output. Close history belongs to each window and is lost
when the last pane closes that window.

Each launch opens one window with a fresh login shell in one pane. Previous window and pane
arrangements, folder paths, labels, output, processes, and connections are not restored. Any
window state saved by an earlier version remains untouched in local preferences.
macOS application-state saving and restoration are also disabled, and terminal windows do not
participate in native window restoration.

Command completion notifications are off by default. The app menu or Notifications Settings can
enable them and ask macOS for permission only when selected. While enabled, the app samples local
shell process groups about once per second and notifies when a group observed for at least 10
seconds finishes while the app is in the background. Directly opened command files and SSH
sessions use their process lifetime. The notification contains no command text, output, folder, or
exit status. Several completions observed together are combined. Disabling the feature stops
monitoring; macOS notification permissions are managed separately in System Settings.

This is best-effort process observation: shell builtins, detached processes, remote commands, jobs
sharing the shell's process group, and jobs too short to sample separately may not be detected.
No shell startup files are modified. Inspection or delivery failures turn the feature off and are
reported in the app. Tests use injected notification services.

The Edit menu provides Copy, Paste, Select All, and Find (`⌘F`, `⌘G`, `⇧⌘G`, `⌘E`) through the
focused terminal. Pasting multiple lines requests confirmation without displaying clipboard
contents; the confirmed operation uses the captured text even if the clipboard changes while the
sheet is open. SwiftTerm applies its terminal paste encoding and bracketed-paste mode. New panes
retain 10,000 scrollback lines by default (configurable in General Settings) and disable DECRQCRA
rectangular checksum readback.

Dragging local files or folders onto a terminal pane focuses that pane and pastes their
POSIX-shell-quoted paths, separated by spaces, through the same terminal paste encoding. Remote
file URLs and paths containing control characters are rejected rather than changed or pasted
partially. This does not press Return or change the clipboard.

Terminal-originated OSC 52 clipboard reads are denied. Writes are disabled by default; the
app menu can enable them for the current window after a warning, and disabling them takes
effect immediately. Permission is not saved and ends when the window closes. OSC 52 writes
require valid UTF-8. Title-report queries receive no reply. SwiftTerm checks links before
opening them; the remaining SSH, signing, and release safeguards are tracked separately.

Secure Keyboard Entry is off by default and can be enabled in the app menu or Keyboard Settings.
Its checked preference persists across launches, but macOS secure event input is engaged only while
an Ottno terminal pane has keyboard focus in the active app. It is released when focus leaves the
terminal, the app becomes inactive, or the app quits. Secure input can interfere with keyboard
interception, including some accessibility and shortcut utilities; turn it off when it is not
needed. System-call failures are logged and reported, and a failed enable does not leave the
setting checked. A failed disable may leave secure input active until a later retry or process
exit. Tests inject system calls and do not change secure input on the test machine.

Terminal text and pane headers follow the system light or dark appearance. A profile with its
own background switches the window chrome to match it, light or dark, as Terminal.app does;
translucent windows put the system title bar material behind the title. The View menu
offers the standard font panel, font-size shortcuts, and an opt-in translucent background for
the current window. Terminal fonts must be monospaced and 10–72 points; new and reopened
panes inherit the window's current font. Manual font and transparency changes are per-window.
Imported profiles can be saved and selected as described in [profile import](profiles.md).
Translucency is opaque by default and temporarily yields to the system's Reduce Transparency
setting.

The [keyboard shortcut audit](keyboard-shortcuts.md) lists the current menu shortcuts and their
known Terminal.app and system differences. Pane focus behavior is documented in [tile layout](layout.md).
When the next pane would make the grid too small, it opens in another window and
the app requests an accessibility announcement.

The app's Settings window opens with Command-comma and remembers its last selected section across
its sidebar categories: General, Appearance, Keyboard, Notifications, Accessibility, and
Navigator. Appearance Settings also configures the terminal cursor style, Keyboard Settings
configures Option-as-Meta behavior (`All keys`, `Functional keys only`, or `Compose characters`),
and Notifications Settings controls the 11 bundled local audio cues (`Resources/Sounds/`),
category filters, focus-aware subtle cue muting, terminal bell style, and sound previews.

Accessibility Settings can request announcements of recent output from the focused pane. It is
off by default. When enabled, announcement requests are made only while that pane has keyboard
focus in the active app's key window. The app batches
changes and limits announcement length; very fast output, terminal redraws, buffer switches, or
resizing can omit content, and redraws can repeat previously displayed text. It does not replay
the existing screen merely when focus changes. App-generated exit and unavailable-folder notices
are included when they occur under the same focus conditions.

Separately, each terminal exposes its visible text and active selected text to accessibility
clients even when announcements are off or the pane is unfocused. Selected text can include
scrollback, and all of this text may be sensitive. The text area exposes read-only UTF-16
character and line queries and a best-effort insertion point. It does not expose a selection
range while a selection is active, or permit accessibility-driven selection. Selection state
and content are sampled separately and can race with output.

## Finder, Dock, and external requests

The Finder service **New Ottno Terminal at Folder** opens one selected, accessible local folder
in a new window. The Dock menu offers **New Window**. macOS may require installing the app in
Applications and refreshing Services before the Finder service appears.

The app advertises `.command` and `ssh://` support without changing the user's preferred handlers.
Opening either requires confirmation. A `.command` file must be local and executable, with a
valid interpreter; it runs as a process in a new window, not as interpolated shell text. SSH URLs
may contain a host, optional user and port, but not a password, query, fragment, or remote command.
ASCII host names and IPv6 literals are supported; IPv6 zone identifiers are not. The system SSH
client receives validated arguments directly and may display its own host-key or authentication
prompts. The app does not initiate a connection until the user confirms. Command and SSH panes
keep their output visible after the process exits.

The bundle explains access to Desktop, Documents, Downloads, network volumes, and removable
volumes when macOS asks for it. It does not request Automation permission or change system privacy
settings. Automated tests do not alter default handlers or connect to SSH.

## Local checks

```sh
swift package resolve
swift build
swift test
swift format lint --recursive --strict Sources Tests Package.swift scripts/make-app-icon.swift
swift run layout-lab
scripts/build-app.sh
scripts/check-notices.sh .build/OttnoTerminal.app
scripts/tests/check-no-network-test.sh
scripts/check-no-network.sh
scripts/tests/install-test.sh
scripts/tests/check-history-test.sh
scripts/check-dco.sh origin/main HEAD
scripts/tests/check-public-content-test.sh
scripts/check-public-content.sh
```

Tests never run your own shell profile. Windows and app delegates in tests come from
`TerminalWindowController.forTesting()` and `AppDelegate.forTesting()` in
`Tests/OttnoTerminalTests/TestShell.swift`, whose shells get a temporary `HOME` and `ZDOTDIR` with
empty zsh startup files, and whose preferences go to the `ai.ottno.terminal.tests` domain. Use
them, or pass `TestShell.environment()` to a `PaneSession` that starts a login shell.
`scripts/tests/install-test.sh` installs with a custom `OTTNO_BUNDLE_ID` into a temporary folder.

With only the Command Line Tools installed (no Xcode), `swift test` may fail with "plugin for
module 'TestingMacros' not found". Point the compiler at the bundled Swift Testing plugin:

```sh
swift test -Xswiftc -plugin-path \
    -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

`scripts/build-app.sh` assembles and signs the bundle in `.build/app-staging` and replaces
`.build/OttnoTerminal.app` only after signature verification, so an interrupted build can't leave
a truncated executable that macOS refuses to launch.

## Continuous integration

`.github/workflows/ci.yml` runs for every pull request, pushes to `main`, and manual dispatch. It
uses the GitHub-hosted ARM64 `macos-26` runner, read-only repository permissions, and cancellation
for superseded runs. It selects Xcode 26.6, the image's default, by path through `DEVELOPER_DIR`
and prints the Xcode and Swift versions, so an image update can't change the toolchain silently.
Actions are pinned to commit SHAs with the version in a comment, which Dependabot keeps current,
and every job has a time limit. Each run executes `swift build`, `swift test`, strict recursive
`swift format lint`, the ad-hoc-signed app bundle build and verification, and
`scripts/check-notices.sh`, which fails if `THIRD_PARTY_NOTICES.md` doesn't match
`Package.resolved` or the bundle lacks a license file; there are no path filters, so
documentation-only changes are checked too. `scripts/check-public-content.sh` fails on wording
written for a private audience and on home-folder paths (`/Users/<name>`) outside `Tests/`; its
self-test writes its fixtures at run time so the phrases never appear in the repository.

`.github/workflows/history.yml` runs two more checks on every pull request, on Linux, with the
full history fetched and a read-only token. **DCO** (`scripts/check-dco.sh <base> <head>`) fails
unless each non-merge commit has a `Signed-off-by:` trailer matching its author. Dependabot can't
sign off, so its commits are skipped, but only in pull requests Dependabot opened; the workflow
passes the pull request's author as `PR_AUTHOR`. **Public root** (`scripts/check-root.sh`) fails
unless the branch's only root commit is the public repository's first commit, read from the
`PUBLIC_ROOT_COMMIT` repository variable, or the base branch's root when that isn't set.
`scripts/tests/check-history-test.sh` tests both against commits made in a temporary repository.

A separate **No network** job builds the app and runs `scripts/check-no-network.sh` after its
self-test. The check fails if `Sources/` or the SwiftTerm sources pinned in `Package.resolved`
use URL loading, sockets, DNS lookups, CFNetwork, CFSocket or CFStream, Network.framework, or
WebKit, or if the built `OttnoTerminal` binary imports such symbols (`nm -u`). An exception goes
in `scripts/no-network-allowlist.txt` with a reason; the list is empty. The check can't see code
loaded at run time, so review covers that.

The bundle build generates a `.icns` with the white Ottno mark and a cursor on a dark tile using
AppKit and `iconutil`. The generated iconset and app live under `.build/`. The icon is a
nonlayered bitmap; it does not provide Icon Composer appearance variants.

See the [QA checklist](qa.md) for native verification that automated tests do not establish, and
the [build guide](building.md) for installing, build settings, and Gatekeeper.

Every change to `main` goes through a pull request that the maintainer approves; see
[CONTRIBUTING.md](../CONTRIBUTING.md).
