#!/bin/bash
# Self-test for scripts/check-public-content.sh. The fixtures are written at run time, from
# pieces, so the phrases the check looks for never appear in the repository.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/scripts/check-public-content.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

failures=0
# expect <name> <expected exit status> <required output, or ""> <directory>
expect() {
    local name="$1" status="$2" needle="$3" dir="$4" actual=0
    "$CHECK" "$dir" >"$WORK/out" 2>&1 || actual=$?
    if [[ $actual -ne $status ]]; then
        printf 'FAIL %s: exit %d, expected %d\n' "$name" "$actual" "$status"
        sed 's/^/    /' "$WORK/out"
        failures=$((failures + 1))
    elif [[ -n "$needle" ]] && ! grep -qF -- "$needle" "$WORK/out"; then
        printf 'FAIL %s: output lacks "%s"\n' "$name" "$needle"
        sed 's/^/    /' "$WORK/out"
        failures=$((failures + 1))
    else
        printf 'ok   %s\n' "$name"
    fi
}

clean="$WORK/clean"
mkdir -p "$clean/docs" "$clean/Tests"
printf 'Ottno Terminal is open source. The maintainer reviews every pull request.\n' \
    >"$clean/docs/guide.md"
printf 'let home = "/Users/%s"\n' example >"$clean/Tests/PathTests.swift"
expect "clean files pass" 0 "No internal wording" "$clean"
expect "made-up /Users/ paths under Tests/ are allowed" 0 "" "$clean"

# "+" stands for a space, so this file never contains a phrase whole.
n=0
for phrase in organization+members Private+Repository internal+distribution \
    owner+generally+confirmed github.com/+OttnoAI/ottno-terminal; do
    n=$((n + 1))
    dirty="$WORK/dirty-$n"
    mkdir -p "$dirty/docs"
    text="${phrase/\/+//}"
    text="${text//+/ }"
    printf 'Intro line.\nThis mentions %s here.\n' "$text" >"$dirty/docs/page.md"
    expect "\"${phrase%%+*}…\" fails" 1 "docs/page.md:2:" "$dirty"
done

home="$WORK/home"
mkdir -p "$home/scripts"
printf 'cd /Users/%s/project\n' "jappleseed" >"$home/scripts/run.sh"
expect "a /Users/ path outside Tests/ fails" 1 "scripts/run.sh:1:" "$home"

repo_root="$ROOT"
expect "the repository passes" 0 "No internal wording" "$repo_root"

if [[ $failures -gt 0 ]]; then
    printf '%d check-public-content test(s) failed.\n' "$failures"
    exit 1
fi
printf 'All check-public-content tests passed.\n'
