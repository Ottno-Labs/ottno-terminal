#!/bin/bash
# Checks that a branch's history starts from the public repository's first commit, so work based
# on any other copy of the code can't be merged.
#
# Usage: scripts/check-root.sh [--base <rev>] [<head>]
# The expected root is $PUBLIC_ROOT_COMMIT, which CI reads from the repository variable of the same
# name. If it isn't set, the root of --base (the pull request's base) is used instead.
set -euo pipefail

base=""
head="HEAD"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --base) base="$2"; shift 2 ;;
        *) head="$1"; shift ;;
    esac
done

expected="${PUBLIC_ROOT_COMMIT:-}"
if [[ -z "$expected" ]]; then
    if [[ -z "$base" ]]; then
        printf 'Set PUBLIC_ROOT_COMMIT or pass --base <rev>.\n' >&2
        exit 2
    fi
    expected="$(git rev-list --max-parents=0 "$base")"
    if [[ "$(printf '%s\n' "$expected" | wc -l | tr -d ' ')" != 1 ]]; then
        printf 'The base %s has more than one root commit.\n' "$base" >&2
        exit 2
    fi
    printf 'PUBLIC_ROOT_COMMIT is not set; using the base branch root %s.\n' "$expected"
fi

roots="$(git rev-list --max-parents=0 "$head")"
if [[ "$roots" != "$expected" ]]; then
    printf 'ROOT: %s starts from %s, not from the public root %s.\n' "$head" \
        "$(printf '%s' "$roots" | tr '\n' ' ' | sed 's/ $//')" "$expected" >&2
    printf 'Base your branch on a fresh clone of the public repository; see CONTRIBUTING.md.\n' >&2
    exit 1
fi
printf 'History starts from the public root %s.\n' "$expected"
