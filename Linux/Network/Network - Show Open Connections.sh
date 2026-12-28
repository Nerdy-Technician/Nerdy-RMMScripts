#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Show Open Connections
# DESCRIPTION: Lists established TCP connections with remote address and process, plus the busiest remote hosts.
# MODIFIES:    No
# TIMEOUT:     15
# ENV:         TOP_REMOTE=10   Number of top remote hosts to summarise
# EXIT CODES:  0 OK | 1 Error (connections could not be read)
#
set -uo pipefail

TOP_REMOTE="${TOP_REMOTE:-10}"

if ! command -v ss >/dev/null 2>&1; then
    echo "ERROR: ss (iproute2) is not installed"
    exit 1
fi

if ! conns=$(ss -H -tnp state established 2>&1); then
    echo "ERROR: could not list connections: $conns"
    exit 1
fi

count=$(printf '%s\n' "$conns" | grep -c . || true)
echo "OK: $count established TCP connection(s)"
[ "$count" -eq 0 ] && exit 0

echo "--- Top $TOP_REMOTE remote hosts"
printf '%s\n' "$conns" | awk '{addr = $4; sub(/:[0-9]+$/, "", addr); gsub(/[][]/, "", addr); print addr}' |
    sort | uniq -c | sort -rn | head -n "$TOP_REMOTE"

echo "--- Connections"
printf '%-45s %-45s %s\n' "LOCAL" "REMOTE" "PROCESS"
printf '%s\n' "$conns" | awk '{
    proc = "-"
    if (match($0, /users:\(\("[^"]+",pid=[0-9]+/)) {
        s = substr($0, RSTART + 9, RLENGTH - 9); gsub(/"/, "", s); sub(/,pid=/, " pid ", s); proc = s
    }
    printf "%-45s %-45s %s\n", $3, $4, proc
}'
exit 0
