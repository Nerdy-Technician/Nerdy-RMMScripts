#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Swap Usage
# DESCRIPTION: Reports swap usage and alerts above the thresholds, listing the processes holding the most swap.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         SWAP_WARN=50   Warning threshold (% used)
# ENV:         SWAP_ALERT=80   Alert threshold (% used)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

SWAP_WARN="${SWAP_WARN:-50}"
SWAP_ALERT="${SWAP_ALERT:-80}"

read -r total_kb free_kb <<< "$(awk '/^SwapTotal:/ {t = $2} /^SwapFree:/ {f = $2} END {print t + 0, f + 0}' /proc/meminfo 2>/dev/null)"

if [ -z "${total_kb:-}" ]; then
    echo "ERROR: could not read /proc/meminfo"
    exit 1
fi
if [ "$total_kb" -eq 0 ]; then
    echo "SKIP: no swap configured"
    exit 0
fi

used_kb=$((total_kb - free_kb))
pct=$((used_kb * 100 / total_kb))
used_text="$((used_kb / 1024)) MB of $((total_kb / 1024)) MB used (${pct}%)"

if [ "$pct" -ge "$SWAP_ALERT" ]; then
    echo "ALERT: swap $used_text, limit ${SWAP_ALERT}%"
    status=1
elif [ "$pct" -ge "$SWAP_WARN" ]; then
    echo "WARNING: swap $used_text, limit ${SWAP_WARN}%"
    status=2
else
    echo "OK: swap $used_text"
    status=0
fi

echo "Swap devices:"
awk 'NR > 1 {printf "  %-30s %-10s %8d MB size %8d MB used\n", $1, $2, $3 / 1024, $4 / 1024}' /proc/swaps

if [ "$used_kb" -gt 0 ]; then
    echo "Top processes by swap:"
    for status_file in /proc/[0-9]*/status; do
        awk '/^Name:/ {n = $2} /^Pid:/ {p = $2} /^VmSwap:/ {if ($2 > 0) print $2, p, n}' "$status_file" 2>/dev/null
    done | sort -rn | head -n 5 | awk '{printf "  %8.0f MB  pid %-8s %s\n", $1 / 1024, $2, $3}'
fi
exit "$status"
