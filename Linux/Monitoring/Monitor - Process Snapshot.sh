#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Process Snapshot
# DESCRIPTION: Lists the top processes by CPU and memory and warns when a single process exceeds the CPU or memory thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         PROC_COUNT=10   Number of processes to list in each table
# ENV:         PROC_CPU_WARN=90   Warn when one process uses at least this much CPU (% of one core, 0 = off)
# ENV:         PROC_MEM_WARN=50   Warn when one process uses at least this much RAM (% of total, 0 = off)
# EXIT CODES:  0 OK | 2 Warning
#
set -uo pipefail

PROC_COUNT="${PROC_COUNT:-10}"
PROC_CPU_WARN="${PROC_CPU_WARN:-90}"
PROC_MEM_WARN="${PROC_MEM_WARN:-50}"

# ps %cpu is averaged over each process's lifetime, so processes younger than 10 seconds
# (including this script's own ps) are skipped: their figures are inflated and meaningless.
list_procs() { # sort key
    ps -eo pid=,user=,pcpu=,pmem=,rss=,etime=,etimes=,comm= --sort="$1" 2>/dev/null |
        awk '$7 >= 10 {print $1, $2, $3, $4, $5, $6, $8}' | head -n "$PROC_COUNT"
}
by_cpu=$(list_procs -pcpu)
by_mem=$(list_procs -pmem)
if [ -z "$by_cpu" ]; then
    echo "ERROR: could not list processes"
    exit 1
fi

read -r top_cpu_pid _ top_cpu _ _ _ top_cpu_name <<< "$(head -n 1 <<< "$by_cpu")"
read -r top_mem_pid _ _ top_mem _ _ top_mem_name <<< "$(head -n 1 <<< "$by_mem")"

problems=$(awk -v c="$top_cpu" -v m="$top_mem" -v cw="$PROC_CPU_WARN" -v mw="$PROC_MEM_WARN" 'BEGIN {
    out = ""
    if (cw > 0 && c >= cw) out = out "cpu "
    if (mw > 0 && m >= mw) out = out "mem "
    print out }')

summary="top CPU $top_cpu_name (pid $top_cpu_pid) ${top_cpu}%, top memory $top_mem_name (pid $top_mem_pid) ${top_mem}%"
total=$(ps -e --no-headers 2>/dev/null | wc -l)
if [ -n "${problems// /}" ]; then
    echo "WARNING: $summary"
    status=2
else
    echo "OK: $total processes, $summary"
    status=0
fi

table() {
    printf '  %-8s %-12s %6s %6s %10s %12s  %s\n' PID USER CPU% MEM% RSS_MB ELAPSED COMMAND
    awk '{printf "  %-8s %-12s %6s %6s %10.1f %12s  %s\n", $1, $2, $3, $4, $5 / 1024, $6, $7}'
}
echo "Top processes by CPU:"
table <<< "$by_cpu"
echo "Top processes by memory:"
table <<< "$by_mem"
exit "$status"
