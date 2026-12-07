#!/bin/bash
# Fails if networking code appears in the app's sources, the resolved SwiftTerm sources, or the
# built OttnoTerminal binary's imported symbols. Ottno Terminal makes no network connections of
# its own; see "Privacy" in README.md.
#
# Usage: scripts/check-no-network.sh [--source DIR]... [--binary FILE] [--allowlist FILE]
# Without --source, it scans Sources/ and the SwiftTerm checkout pinned in Package.resolved.
# Without --binary, it checks .build/debug/OttnoTerminal, so run `swift build` first.
#
# Allowlist lines are `source:<path>:<api>` or `symbol:<name>`, each followed by `# <reason>`.
# A source path is relative to the repository, e.g. `source:Sources/TerminalKit/File.swift:socket`
# or `source:.build/checkouts/SwiftTerm/Sources/SwiftTerm/File.swift:connect`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCES=()
BINARY="$ROOT/.build/debug/OttnoTerminal"
ALLOWLIST="$ROOT/scripts/no-network-allowlist.txt"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source) SOURCES+=("$2"); shift 2 ;;
        --binary) BINARY="$2"; shift 2 ;;
        --allowlist) ALLOWLIST="$2"; shift 2 ;;
        *) printf 'Unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

if [[ ${#SOURCES[@]} -eq 0 ]]; then
    revision="$(jq -r '.pins[] | select(.identity == "swiftterm") | .state.revision' \
        "$ROOT/Package.resolved")"
    swiftterm="$ROOT/.build/checkouts/SwiftTerm"
    checkout="$(git -C "$swiftterm" rev-parse HEAD 2>/dev/null || true)"
    if [[ "$checkout" != "$revision" ]]; then
        printf 'SwiftTerm checkout %s is not at %s; run `swift package resolve`.\n' \
            "$swiftterm" "$revision" >&2
        exit 2
    fi
    SOURCES=("$ROOT/Sources" "$swiftterm/Sources")
fi

# Source APIs. `socket` and `connect` only match as calls, so prose in comments doesn't.
SOURCE_PATTERN='\b(URLSession|URLRequest|NSURLConnection|NWConnection|NWListener|CFSocket[A-Za-z]*|CFStream[A-Za-z]*|CFNetwork|getaddrinfo)\b|\b(socket|connect)[[:space:]]*\(|^[[:space:]]*(@[A-Za-z_]+[[:space:]]+)*import[[:space:]]+(WebKit|Network|CFNetwork)\b'
# Imported symbols: BSD sockets and DNS, CFNetwork and CFSocket/CFStream, Network.framework
# (C and Swift), Foundation URL loading (Objective-C and Swift), and WebKit.
SYMBOL_PATTERN='^_(socket|connect|getaddrinfo|gethostbyname[0-9_]*|CFSocket[A-Za-z]*|CFStream[A-Za-z]*|CFHost[A-Za-z]*|CFNetwork[A-Za-z]*|nw_[a-z_]+)$|URLSession|NSURLConnection|URLRequest|NWConnection|NWListener|7Network|WKWebView|WebKit'

allowed=()
if [[ -f "$ALLOWLIST" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        entry="${line%%#*}"
        entry="$(printf '%s' "$entry" | tr -d '[:space:]')"
        [[ -z "$entry" ]] && continue
        reason="${line#*#}"
        if [[ "$line" != *'#'* || -z "$(printf '%s' "$reason" | tr -d '[:space:]')" ]]; then
            printf 'Allowlist entry needs a "# reason" comment: %s\n' "$line" >&2
            exit 2
        fi
        allowed+=("$entry")
    done <"$ALLOWLIST"
fi

is_allowed() {
    local entry
    for entry in ${allowed[@]+"${allowed[@]}"}; do
        [[ "$entry" == "$1" ]] && return 0
    done
    return 1
}

failures=0
report() {
    if is_allowed "$1"; then
        printf 'allowed: %s\n' "$1"
    else
        printf 'NETWORK: %s\n' "$2" >&2
        failures=$((failures + 1))
    fi
}

for dir in "${SOURCES[@]}"; do
    if [[ ! -d "$dir" ]]; then
        printf 'Source directory not found: %s\n' "$dir" >&2
        exit 2
    fi
    dir="$(cd "$dir" && pwd)"
    base="$(dirname "$dir")"
    [[ "$dir" == "$ROOT"/* ]] && base="$ROOT"
    while IFS= read -r match; do
        [[ -z "$match" ]] && continue
        file="${match%%:*}"
        rest="${match#*:}"
        text="${rest#*:}"
        relative="${file#"$base"/}"
        api="$(printf '%s\n' "$text" | grep -oE "$SOURCE_PATTERN" | head -1 |
            sed -E 's/[[:space:]]*\($//; s/.*[[:space:]]//')"
        report "source:$relative:$api" "$relative:${rest%%:*}: $api in: $(printf '%s' "$text" |
            sed -E 's/^[[:space:]]+//' | cut -c1-120)"
    done < <(grep -rnE --include='*.swift' --include='*.c' --include='*.h' --include='*.m' \
        --include='*.mm' "$SOURCE_PATTERN" "$dir" || true)
    printf 'Scanned %s\n' "${dir#"$ROOT"/}"
done

if [[ ! -f "$BINARY" ]]; then
    printf 'Binary not found: %s; run `swift build --product OttnoTerminal` first.\n' \
        "$BINARY" >&2
    exit 2
fi
while IFS= read -r symbol; do
    [[ -z "$symbol" ]] && continue
    report "symbol:$symbol" "$(basename "$BINARY") imports $symbol"
done < <(nm -u "$BINARY" | grep -E "$SYMBOL_PATTERN" || true)
printf 'Checked imported symbols of %s\n' "${BINARY#"$ROOT"/}"

if [[ $failures -gt 0 ]]; then
    printf '%d networking reference(s) found. Remove them, or allowlist each with a reason in %s.\n' \
        "$failures" "${ALLOWLIST#"$ROOT"/}" >&2
    exit 1
fi
printf 'No networking code found.\n'
