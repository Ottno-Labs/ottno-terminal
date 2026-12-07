#!/bin/bash
# Checks that THIRD_PARTY_NOTICES.md matches Package.resolved and names every license file, and,
# given a built app, that the bundle carries every license and notice file unchanged.
#
# Usage: scripts/check-notices.sh [path/to/OttnoTerminal.app]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NOTICES="$ROOT/THIRD_PARTY_NOTICES.md"
APP="${1:-}"
failures=0
fail() {
    printf 'NOTICES: %s\n' "$1" >&2
    failures=$((failures + 1))
}

lowercase() { tr '[:upper:]' '[:lower:]'; }

# Package table rows look like: | SwiftTerm | `fc9c33a...` | MIT; ... |
table="$(awk -F'|' '
    /^\| Package \|/ { in_table = 1; next }
    in_table && /^\|---/ { next }
    in_table && /^\|/ { gsub(/[ `]/, "", $2); gsub(/[ `]/, "", $3); print $2 " " $3; next }
    in_table { exit }
' "$NOTICES" | lowercase | sort)"
resolved="$(jq -r '.pins[] | "\(.identity) \(.state.version // .state.revision)"' \
    "$ROOT/Package.resolved" | lowercase | sort)"

if [[ -z "$table" ]]; then
    fail "THIRD_PARTY_NOTICES.md has no package table"
fi
while IFS= read -r pin; do
    [[ -z "$pin" ]] && continue
    grep -qxF "$pin" <<<"$table" || fail "Package.resolved pins '$pin', but the notices table doesn't list it"
done <<<"$resolved"
while IFS= read -r row; do
    [[ -z "$row" ]] && continue
    grep -qxF "$row" <<<"$resolved" || fail "the notices table lists '$row', which Package.resolved doesn't pin"
done <<<"$table"

# Every license file is named in the notices, and every named file exists.
for file in "$ROOT"/ThirdPartyLicenses/*; do
    name="ThirdPartyLicenses/$(basename "$file")"
    grep -qF "\`$name\`" "$NOTICES" || fail "$name isn't named in THIRD_PARTY_NOTICES.md"
done
while IFS= read -r name; do
    [[ -f "$ROOT/$name" ]] || fail "THIRD_PARTY_NOTICES.md names $name, which doesn't exist"
done < <(grep -oE 'ThirdPartyLicenses/[A-Za-z0-9._-]+' "$NOTICES" | sort -u)

if [[ -n "$APP" ]]; then
    resources="$APP/Contents/Resources"
    for name in LICENSE NOTICE TRADEMARKS.md THIRD_PARTY_NOTICES.md "$ROOT"/ThirdPartyLicenses/*; do
        name="${name#"$ROOT"/}"
        if [[ ! -f "$resources/$name" ]]; then
            fail "the app bundle is missing $name"
        elif ! cmp -s "$ROOT/$name" "$resources/$name"; then
            fail "the app bundle's $name differs from the repository's"
        fi
    done
    copyright="$(plutil -extract NSHumanReadableCopyright raw "$APP/Contents/Info.plist" 2>/dev/null || true)"
    [[ "$copyright" == *"Copyright 2026 OttnoAI Inc."*"Apache License 2.0"* ]] ||
        fail "Info.plist NSHumanReadableCopyright is '$copyright'"
fi

if [[ $failures -gt 0 ]]; then
    printf '%d notice problem(s) found.\n' "$failures" >&2
    exit 1
fi
printf 'Notices match Package.resolved%s.\n' "${APP:+, and the app bundle has every license file}"
