#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Disk Space
# DESCRIPTION: Checks usage of every local filesystem and alerts when any is above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         DISK_WARN=80    Warning threshold (% used)
# ENV:         DISK_ALERT=90   Alert threshold (% used)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

DISK_WARN="${DISK_WARN:-80}"
DISK_ALERT="${DISK_ALERT:-90}"

# Local, real filesystems only (skip tmpfs, overlay, squashfs snaps, network mounts).
report=$(df -P -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs -x nfs -x nfs4 -x cifs 2>/dev/null | awk 'NR > 1')
if [ -z "$report" ]; then
    echo "ERROR: could not read filesystem usage"
    exit 1
fi

status=0
details=""
while read -r _ _ _ _ pct mount; do
    used="${pct%\%}"
    level="ok"
    if [ "$used" -ge "$DISK_ALERT" ]; then
        level="ALERT"; status=1
    elif [ "$used" -ge "$DISK_WARN" ]; then
        level="WARNING"; [ "$status" -eq 0 ] && status=2
    fi
    details+=$(printf '%-8s %4s%%  %s' "$level" "$used" "$mount")$'\n'
done <<< "$report"

case "$status" in
    1) echo "ALERT: one or more filesystems at or above ${DISK_ALERT}%" ;;
    2) echo "WARNING: one or more filesystems at or above ${DISK_WARN}%" ;;
    *) echo "OK: all filesystems below ${DISK_WARN}%" ;;
esac
printf '%s' "$details"
exit "$status"
