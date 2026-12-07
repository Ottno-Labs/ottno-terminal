#!/bin/bash
# Self-test for scripts/install.sh: installs with a custom bundle identifier into a temporary
# folder, and checks the refusals that protect an existing app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
apps="$WORK/Applications"
app="$apps/Ottno Terminal.app"
failures=0
fail() {
    printf 'FAIL %s\n' "$1"
    failures=$((failures + 1))
}

if OTTNO_BUNDLE_ID='com.example.term; rm' OTTNO_INSTALL_DIR="$apps" \
    "$ROOT/scripts/install.sh" >"$WORK/out" 2>&1; then
    fail "an invalid bundle identifier was accepted"
elif ! grep -qF 'Invalid bundle identifier' "$WORK/out" || [[ -e "$app" ]]; then
    fail "an invalid bundle identifier wasn't reported, or something was installed"
else
    printf 'ok   an invalid bundle identifier is rejected before building\n'
fi

OTTNO_BUNDLE_ID=com.example.term OTTNO_INSTALL_DIR="$apps" "$ROOT/scripts/install.sh" >"$WORK/out" 2>&1 ||
    { cat "$WORK/out"; fail "install with a custom identifier"; }
plist="$app/Contents/Info.plist"
if [[ "$(plutil -extract CFBundleIdentifier raw "$plist" 2>/dev/null)" == com.example.term &&
    "$(plutil -extract CFBundleName raw "$plist")" == 'Ottno Terminal' ]] &&
    codesign --verify --deep --strict "$app"; then
    printf 'ok   installs com.example.term into %s\n' "${apps#"$WORK"/}"
else
    fail "the installed app doesn't have the custom identifier and a valid signature"
fi

if OTTNO_INSTALL_DIR="$apps" "$ROOT/scripts/install.sh" >"$WORK/out" 2>&1; then
    fail "an app with a different identifier was replaced"
elif grep -qF 'Refusing to replace a different application' "$WORK/out"; then
    printf 'ok   refuses to replace an app with a different identifier\n'
else
    cat "$WORK/out"
    fail "the refusal wasn't reported"
fi

if OTTNO_BUNDLE_ID=com.example.term OTTNO_INSTALL_DIR="$apps" \
    "$ROOT/scripts/install.sh" >"$WORK/out" 2>&1 &&
    [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == com.example.term ]]; then
    printf 'ok   reinstalling with the same identifier updates the app\n'
else
    cat "$WORK/out"
    fail "reinstall with the same identifier"
fi

if [[ $failures -gt 0 ]]; then
    printf '%d install test(s) failed.\n' "$failures"
    exit 1
fi
printf 'All install tests passed.\n'
