#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Disk IO Activity
# DESCRIPTION: Samples /proc/diskstats over a short interval and reports per-disk throughput and busy time, alerting when a disk is saturated.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         IO_UTIL_WARN=80   Warning threshold (% of time a disk was busy)
# ENV:         IO_UTIL_ALERT=95   Alert threshold (% of time a disk was busy)
# ENV:         IO_SAMPLE_SECONDS=5   Length of the sample (seconds)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

IO_UTIL_WARN="${IO_UTIL_WARN:-80}"
IO_UTIL_ALERT="${IO_UTIL_ALERT:-95}"
IO_SAMPLE_SECONDS="${IO_SAMPLE_SECONDS:-5}"

# Whole physical disks only: skip partitions, loop, ram, zram, optical, device-mapper and md.
disks=()
for dev in /sys/block/*; do
    name=$(basename "$dev")
    case "$name" in
        loop*|ram*|zram*|sr*|fd*|dm-*|md*|nbd*) continue ;;
    esac
    disks+=("$name")
done

if [ "${#disks[@]}" -eq 0 ]; then
    echo "SKIP: no physical disks found"
    exit 0
fi
disk_filter=" ${disks[*]} "

# Fields: 3 name, 6 sectors read, 10 sectors written, 13 ms spent doing I/O.
snapshot() {
    awk -v want="$disk_filter" 'index(want, " " $3 " ") {print $3, $6, $10, $13}' /proc/diskstats
}

before=$(snapshot)
start_ms=$(date +%s%3N)
sleep "$IO_SAMPLE_SECONDS"
after=$(snapshot)
elapsed_ms=$(( $(date +%s%3N) - start_ms ))
[ "$elapsed_ms" -le 0 ] && elapsed_ms=1

report=$(awk -v ms="$elapsed_ms" '
    NR == FNR { r[$1] = $2; w[$1] = $3; t[$1] = $4; next }
    ($1 in r) {
        secs = ms / 1000
        rkb = ($2 - r[$1]) * 512 / 1024 / secs
        wkb = ($3 - w[$1]) * 512 / 1024 / secs
        util = ($4 - t[$1]) * 100 / ms
        if (util > 100) util = 100
        printf "%s %d %.0f %.0f\n", $1, util, rkb, wkb
    }' <(printf '%s\n' "$before") <(printf '%s\n' "$after"))

if [ -z "$report" ]; then
    echo "ERROR: could not read /proc/diskstats"
    exit 1
fi

status=0
busiest=""
busiest_util=-1
details=""
while read -r name util rkb wkb; do
    level="ok"
    if [ "$util" -ge "$IO_UTIL_ALERT" ]; then
        level="ALERT"; status=1
    elif [ "$util" -ge "$IO_UTIL_WARN" ]; then
        level="WARNING"; [ "$status" -eq 0 ] && status=2
    fi
    if [ "$util" -gt "$busiest_util" ]; then
        busiest_util="$util"; busiest="$name"
    fi
    details+=$(printf '%-8s %-10s %3s%% busy  read %8s KB/s  write %8s KB/s' "$level" "$name" "$util" "$rkb" "$wkb")$'\n'
done <<< "$report"

case "$status" in
    1) echo "ALERT: $busiest ${busiest_util}% busy over ${IO_SAMPLE_SECONDS}s (limit ${IO_UTIL_ALERT}%)" ;;
    2) echo "WARNING: $busiest ${busiest_util}% busy over ${IO_SAMPLE_SECONDS}s (limit ${IO_UTIL_WARN}%)" ;;
    *) echo "OK: busiest disk $busiest at ${busiest_util}% over ${IO_SAMPLE_SECONDS}s" ;;
esac
printf '%s' "$details"
iowait=$(awk '/^cpu / {t = 0; for (i = 2; i <= 9; i++) t += $i; if (t) printf "%.1f", $6 * 100 / t}' /proc/stat)
echo "CPU IO wait since boot: ${iowait:-n/a}%"
exit "$status"
