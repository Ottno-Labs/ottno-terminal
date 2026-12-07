# 0002 — CLT-only toolchain spike

Date: 2026-11-22

## Result

SwiftTerm 1.99.3 builds with the installed Command Line Tools, and Swift Testing runs successfully.
The app bundle can be assembled and ad-hoc signed with the hardened runtime. A second build exposed
read-only resources left by the first signature; `build-app.sh` now force-replaces its generated
files and has passed two consecutive build/sign cycles.

The GitHub-hosted ARM64 `macos-26` runner also builds and tests the project with Swift 6.2. That run
found that SwiftPM treats `main.swift` as top-level entry code, which conflicts with the `@main`
type; renaming the file to `OttnoTerminalApp.swift` fixed the hosted build.

## Verification

- Local Swift 6.4.2 / Command Line Tools: `swift build`, 9 Swift Testing tests, strict formatting.
- `scripts/build-app.sh` twice; plist validation, hardened-runtime ad-hoc signature verification,
  and bundled-license comparison passed.
- Hosted macOS 26 ARM64 CI: build, tests, and lint passed on the PR head and after merge.
- The maintainer confirmed that the locally built app opens and its login shell works; this
  runtime check was done by hand, not automated.
- The toolchain emits nonfatal linker search-path warnings because the test Mac has the Command
  Line Tools but no full Xcode installation.

The earlier automated launch attempt was blocked by the Computer Use focus guard; no shell or
other UI workaround was used.
