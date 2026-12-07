# Contributing to Ottno Terminal

Bug reports, ideas, documentation fixes, and code are all welcome. Please follow the
[code of conduct](CODE_OF_CONDUCT.md).

- **Bugs and feature requests:** open an issue with one of the forms.
- **Questions and ideas:** start a
  [discussion](https://github.com/Ottno-Labs/ottno-terminal/discussions).
- **Security problems:** don't open an issue; see [SECURITY.md](SECURITY.md).

For a larger change, open an issue or discussion first so the approach can be agreed before you
write the code.

## Work from a fresh clone

Clone the public repository, or your fork of it, and branch from `main`:

```sh
git clone https://github.com/Ottno-Labs/ottno-terminal.git
cd ottno-terminal
git switch -c my-change
```

Don't start from another copy of the source, such as an archive or an older checkout. CI rejects
pull requests whose history doesn't start from the public repository's first commit.

## Toolchain

You need an Apple Silicon Mac with macOS 26 or later and Swift 6.2 or later. Xcode works, and so
do the Command Line Tools alone (`xcode-select --install`).

```sh
swift build
swift test
swift format lint --recursive --strict Sources Tests Package.swift scripts/make-app-icon.swift
scripts/run.sh
```

`scripts/run.sh` builds and opens **Ottno Terminal (Dev)**, which has its own bundle identifier
and preferences, so it doesn't affect an installed copy.

With only the Command Line Tools, `swift test` can fail with "plugin for module 'TestingMacros'
not found". Point the compiler at the Swift Testing plugin that ships with them:

```sh
swift test -Xswiftc -plugin-path \
    -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

The [development guide](docs/development.md) lists every check CI runs.

## Rules the code follows

- **No networking.** The app makes no network connections of its own. Don't add `URLSession`,
  sockets, DNS lookups, Network.framework, WebKit, or similar APIs. `scripts/check-no-network.sh`
  fails CI if the sources or the built binary use them. If you think an exception is needed, raise
  it in an issue first; an accepted exception goes in `scripts/no-network-allowlist.txt` with its
  reason.
- **`LocalState`, not `@State`.** With only the Command Line Tools, SwiftUI's `@State` macro
  doesn't compile, because its plugin ships with Xcode. Use `LocalState`
  (`Sources/OttnoTerminal/LocalState.swift`) for view-local state; see
  [decision 0007](docs/decisions/0007-pane-navigator.md).
- **Tests don't touch your setup.** Create windows with `TerminalWindowController.forTesting()`
  and app delegates with `AppDelegate.forTesting()`, so their shells use a temporary home instead
  of your shell profile. Never change system settings, default handlers, or secure input from a
  test.
- **Format.** `swift format lint --strict` must pass. `swift format --in-place --recursive
  Sources Tests` fixes most problems.
- **Docs and notices.** Update the documentation a change affects. A new dependency or bundled
  asset needs its license in `ThirdPartyLicenses/` and a row in
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md); `scripts/check-notices.sh` checks this.

## Sign off your commits

Every commit needs a `Signed-off-by:` line that matches its author. It certifies the
[Developer Certificate of Origin](https://developercertificate.org): that you wrote the change or
have the right to submit it under the project's license. Add it with `-s`:

```sh
git commit -s -m "Describe the change"
```

To fix the last commit, run `git commit --amend -s --no-edit`. To fix every commit on your
branch, run `git rebase --signoff main`. Then push again; CI's **DCO** check fails until every
commit is signed off.

## Pull requests

1. Push your branch and open a pull request against `main`. Fill in the template.
2. CI runs the build, tests, lint, app bundle, no-network, DCO, and public-root checks. On a first
   contribution, CI waits until the maintainer approves the run.
3. [CODEOWNERS](.github/CODEOWNERS) assigns every file to the maintainer, @drmikeortiz. A pull
   request merges after the maintainer approves its latest push, every conversation is resolved,
   all checks pass, and the branch is up to date with `main`.
4. Pull requests are squash-merged, so `main` gets one commit per pull request.

Nobody can push to `main` directly.

## Bundle identifiers for forks

The installed app uses `ai.ottno.terminal`, and each checkout's development build uses its own
identifier. If you build a fork for other people, give it its own identifier so it doesn't share
preferences and macOS permissions with official builds:

```sh
OTTNO_BUNDLE_ID=com.example.terminal scripts/install.sh
```

[TRADEMARKS.md](TRADEMARKS.md) explains how forks can use the Ottno name and logo.

## License

By contributing, you agree that your contributions are licensed under the
[Apache License 2.0](LICENSE).
