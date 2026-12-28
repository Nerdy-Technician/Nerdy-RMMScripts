#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Open File Descriptors
# DESCRIPTION: Compares system-wide open file handles with the kernel limit and alerts above the thresholds, listing the top consumers.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         FD_WARN=75   Warning threshold (% of fs.file-max)
# ENV:         FD_ALERT=90   Alert threshold (% of fs.file-max)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

FD_WARN="${FD_WARN:-75}"
FD_ALERT="${FD_ALERT:-90}"

# /proc/sys/fs/file-nr: allocated, unused (always 0 on modern kernels), maximum
if ! read -r allocated _ max < /proc/sys/fs/file-nr || [ -z "${max:-}" ]; then
    echo "ERROR: could not read /proc/sys/fs/file-nr"
    exit 1
fi

# The maximum can be close to 2^63 on new kernels, so let awk do the maths.
pct=$(awk -v a="$allocated" -v m="$max" 'BEGIN { printf "%d", (m > 0) ? a * 100 / m : 0 }')

if [ "$pct" -ge "$FD_ALERT" ]; then
    echo "ALERT: $allocated of $max file handles in use (${pct}%, limit ${FD_ALERT}%)"
    status=1
elif [ "$pct" -ge "$FD_WARN" ]; then
    echo "WARNING: $allocated of $max file handles in use (${pct}%, limit ${FD_WARN}%)"
    status=2
else
    echo "OK: $allocated of $max file handles in use (${pct}%)"
    status=0
fi

echo "Top processes by open files:"
for dir in /proc/[0-9]*; do
    n=$(find "$dir/fd" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l)
    [ "$n" -gt 0 ] || continue
    printf '%s %s %s\n' "$n" "${dir#/proc/}" "$(cat "$dir/comm" 2>/dev/null)"
done | sort -rn | head -n 5 | awk '{printf "  %7s  pid %-8s %s\n", $1, $2, $3}'
exit "$status"
