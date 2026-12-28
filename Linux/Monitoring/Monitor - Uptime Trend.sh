#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Uptime Trend
# DESCRIPTION: Records each boot seen in a small state file and alerts when the host has rebooted too often within the time window.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         UPTIME_LOG_PATH=/var/lib/rmm-scripts/uptime-trend.log   State file of observed boots
# ENV:         REBOOT_THRESHOLD=3   Alert when at least this many boots happened within the window
# ENV:         REBOOT_WINDOW_HOURS=24   Time window to count boots in (hours)
# ENV:         UPTIME_LOG_DAYS=30   Days of history to keep in the state file
# EXIT CODES:  0 OK | 1 Alert or state file not writable
#
set -uo pipefail

UPTIME_LOG_PATH="${UPTIME_LOG_PATH:-/var/lib/rmm-scripts/uptime-trend.log}"
REBOOT_THRESHOLD="${REBOOT_THRESHOLD:-3}"
REBOOT_WINDOW_HOURS="${REBOOT_WINDOW_HOURS:-24}"
UPTIME_LOG_DAYS="${UPTIME_LOG_DAYS:-30}"

now=$(date +%s)
boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
boot_time=$(awk '/^btime/ {print $2}' /proc/stat 2>/dev/null)
uptime_sec=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
if [ -z "$boot_id" ] || [ -z "$boot_time" ]; then
    echo "ERROR: could not read boot information from /proc"
    exit 1
fi

# State file lines: "<boot epoch> <boot id> <last seen epoch>". One line per boot.
if ! mkdir -p "$(dirname "$UPTIME_LOG_PATH")" 2>/dev/null || ! touch "$UPTIME_LOG_PATH" 2>/dev/null; then
    echo "ERROR: cannot write state file $UPTIME_LOG_PATH"
    exit 1
fi

keep_after=$((now - UPTIME_LOG_DAYS * 86400))
updated=$(awk -v id="$boot_id" -v bt="$boot_time" -v now="$now" -v keep="$keep_after" '
    NF == 3 && $2 != id && $1 >= keep { print }
    END { print bt, id, now }' "$UPTIME_LOG_PATH" | sort -n)
printf '%s\n' "$updated" > "$UPTIME_LOG_PATH"

window_start=$((now - REBOOT_WINDOW_HOURS * 3600))
boots=$(awk -v start="$window_start" '$1 >= start' "$UPTIME_LOG_PATH" | wc -l)
recorded=$(wc -l < "$UPTIME_LOG_PATH")
uptime_text="up $((uptime_sec / 86400))d $(((uptime_sec % 86400) / 3600))h"

if [ "$boots" -ge "$REBOOT_THRESHOLD" ]; then
    echo "ALERT: $boots boots in the last ${REBOOT_WINDOW_HOURS}h (limit $REBOOT_THRESHOLD), $uptime_text"
    status=1
else
    echo "OK: $boots boot(s) in the last ${REBOOT_WINDOW_HOURS}h, $uptime_text"
    status=0
fi

echo "Recorded boots (last ${UPTIME_LOG_DAYS} days, only boots this script ran during):"
tail -n 10 "$UPTIME_LOG_PATH" | while read -r bt _ seen; do
    printf '  booted %s  last seen %s\n' "$(date -d "@$bt" '+%Y-%m-%d %H:%M')" "$(date -d "@$seen" '+%Y-%m-%d %H:%M')"
done
echo "Total boots on record: $recorded"
exit "$status"
