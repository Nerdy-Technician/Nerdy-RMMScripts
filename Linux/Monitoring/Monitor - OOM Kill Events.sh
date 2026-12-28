#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - OOM Kill Events
# DESCRIPTION: Searches the kernel log for out-of-memory kills in a recent time window and alerts when any are found.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         HOURS=1   Time window to search (hours)
# EXIT CODES:  0 OK | 1 Alert
#
set -uo pipefail

HOURS="${HOURS:-1}"

# Kernel OOM killer and cgroup memory limits both log "Killed process <pid> (<name>)".
if command -v journalctl >/dev/null 2>&1; then
    if ! kernel_log=$(journalctl -k -q --since "-${HOURS}h" --no-pager -o short 2>/dev/null); then
        echo "ERROR: could not read the kernel journal"
        exit 1
    fi
    source="journal"
elif dmesg_out=$(dmesg -T 2>/dev/null); then
    # No time filter without journald: the ring buffer only holds recent messages anyway.
    kernel_log="$dmesg_out"
    source="dmesg (since boot or buffer start)"
else
    echo "SKIP: neither journalctl nor dmesg is readable"
    exit 0
fi

kills=$(printf '%s\n' "$kernel_log" | grep -E 'Killed process [0-9]+' || true)
count=$(printf '%s' "$kills" | grep -c . || true)

if [ "$count" -gt 0 ]; then
    echo "ALERT: $count OOM kill(s) in the last ${HOURS}h ($source)"
    echo "Killed processes:"
    printf '%s\n' "$kills" | sed -E 's/.*Killed process ([0-9]+) \(([^)]*)\).*total-vm:([0-9]+kB).*anon-rss:([0-9]+kB).*/  pid \1 (\2) vm \3 rss \4/' | tail -n 20
    echo "Current memory:"
    free -h 2>/dev/null
    exit 1
fi

echo "OK: no OOM kills in the last ${HOURS}h ($source)"
exit 0
