#!/bin/bash
# Self-test for scripts/check-no-network.sh, using the fixtures in fixtures/no-network.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/scripts/check-no-network.sh"
FIXTURES="$ROOT/scripts/tests/fixtures/no-network"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cc -o "$WORK/clean" "$FIXTURES/binaries/clean.c"
cc -o "$WORK/network" "$FIXTURES/binaries/network.c"
printf '# no exceptions\n' >"$WORK/empty-allowlist.txt"

failures=0
# expect <name> <expected exit status> <required output, or ""> -- <check arguments>
expect() {
    local name="$1" status="$2" needle="$3" actual=0
    shift 4
    "$CHECK" "$@" >"$WORK/out" 2>&1 || actual=$?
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

clean=(--source "$FIXTURES/clean/Sources" --allowlist "$WORK/empty-allowlist.txt")
banned=(--source "$FIXTURES/banned/Sources" --allowlist "$WORK/empty-allowlist.txt")

expect "clean sources and binary pass" 0 "No networking code found." -- \
    "${clean[@]}" --binary "$WORK/clean"
expect "URLSession in a source fails" 1 "URLSession in: let session = URLSession.shared" -- \
    "${banned[@]}" --binary "$WORK/clean"
expect "every banned source API is reported" 1 "13 networking reference(s) found." -- \
    "${banned[@]}" --binary "$WORK/clean"
for api in "import WebKit" "import Network" URLRequest NSURLConnection NWConnection NWListener \
    CFSocket CFStreamCreatePairWithSocketToHost CFNetwork "socket(" "connect (" getaddrinfo; do
    expect "$api is reported" 1 "$api" -- "${banned[@]}" --binary "$WORK/clean"
done
expect "socket in an imported symbol fails" 1 "network imports _socket" -- \
    "${clean[@]}" --binary "$WORK/network"
expect "connect and getaddrinfo symbols fail" 1 "3 networking reference(s) found." -- \
    "${clean[@]}" --binary "$WORK/network"

cat >"$WORK/allowlist.txt" <<'EOF'
symbol:_socket  # fixture: allowed to prove the allowlist works
symbol:_connect  # fixture
symbol:_getaddrinfo  # fixture
EOF
expect "allowlisted symbols pass" 0 "allowed: symbol:_socket" -- \
    --source "$FIXTURES/clean/Sources" --allowlist "$WORK/allowlist.txt" --binary "$WORK/network"
printf 'source:scripts/tests/fixtures/no-network/banned/Sources/App/Network.swift:URLSession  # fixture\n' >"$WORK/source-allow.txt"
expect "an allowlisted source API is skipped" 1 "12 networking reference(s) found." -- \
    --source "$FIXTURES/banned/Sources" --allowlist "$WORK/source-allow.txt" --binary "$WORK/clean"
printf 'symbol:_socket\n' >"$WORK/no-reason.txt"
expect "an allowlist entry without a reason is rejected" 2 "needs a \"# reason\" comment" -- \
    --source "$FIXTURES/clean/Sources" --allowlist "$WORK/no-reason.txt" --binary "$WORK/network"
expect "a missing binary is an error" 2 "Binary not found" -- \
    "${clean[@]}" --binary "$WORK/missing"

if [[ $failures -gt 0 ]]; then
    printf '%d check-no-network test(s) failed.\n' "$failures"
    exit 1
fi
printf 'All check-no-network tests passed.\n'
