#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Routes
# DESCRIPTION: Shows the IPv4 and IPv6 routing tables and warns when there is no default route.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 OK | 1 Error (routes could not be read) | 2 Warning (no default route)
#
set -uo pipefail

if ! command -v ip >/dev/null 2>&1; then
    echo "ERROR: iproute2 (ip) is not installed"
    exit 1
fi

if ! v4=$(ip -4 route show 2>&1); then
    echo "ERROR: could not read routing table: $v4"
    exit 1
fi
v6=$(ip -6 route show 2>/dev/null)

default4=$(printf '%s\n' "$v4" | awk '/^default/ {print $3 " dev " $5; exit}')
default6=$(printf '%s\n' "$v6" | awk '/^default/ {print $3 " dev " $5; exit}')

if [ -z "$default4" ] && [ -z "$default6" ]; then
    echo "WARNING: no default route configured"
    status=2
else
    echo "OK: default route via ${default4:-${default6}}"
    status=0
fi

echo "--- IPv4 routes"
printf '%s\n' "${v4:-(none)}"
echo "--- IPv6 routes"
printf '%s\n' "${v6:-(none)}"
exit "$status"
