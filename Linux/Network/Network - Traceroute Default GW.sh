#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Traceroute Default GW
# DESCRIPTION: Traces the route to the default gateway (or a configured target) with traceroute or tracepath.
# MODIFIES:    No
# TIMEOUT:     90
# ENV:         TRACE_TARGET=   Host to trace to (empty = the default gateway)
# ENV:         MAX_HOPS=5      Maximum number of hops
# EXIT CODES:  0 OK | 1 Error (no gateway or trace failed)
#
set -uo pipefail

TRACE_TARGET="${TRACE_TARGET:-}"
MAX_HOPS="${MAX_HOPS:-5}"

target="$TRACE_TARGET"
if [ -z "$target" ]; then
    target=$(ip -4 route show default 2>/dev/null | awk '/^default/ {print $3; exit}')
    if [ -z "$target" ]; then
        echo "ERROR: no default gateway found"
        exit 1
    fi
fi

if command -v traceroute >/dev/null 2>&1; then
    tool="traceroute"
    output=$(traceroute -n -w 2 -q 1 -m "$MAX_HOPS" "$target" 2>&1)
    rc=$?
elif command -v tracepath >/dev/null 2>&1; then
    tool="tracepath"
    output=$(tracepath -n -m "$MAX_HOPS" "$target" 2>&1)
    rc=$?
else
    echo "SKIP: neither traceroute nor tracepath is installed"
    exit 0
fi

if [ "$rc" -ne 0 ]; then
    echo "ERROR: $tool to $target failed"
    printf '%s\n' "$output"
    exit 1
fi

echo "OK: $tool to $target (max $MAX_HOPS hops)"
printf '%s\n' "$output"
exit 0
