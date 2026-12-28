#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - CPU Usage
# DESCRIPTION: Samples overall CPU utilisation from /proc/stat over a short interval and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         CPU_WARN=65   Warning threshold (% busy)
# ENV:         CPU_ALERT=85   Alert threshold (% busy)
# ENV:         CPU_SAMPLE_SECONDS=5   Length of the sample (seconds)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

CPU_WARN="${CPU_WARN:-65}"
CPU_ALERT="${CPU_ALERT:-85}"
CPU_SAMPLE_SECONDS="${CPU_SAMPLE_SECONDS:-5}"

# Aggregate "cpu" line: user nice system idle iowait irq softirq steal ...
read_cpu() {
    awk '/^cpu / {
        idle = $5 + $6; total = 0
        for (i = 2; i <= 9; i++) total += $i
        print total, idle, $6, $9 }' /proc/stat
}

if ! first=$(read_cpu) || [ -z "$first" ]; then
    echo "ERROR: could not read /proc/stat"
    exit 1
fi
sleep "$CPU_SAMPLE_SECONDS"
second=$(read_cpu)

read -r total1 idle1 iowait1 steal1 <<< "$first"
read -r total2 idle2 iowait2 steal2 <<< "$second"
dtotal=$((total2 - total1))
[ "$dtotal" -le 0 ] && dtotal=1

stats=$(awk -v dt="$dtotal" -v di="$((idle2 - idle1))" -v dw="$((iowait2 - iowait1))" -v ds="$((steal2 - steal1))" \
    'BEGIN { printf "%.1f %.1f %.1f", (dt - di) * 100 / dt, dw * 100 / dt, ds * 100 / dt }')
read -r busy iowait steal <<< "$stats"
busy_int="${busy%.*}"
cores=$(nproc 2>/dev/null || echo "?")

if [ "$busy_int" -ge "$CPU_ALERT" ]; then
    echo "ALERT: CPU usage ${busy}% over ${CPU_SAMPLE_SECONDS}s (limit ${CPU_ALERT}%)"
    status=1
elif [ "$busy_int" -ge "$CPU_WARN" ]; then
    echo "WARNING: CPU usage ${busy}% over ${CPU_SAMPLE_SECONDS}s (limit ${CPU_WARN}%)"
    status=2
else
    echo "OK: CPU usage ${busy}% over ${CPU_SAMPLE_SECONDS}s"
    status=0
fi

echo "Busy: ${busy}%  IO wait: ${iowait}%  Steal: ${steal}%  Cores: ${cores}"
read -r load1 load5 load15 _ < /proc/loadavg
echo "Load average: $load1 $load5 $load15"
echo "Top processes by CPU:"
ps -eo pid=,user=,pcpu=,comm= --sort=-pcpu 2>/dev/null | head -n 5 |
    awk '{printf "  %-8s %-12s %5s%%  %s\n", $1, $2, $3, $4}'
exit "$status"
