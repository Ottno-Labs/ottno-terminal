# 0005 — SwiftTerm PTY descriptor isolation

Date: 2026-11-22

## Decision

Pin SwiftTerm to upstream commit `fc9c33a9e9fb3a9eb3db57b3fada7b959fc332f9`, which includes
[SwiftTerm PR 842](https://github.com/migueldeicaza/SwiftTerm/pull/842). It checks close-on-exec
setup on the PTY primary before publishing it. The previous 1.99.3 pin left the primary without
that flag: a local serial-spawn probe found the first PTY primary in the second child.

The pin is an unreleased revision, 28 upstream commits after 1.99.3, not a tagged release. It
includes other upstream changes and requires the same build, tests, and runtime validation as any
dependency update. Reassess the pin when a tagged release containing the fix becomes available.

## Verification and limitations

The focused serial-spawn regression test checks the primary's close-on-exec flag and uses `lsof`
to verify that a second disposable child did not inherit that descriptor. SwiftTerm still has a
non-atomic interval between `forkpty` and setting the flag, as noted in the upstream PR. The app
starts panes serially on the main queue, but this does not protect against unrelated concurrent
process creation elsewhere in the process. Do not treat this change as proof of isolation across
arbitrary concurrent forks.

`PaneSession` also cancels a queued start when the session is closed or released, preventing a
shell from starting after its pane has gone away. Focused tests cover both cases. An offscreen
test starts `/bin/sleep` directly in each of 16 session views, terminates the sessions, and checks
that SwiftTerm reports their children reaped. Another offscreen test starts 16 interactive `zsh -f`
sessions with foreground `sleep` jobs, then terminates and releases them; all 32 probed PIDs
disappear. In a separate filtered offscreen probe of 16 sessions with direct `/bin/sleep` children,
`lsof` counted 0 PTY master descriptors before startup, 32 during execution, and 0 one second after
termination and release. This one count is not proof against all descriptor leaks. These checks do
not exercise normal login-shell startup or an app window.

Directory validation also checks search permission, not just readability: a readable directory
without search permission cannot be used as a child process's working directory. This is a
preflight check, not a guarantee: permissions can change before SwiftTerm's child calls `chdir`,
and SwiftTerm does not report a failed `chdir`.

The broader PTY spike was closed after the maintainer confirmed verification on 2026-11-23.
Detailed live comparison and teardown results were not recorded here.

## Session follow-up

Pane launches now inherit the app's environment, including locale and SSH-agent settings, while
setting Ottno's terminal identity and the selected `PWD`. An inherited terminal session ID and
`OLDPWD` are removed. A controlled login-zsh PTY test verifies the login flag, a temporary
`.zprofile`, inherited variables, and the initial directory. This is not a comparison with
Terminal.app; its earlier Computer Use access refusal remains unresolved.

Local OSC 7 file URLs are decoded before validating the reported directory; remote hosts and
non-file URLs are ignored. When creating a pane, the app also checks the foreground process
group leader's current directory and then the shell's directory with `proc_pidinfo`, falling back
to the last validated directory if neither is available. The process-group leader is checked
against the shell's session, but it may have exited or may not represent every process in a
pipeline. An offscreen interactive `zsh -f` test exercises a directory change, a foreground
child in a different directory, and return to the shell without relying on OSC 7.

Closing a window terminates its pane sessions and cancels queued starts. A clean shell exit closes
its pane; a failed or signaled exit leaves its output and a notice visible. Automated AppKit
tests cover the window close and shell-exit behavior. These tests are not a live-app teardown or
descriptor-leak measurement.
