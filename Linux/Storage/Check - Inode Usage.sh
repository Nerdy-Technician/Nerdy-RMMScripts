#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Inode Usage
# DESCRIPTION: Checks inode usage of every local filesystem and alerts when any is above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         INODE_WARN=80    Warning threshold (% inodes used)
# ENV:         INODE_ALERT=90   Alert threshold (% inodes used)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

INODE_WARN="${INODE_WARN:-80}"
INODE_ALERT="${INODE_ALERT:-90}"

dfcmd=(df -iP -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs -x nfs -x nfs4 -x cifs -x smb3 -x fuse.sshfs)
if command -v timeout >/dev/null 2>&1; then
    dfcmd=(timeout 20 "${dfcmd[@]}")
fi

# df exits non-zero if a single mount is unreadable, so judge by output instead of exit code.
report=$("${dfcmd[@]}" 2>/dev/null | awk 'NR > 1')
if [ -z "$report" ]; then
    echo "ERROR: could not read inode usage"
    exit 1
fi

status=0
checked=0
details=""
while read -r fs inodes used _ pct mount; do
    # Filesystems without fixed inode tables (btrfs, zfs, vfat...) report 0 inodes or "-".
    if ! [[ "$inodes" =~ ^[0-9]+$ ]] || [ "$inodes" -eq 0 ] || [ "$pct" = "-" ]; then
        continue
    fi
    checked=$((checked + 1))
    upct="${pct%\%}"
    level="ok"
    if [ "$upct" -ge "$INODE_ALERT" ]; then
        level="ALERT"; status=1
    elif [ "$upct" -ge "$INODE_WARN" ]; then
        level="WARNING"; [ "$status" -eq 0 ] && status=2
    fi
    details+=$(printf '%-8s %4s%%  %12s / %-12s %s (%s)' "$level" "$upct" "$used" "$inodes" "$mount" "$fs")$'\n'
done <<< "$report"

if [ "$checked" -eq 0 ]; then
    echo "SKIP: no local filesystem with a fixed inode table (btrfs/zfs allocate inodes dynamically)"
    exit 0
fi

case "$status" in
    1) echo "ALERT: one or more filesystems at or above ${INODE_ALERT}% inode usage" ;;
    2) echo "WARNING: one or more filesystems at or above ${INODE_WARN}% inode usage" ;;
    *) echo "OK: all $checked filesystem(s) below ${INODE_WARN}% inode usage" ;;
esac
printf '%s' "$details"
exit "$status"
