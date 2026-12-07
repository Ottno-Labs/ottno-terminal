# Building and installing

Ottno Terminal is distributed as source. You build it on your own Mac; there are no signed or
notarized downloads.

## Requirements

- An Apple Silicon Mac with macOS 26 or later
- Swift 6.2 or later, from Xcode or the Command Line Tools
- Network access the first time you build, so SwiftPM can fetch the pinned dependencies in
  `Package.resolved`. The app itself never uses the network.

## Command Line Tools or Xcode

Either works:

- **Command Line Tools only** (`xcode-select --install`). This is the setup the project is
  developed with. `swift test` may fail with "plugin for module 'TestingMacros' not found"; point
  the compiler at the Swift Testing plugin that ships with the tools:

  ```sh
  swift test -Xswiftc -plugin-path \
      -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
  ```

  SwiftUI's `@State` macro also needs Xcode, which is why the code uses `LocalState` instead
  (see [CONTRIBUTING.md](../CONTRIBUTING.md)).
- **Xcode.** Select it with `sudo xcode-select -s /Applications/Xcode.app` if you have both.
  `swift test` works without the extra flags. CI uses Xcode on GitHub's `macos-26` runner.

`swift --version` and `xcode-select -p` show which toolchain is active.

## Build and run

```sh
git clone https://github.com/Ottno-Labs/ottno-terminal.git
cd ottno-terminal
scripts/run.sh
```

`scripts/run.sh` runs `scripts/build-app.sh` and opens **Ottno Terminal (Dev)**. The build script
compiles a debug build, assembles `.build/OttnoTerminal.app` with the app icon, license files,
and third-party notices, signs it ad hoc, and verifies the signature. It assembles the bundle in
`.build/app-staging` and replaces the app only after verification, so an interrupted build can't
leave a broken app behind.

Each checkout's development build gets its own bundle identifier, derived from the checkout's
path, so it keeps its own preferences and never touches an installed copy.

## Install

```sh
scripts/install.sh
```

This builds the app, gives a copy the installed identity (bundle identifier `ai.ottno.terminal`,
name **Ottno Terminal**), signs and verifies it, and moves it into
`~/Applications/Ottno Terminal.app` in one step. It refuses to replace an app with a different
bundle identifier. Running it again updates the app without changing your preferences or
quitting a running copy; quit and reopen the app to use the update.

## Build settings

| Variable | Used by | Default | Purpose |
|---|---|---|---|
| `OTTNO_BUNDLE_ID` | `build-app.sh`, `install.sh` | development: per-checkout ID; install: `ai.ottno.terminal` | The bundle identifier. Letters, digits, `.` and `-` only. |
| `OTTNO_VERSION` | `build-app.sh` | `0.1.0` | `CFBundleShortVersionString`, as two or three numbers. |
| `OTTNO_INSTALL_DIR` | `install.sh` | `~/Applications` | Where the app is installed. |

If you build a fork for other people, give it its own identifier so it doesn't share preferences
and macOS permissions with official builds:

```sh
OTTNO_BUNDLE_ID=com.example.term scripts/install.sh
```

## Gatekeeper and ad-hoc signing

Builds are signed ad hoc, not with a Developer ID, and they aren't notarized. An app you build on
your Mac opens normally there, because macOS doesn't quarantine files you create yourself.

If you copy the app to another Mac by downloading it, by AirDrop, or by email, macOS quarantines
it, and Gatekeeper may refuse to open it or ask you to approve it in System Settings > Privacy &
Security. Build from source on each Mac instead. Don't turn off Gatekeeper or other security
settings to run it; see [Apple's guidance on opening apps](https://support.apple.com/en-us/102445).
Managed Macs may block such apps entirely.

## Checks

The [development guide](development.md) lists the tests and checks CI runs, and the
[QA checklist](qa.md) covers what needs a person on a Mac.
