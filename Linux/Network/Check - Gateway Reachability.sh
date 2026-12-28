#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Gateway Reachability
# DESCRIPTION: Pings the default gateway and alerts when it is unreachable or warns on packet loss.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         PING_COUNT=3     Number of pings to send
# ENV:         PING_TIMEOUT=2   Seconds to wait for each reply
# EXIT CODES:  0 OK | 1 Alert (no gateway or unreachable) | 2 Warning (packet loss)
#
set -uo pipefail

PING_COUNT="${PING_COUNT:-3}"
PING_TIMEOUT="${PING_TIMEOUT:-2}"

if ! command -v ping >/dev/null 2>&1; then
    echo "ERROR: ping is not installed"
    exit 1
fi

family="-4"
read -r gw dev < <(ip -4 route show default 2>/dev/null | awk '/^default/ {for (i = 1; i < NF; i++) {if ($i == "via") g = $(i + 1); if ($i == "dev") d = $(i + 1)} print g, d; exit}')
if [ -z "${gw:-}" ]; then
    family="-6"
    read -r gw dev < <(ip -6 route show default 2>/dev/null | awk '/^default/ {for (i = 1; i < NF; i++) {if ($i == "via") g = $(i + 1); if ($i == "dev") d = $(i + 1)} print g, d; exit}')
fi
if [ -z "${gw:-}" ]; then
    echo "ALERT: no default gateway configured"
    exit 1
fi

target="$gw"
# IPv6 gateways are usually link-local and need the interface scope.
if [ "$family" = "-6" ] && [[ "$gw" == fe80:* ]] && [ -n "${dev:-}" ]; then
    target="${gw}%${dev}"
fi

output=$(ping "$family" -c "$PING_COUNT" -W "$PING_TIMEOUT" "$target" 2>&1)
received=$(printf '%s\n' "$output" | awk -F', ' '/packets transmitted/ {split($2, a, " "); print a[1]}')
received="${received:-0}"
rtt=$(printf '%s\n' "$output" | awk -F'/' '/^(rtt|round-trip)/ {print $5}')

if [ "$received" -eq 0 ]; then
    echo "ALERT: default gateway $gw (dev ${dev:-?}) is unreachable"
    printf '%s\n' "$output" | tail -n 3
    exit 1
fi
if [ "$received" -lt "$PING_COUNT" ]; then
    echo "WARNING: default gateway $gw replied to $received of $PING_COUNT pings"
    printf '%s\n' "$output" | tail -n 2
    exit 2
fi

echo "OK: default gateway $gw (dev ${dev:-?}) is reachable, avg ${rtt:-?} ms"
exit 0
