#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Journald Error Rate
# DESCRIPTION: Counts error-or-worse journal entries in a recent time window, alerts above the thresholds and shows the noisiest sources.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         ERROR_RATE_WARN=50   Warning threshold (entries in the window)
# ENV:         ERROR_RATE_ALERT=200   Alert threshold (entries in the window)
# ENV:         ERROR_RATE_HOURS=1   Time window to count (hours)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    systemd-journald
#
set -uo pipefail

ERROR_RATE_WARN="${ERROR_RATE_WARN:-50}"
ERROR_RATE_ALERT="${ERROR_RATE_ALERT:-200}"
ERROR_RATE_HOURS="${ERROR_RATE_HOURS:-1}"

if ! command -v journalctl >/dev/null 2>&1; then
    echo "SKIP: journalctl is not available (no systemd-journald)"
    exit 0
fi

# Priorities 0-3: emerg, alert, crit, err. "short" output: "Mon DD HH:MM:SS host ident[pid]: msg".
if ! entries=$(journalctl -q -p 0..3 --since "-${ERROR_RATE_HOURS}h" --no-pager -o short 2>/dev/null); then
    echo "ERROR: could not read the journal"
    exit 1
fi
count=$(printf '%s' "$entries" | grep -c . || true)

window="last ${ERROR_RATE_HOURS}h"
if [ "$count" -ge "$ERROR_RATE_ALERT" ]; then
    echo "ALERT: $count error entries in the $window (limit $ERROR_RATE_ALERT)"
    status=1
elif [ "$count" -ge "$ERROR_RATE_WARN" ]; then
    echo "WARNING: $count error entries in the $window (limit $ERROR_RATE_WARN)"
    status=2
else
    echo "OK: $count error entries in the $window"
    status=0
fi

if [ "$count" -gt 0 ]; then
    echo "Top sources:"
    printf '%s\n' "$entries" | awk '{id = $5; sub(/\[[0-9]+\]/, "", id); sub(/:$/, "", id); print id}' |
        sort | uniq -c | sort -rn | head -n 10 | awk '{printf "  %6s  %s\n", $1, $2}'
    echo "Most recent entries:"
    printf '%s\n' "$entries" | tail -n 10 | cut -c1-200
fi
exit "$status"
