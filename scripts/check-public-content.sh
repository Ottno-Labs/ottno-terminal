#!/bin/bash
# Fails if wording meant for a private audience, or a real home-folder path, appears in the
# repository. Test files under Tests/ may use made-up /Users/ paths.
#
# Usage: scripts/check-public-content.sh [DIR]
# DIR defaults to the repository root, where only tracked files are scanned.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$(cd "${1:-$ROOT}" && pwd)"

# Written as patterns so that searching the repository for the phrases themselves finds nothing.
PHRASES='organization[[:space:]]+members|private[[:space:]]+repository|internal[[:space:]]+distribution|owner[[:space:]]+generally[[:space:]]+confirmed|github[.]com/OttnoAI'
HOME_PATH='/Users/[A-Za-z0-9._-]+'

if [[ "$DIR" == "$ROOT" ]] && git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    files="$(git -C "$ROOT" ls-files)"
else
    files="$(cd "$DIR" && find . -type f | sed 's|^\./||' | sort)"
fi

failures=0
while IFS= read -r file; do
    [[ -z "$file" || ! -f "$DIR/$file" ]] && continue
    while IFS= read -r match; do
        printf 'PUBLIC: %s:%s\n' "$file" "$match" >&2
        failures=$((failures + 1))
    done < <(grep -n -i -I -E "$PHRASES" "$DIR/$file" | cut -c1-160 || true)
    [[ "$file" == Tests/* ]] && continue
    while IFS= read -r match; do
        printf 'PUBLIC: %s:%s (home-folder path)\n' "$file" "$match" >&2
        failures=$((failures + 1))
    done < <(grep -n -I -E "$HOME_PATH" "$DIR/$file" | cut -c1-160 || true)
done <<<"$files"

if [[ $failures -gt 0 ]]; then
    printf '%d line(s) need rewording for a public audience.\n' "$failures" >&2
    exit 1
fi
printf 'No internal wording or home-folder paths found.\n'
