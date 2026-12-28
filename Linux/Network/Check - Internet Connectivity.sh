#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Internet Connectivity
# DESCRIPTION: Pings a list of internet hosts (resolving names first) and alerts when none, or warns when some, are reachable.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         CHECK_HOSTS=1.1.1.1,8.8.8.8,google.com   Comma or space separated hosts to test
# ENV:         PING_COUNT=2     Pings per host
# ENV:         PING_TIMEOUT=2   Seconds to wait for each reply
# EXIT CODES:  0 OK | 1 Alert (nothing reachable) | 2 Warning (some hosts unreachable)
#
set -uo pipefail

CHECK_HOSTS="${CHECK_HOSTS:-1.1.1.1,8.8.8.8,google.com}"
PING_COUNT="${PING_COUNT:-2}"
PING_TIMEOUT="${PING_TIMEOUT:-2}"

if ! command -v ping >/dev/null 2>&1; then
    echo "ERROR: ping is not installed"
    exit 1
fi

read -r -a hosts <<< "${CHECK_HOSTS//,/ }"
if [ "${#hosts[@]}" -eq 0 ]; then
    echo "ERROR: CHECK_HOSTS is empty"
    exit 1
fi

ok=0
details=""
for h in "${hosts[@]}"; do
    # Names: resolve first so a DNS failure is reported separately from a routing failure.
    if ! [[ "$h" =~ ^[0-9.]+$ || "$h" == *:* ]]; then
        if ! getent ahosts "$h" >/dev/null 2>&1; then
            details+=$(printf '%-12s %s' "DNS FAIL" "$h")$'\n'
            continue
        fi
    fi
    if ping -c "$PING_COUNT" -W "$PING_TIMEOUT" "$h" >/dev/null 2>&1; then
        ok=$((ok + 1))
        details+=$(printf '%-12s %s' "reachable" "$h")$'\n'
    else
        details+=$(printf '%-12s %s' "UNREACHABLE" "$h")$'\n'
    fi
done

total="${#hosts[@]}"
if [ "$ok" -eq 0 ]; then
    echo "ALERT: none of $total internet host(s) reachable"
    status=1
elif [ "$ok" -lt "$total" ]; then
    echo "WARNING: $ok of $total internet host(s) reachable"
    status=2
else
    echo "OK: all $total internet host(s) reachable"
    status=0
fi
printf '%s' "$details"
exit "$status"
