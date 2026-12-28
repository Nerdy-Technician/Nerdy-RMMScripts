#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - RAM Usage
# DESCRIPTION: Reports memory in use (total minus available, so cache is not counted) and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         RAM_WARN=65   Warning threshold (% used)
# ENV:         RAM_ALERT=85   Alert threshold (% used)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

RAM_WARN="${RAM_WARN:-65}"
RAM_ALERT="${RAM_ALERT:-85}"

# Values in kB. MemAvailable exists since kernel 3.14; fall back to free + buffers + cache.
read -r total_kb avail_kb <<< "$(awk '
    /^MemTotal:/ {t = $2} /^MemAvailable:/ {a = $2}
    /^MemFree:/ {f = $2} /^Buffers:/ {b = $2} /^Cached:/ {c = $2}
    END { if (a == "") a = f + b + c; print t, a }' /proc/meminfo 2>/dev/null)"

if [ -z "${total_kb:-}" ] || [ "$total_kb" -le 0 ]; then
    echo "ERROR: could not read /proc/meminfo"
    exit 1
fi

used_kb=$((total_kb - avail_kb))
pct=$((used_kb * 100 / total_kb))
used_text="$((used_kb / 1024)) MB of $((total_kb / 1024)) MB used (${pct}%)"

if [ "$pct" -ge "$RAM_ALERT" ]; then
    echo "ALERT: RAM $used_text, limit ${RAM_ALERT}%"
    status=1
elif [ "$pct" -ge "$RAM_WARN" ]; then
    echo "WARNING: RAM $used_text, limit ${RAM_WARN}%"
    status=2
else
    echo "OK: RAM $used_text"
    status=0
fi

free -m 2>/dev/null
echo "Top processes by memory:"
ps -eo pid=,user=,rss=,pmem=,comm= --sort=-rss 2>/dev/null | head -n 5 |
    awk '{printf "  %-8s %-12s %8.0f MB %5s%%  %s\n", $1, $2, $3 / 1024, $4, $5}'
exit "$status"
