#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Load Average
# DESCRIPTION: Compares the 5-minute load average per CPU core against the thresholds and alerts when the system is overloaded.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         LOAD_WARN=1.0   Warning threshold (5-minute load per CPU core)
# ENV:         LOAD_ALERT=2.0   Alert threshold (5-minute load per CPU core)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

LOAD_WARN="${LOAD_WARN:-1.0}"
LOAD_ALERT="${LOAD_ALERT:-2.0}"

if ! read -r load1 load5 load15 procs _ < /proc/loadavg; then
    echo "ERROR: could not read /proc/loadavg"
    exit 1
fi
cores=$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo)
[ "${cores:-0}" -gt 0 ] || cores=1

# Bash has no floating point; let awk compare and pick the level.
read -r per_core level <<< "$(awk -v l="$load5" -v c="$cores" -v w="$LOAD_WARN" -v a="$LOAD_ALERT" 'BEGIN {
    p = l / c
    lvl = (p >= a) ? 1 : (p >= w) ? 2 : 0
    printf "%.2f %d", p, lvl }')"

case "$level" in
    1) echo "ALERT: 5-minute load $load5 on $cores core(s) = $per_core per core (limit $LOAD_ALERT)" ;;
    2) echo "WARNING: 5-minute load $load5 on $cores core(s) = $per_core per core (limit $LOAD_WARN)" ;;
    *) echo "OK: 5-minute load $load5 on $cores core(s) = $per_core per core" ;;
esac
echo "Load average (1/5/15 min): $load1 $load5 $load15"
echo "Runnable/total tasks: $procs"
if [ "$level" -ne 0 ]; then
    echo "Top processes by CPU:"
    ps -eo pid=,user=,pcpu=,stat=,comm= --sort=-pcpu 2>/dev/null | head -n 5 |
        awk '{printf "  %-8s %-12s %5s%%  %-5s %s\n", $1, $2, $3, $4, $5}'
    blocked=$(ps -eo stat= 2>/dev/null | grep -c '^D' || true)
    echo "Processes in uninterruptible IO wait (D state): $blocked"
fi
exit "$level"
