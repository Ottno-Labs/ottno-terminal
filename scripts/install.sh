#!/bin/bash
set -euo pipefail

# OTTNO_BUNDLE_ID lets a fork install under its own identifier; OTTNO_INSTALL_DIR changes the
# destination folder (default ~/Applications).
root="$(cd "$(dirname "$0")/.." && pwd)"
apps="${OTTNO_INSTALL_DIR:-$HOME/Applications}"
target="$apps/Ottno Terminal.app"
id="${OTTNO_BUNDLE_ID:-ai.ottno.terminal}"

if [[ ! "$id" =~ ^[A-Za-z0-9.-]+$ ]]; then
    printf 'Invalid bundle identifier: %s\n' "$id" >&2
    exit 1
fi

mkdir -p "$apps"
if [[ -L "$target" ]] || { [[ -e "$target" ]] &&
    [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" != "$id" ]]; }; then
    printf 'Refusing to replace a different application: %s\n' "$target" >&2
    exit 1
fi

"$root/scripts/build-app.sh"
stage="$(mktemp -d "$apps/.ottno-install.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Ottno Terminal.app"
ditto "$root/.build/OttnoTerminal.app" "$app"
plist="$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "$id" "$plist"
plutil -replace CFBundleName -string 'Ottno Terminal' "$plist"
plutil -replace CFBundleDisplayName -string 'Ottno Terminal' "$plist"
codesign --force --deep --options runtime --sign - "$app"
codesign --verify --deep --strict "$app"

# Publish the verified bundle in one rename; never merge it into an old .app.
swift - "$app" "$target" <<'SWIFT'
import Darwin
import Foundation
let source = CommandLine.arguments[1], target = CommandLine.arguments[2]
let flag = FileManager.default.fileExists(atPath: target) ? RENAME_SWAP : RENAME_EXCL
guard renamex_np(source, target, UInt32(flag)) == 0 else {
    perror("Could not install Ottno Terminal")
    exit(1)
}
SWIFT
printf 'Installed %s\n' "$target"
