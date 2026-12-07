#!/bin/bash
# Checks that every non-merge commit in <base>..<head> has a Developer Certificate of Origin
# sign-off from its author: a `Signed-off-by: Name <email>` line matching the commit's author.
# See CONTRIBUTING.md and https://developercertificate.org.
#
# Dependabot can't sign off, so its commits are skipped, but only in a pull request that
# Dependabot opened: CI sets $PR_AUTHOR to the pull request author's login. Anyone can set
# Dependabot's address as their commit author, so the address alone isn't enough.
#
# Usage: [PR_AUTHOR=<login>] scripts/check-dco.sh <base> <head>
set -euo pipefail

if [[ $# -ne 2 ]]; then
    printf 'Usage: %s <base> <head>\n' "$0" >&2
    exit 2
fi
base="$1"
head="$2"
lowercase() { tr '[:upper:]' '[:lower:]'; }

commits="$(git rev-list --no-merges --reverse "$base..$head")"
DEPENDABOT='49699333+dependabot[bot]@users.noreply.github.com'
checked=0
skipped=0
failures=0
while IFS= read -r commit; do
    [[ -z "$commit" ]] && continue
    name="$(git log -1 --format='%an' "$commit")"
    author_email="$(git log -1 --format='%ae' "$commit")"
    if [[ "${PR_AUTHOR:-}" == 'dependabot[bot]' && "$author_email" == "$DEPENDABOT" ]]; then
        skipped=$((skipped + 1))
        continue
    fi
    checked=$((checked + 1))
    email="$(printf '%s' "$author_email" | lowercase)"
    expected="Signed-off-by: $name <$author_email>"
    found=0
    while IFS= read -r value; do
        value_name="${value% <*}"
        value_email="$(printf '%s' "${value##*<}" | tr -d '>' | lowercase)"
        if [[ "$value_name" == "$name" && "$value_email" == "$email" ]]; then
            found=1
        fi
    done < <(git log -1 --format='%(trailers:key=Signed-off-by,valueonly,unfold)' "$commit")
    if [[ $found -eq 0 ]]; then
        printf 'DCO: %s "%s" needs "%s"\n' "${commit:0:12}" \
            "$(git log -1 --format='%s' "$commit")" "$expected" >&2
        failures=$((failures + 1))
    fi
done <<<"$commits"

if [[ $failures -gt 0 ]]; then
    printf '%d of %d commit(s) lack a matching sign-off. Sign off with `git commit --amend -s`\n' \
        "$failures" "$checked" >&2
    printf 'for the last commit, or `git rebase --signoff %s` for all of them, then push again.\n' \
        "${base:0:12}" >&2
    exit 1
fi
printf 'All %d commit(s) are signed off by their authors' "$checked"
[[ $skipped -gt 0 ]] && printf ' (%d Dependabot commit(s) skipped)' "$skipped"
printf '.\n'
