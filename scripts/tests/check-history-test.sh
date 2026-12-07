#!/bin/bash
# Self-test for scripts/check-dco.sh and scripts/check-root.sh, using commits made in a temporary
# repository.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Keep the contributor's git configuration (signing, hooks, templates) out of the fixtures.
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME='Ada Lovelace' GIT_AUTHOR_EMAIL='ada@example.com'
export GIT_COMMITTER_NAME='Ada Lovelace' GIT_COMMITTER_EMAIL='ada@example.com'

repo="$WORK/repo"
git init -q -b main "$repo"
cd "$repo"
commit() { git commit -q --allow-empty "$@"; }

commit -m 'Public root'
root="$(git rev-parse HEAD)"
git switch -q -c signed
commit -s -m 'Signed by its author'
git switch -q -c unsigned main
commit -m 'Not signed off'
git switch -q -c mismatched main
commit -m 'Signed by someone else' -m 'Signed-off-by: Grace Hopper <grace@example.com>'
git switch -q -c case-insensitive main
commit -m 'Email case differs' -m 'Signed-off-by: Ada Lovelace <Ada@Example.com>'
git switch -q -c not-a-trailer main
commit -m 'Sign-off in the body' -m 'Signed-off-by: Ada Lovelace <ada@example.com>' \
    -m 'A closing paragraph, so the line above is not a trailer.'
git switch -q -c dependabot main
GIT_AUTHOR_NAME='dependabot[bot]' \
    GIT_AUTHOR_EMAIL='49699333+dependabot[bot]@users.noreply.github.com' \
    commit -m 'Bump a dependency'
git switch -q -c merged signed
git merge -q --no-ff --no-edit -m 'Unsigned merge' unsigned
git switch -q --orphan other-root
commit -s -m 'Another history'
git switch -q -c joined signed
git merge -q --no-edit --allow-unrelated-histories -s ours -m 'Join histories' other-root

failures=0
# expect <name> <expected exit status> <required output, or ""> -- <command...>
expect() {
    local name="$1" status="$2" needle="$3" actual=0
    shift 4
    "$@" >"$WORK/out" 2>&1 || actual=$?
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

dco="$ROOT/scripts/check-dco.sh"
expect "a commit signed off by its author passes" 0 "All 1 commit(s)" -- "$dco" main signed
expect "an unsigned commit fails" 1 "needs \"Signed-off-by: Ada Lovelace <ada@example.com>\"" -- \
    "$dco" main unsigned
expect "a sign-off by someone other than the author fails" 1 "Signed by someone else" -- \
    "$dco" main mismatched
expect "the sign-off email is compared without case" 0 "" -- "$dco" main case-insensitive
expect "a sign-off outside the trailers fails" 1 "Sign-off in the body" -- \
    "$dco" main not-a-trailer
expect "merge commits are skipped, their parents are not" 1 "1 of 2 commit(s)" -- \
    "$dco" main merged
expect "Dependabot's commits are skipped in its own pull request" 0 \
    "1 Dependabot commit(s) skipped" -- env PR_AUTHOR='dependabot[bot]' "$dco" main dependabot
expect "Dependabot's address in someone else's pull request needs a sign-off" 1 \
    "Bump a dependency" -- env PR_AUTHOR='mallory' "$dco" main dependabot
expect "Dependabot's address outside a pull request needs a sign-off" 1 "Bump a dependency" -- \
    env -u PR_AUTHOR "$dco" main dependabot
git switch -q unsigned
commit --amend -s --no-edit
expect "an unsigned commit passes after --amend -s" 0 "" -- "$dco" main unsigned

check_root="$ROOT/scripts/check-root.sh"
expect "a branch from the public root passes" 0 "History starts from the public root" -- \
    env PUBLIC_ROOT_COMMIT="$root" "$check_root" signed
expect "a branch with a different root fails" 1 "not from the public root $root" -- \
    env PUBLIC_ROOT_COMMIT="$root" "$check_root" other-root
expect "a branch that merges another history fails" 1 "not from the public root" -- \
    env PUBLIC_ROOT_COMMIT="$root" "$check_root" joined
expect "without PUBLIC_ROOT_COMMIT, the base's root is used" 0 "using the base branch root" -- \
    env -u PUBLIC_ROOT_COMMIT "$check_root" --base main signed
expect "without PUBLIC_ROOT_COMMIT, a different root still fails" 1 "not from the public root" -- \
    env -u PUBLIC_ROOT_COMMIT "$check_root" --base main other-root
expect "with neither, the check refuses to guess" 2 "Set PUBLIC_ROOT_COMMIT" -- \
    env -u PUBLIC_ROOT_COMMIT "$check_root" signed

if [[ $failures -gt 0 ]]; then
    printf '%d history check test(s) failed.\n' "$failures"
    exit 1
fi
printf 'All history check tests passed.\n'
