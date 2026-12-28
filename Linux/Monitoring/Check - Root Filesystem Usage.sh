#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Root Filesystem Usage
# DESCRIPTION: Checks space and inode usage of the root (/) filesystem and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         ROOT_WARN=75   Warning threshold (% space or inodes used)
# ENV:         ROOT_ALERT=90   Alert threshold (% space or inodes used)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

ROOT_WARN="${ROOT_WARN:-75}"
ROOT_ALERT="${ROOT_ALERT:-90}"

space_pct=$(df -P / 2>/dev/null | awk 'NR == 2 {sub(/%/, "", $5); print $5}')
if [ -z "$space_pct" ]; then
    echo "ERROR: could not read usage of /"
    exit 1
fi
# Some filesystems (btrfs, zfs) do not report inodes and show "-".
inode_pct=$(df -Pi / 2>/dev/null | awk 'NR == 2 {sub(/%/, "", $5); print $5}')
case "$inode_pct" in ''|*[!0-9]*) inode_pct="" ;; esac

worst="$space_pct"
worst_what="space"
if [ -n "$inode_pct" ] && [ "$inode_pct" -gt "$worst" ]; then
    worst="$inode_pct"
    worst_what="inodes"
fi

if [ "$worst" -ge "$ROOT_ALERT" ]; then
    echo "ALERT: root filesystem ${worst_what} at ${worst}% (limit ${ROOT_ALERT}%)"
    status=1
elif [ "$worst" -ge "$ROOT_WARN" ]; then
    echo "WARNING: root filesystem ${worst_what} at ${worst}% (limit ${ROOT_WARN}%)"
    status=2
else
    echo "OK: root filesystem at ${space_pct}% space, ${inode_pct:-n/a}% inodes"
    status=0
fi

echo "Space used:  ${space_pct}%"
echo "Inodes used: ${inode_pct:-n/a}${inode_pct:+%}"
df -hP /
exit "$status"
