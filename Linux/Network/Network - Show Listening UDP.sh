#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Show Listening UDP
# DESCRIPTION: Lists all bound UDP sockets with their local address and owning process.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 OK | 1 Error (sockets could not be read)
#
set -uo pipefail

if ! command -v ss >/dev/null 2>&1; then
    echo "ERROR: ss (iproute2) is not installed"
    exit 1
fi

if ! sockets=$(ss -H -ulnp 2>&1); then
    echo "ERROR: could not list UDP sockets: $sockets"
    exit 1
fi

count=$(printf '%s\n' "$sockets" | grep -c . || true)
echo "OK: $count UDP socket(s) bound"
[ "$count" -eq 0 ] && exit 0
printf '%-45s %s\n' "LOCAL ADDRESS" "PROCESS"
printf '%s\n' "$sockets" | awk '{
    proc = "-"
    if (match($0, /users:\(\("[^"]+",pid=[0-9]+/)) {
        s = substr($0, RSTART + 9, RLENGTH - 9); gsub(/"/, "", s); sub(/,pid=/, " pid ", s); proc = s
    }
    printf "%-45s %s\n", $4, proc
}' | sort -u
exit 0
