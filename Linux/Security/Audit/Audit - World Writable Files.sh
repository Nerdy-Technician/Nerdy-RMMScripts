#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - World Writable Files
# DESCRIPTION: Finds world-writable files (and directories missing the sticky bit) on local filesystems and warns when any are found.
# MODIFIES:    No
# TIMEOUT:     360
# ENV:         WW_SCAN_PATHS=/   Space separated directories to scan (each stays on its own filesystem)
# ENV:         WW_EXCLUDE=/tmp,/var/tmp,/dev/shm,/var/lib/docker,/var/lib/containers,/snap   Comma or space separated paths to skip
# ENV:         WW_MAX_LIST=100   Maximum number of entries to list
# ENV:         SCAN_TIMEOUT=300  Seconds allowed for the filesystem scan
# EXIT CODES:  0 OK | 1 Error (scan timed out) | 2 Warning (world-writable files found)
#
set -uo pipefail

WW_SCAN_PATHS="${WW_SCAN_PATHS:-/}"
WW_EXCLUDE="${WW_EXCLUDE:-/tmp,/var/tmp,/dev/shm,/var/lib/docker,/var/lib/containers,/snap}"
WW_MAX_LIST="${WW_MAX_LIST:-100}"
SCAN_TIMEOUT="${SCAN_TIMEOUT:-300}"

read -r -a scan_paths <<< "$WW_SCAN_PATHS"
prune=(-path /proc -o -path /sys -o -path /dev -o -path /run)
for p in ${WW_EXCLUDE//,/ }; do
    prune+=(-o -path "$p")
done

# Regular files writable by everyone, plus world-writable directories without the sticky bit.
found=$(timeout "$SCAN_TIMEOUT" find "${scan_paths[@]}" -xdev \( "${prune[@]}" \) -prune -o \
    \( -type f -perm -0002 -printf 'file  %m  %u:%g  %p\n' \) -o \
    \( -type d -perm -0002 ! -perm -1000 -printf 'dir   %m  %u:%g  %p\n' \) 2>/dev/null)
if [ "$?" -eq 124 ]; then
    echo "ERROR: world-writable scan timed out after ${SCAN_TIMEOUT}s (raise SCAN_TIMEOUT or narrow WW_SCAN_PATHS)"
    exit 1
fi

count=$(printf '%s\n' "$found" | grep -c . || true)
if [ "$count" -eq 0 ]; then
    echo "OK: no world-writable files found"
    exit 0
fi

files=$(printf '%s\n' "$found" | grep -c '^file' || true)
dirs=$(printf '%s\n' "$found" | grep -c '^dir' || true)
echo "WARNING: $files world-writable file(s) and $dirs world-writable director(ies) without sticky bit"
printf '%s\n' "$found" | head -n "$WW_MAX_LIST"
[ "$count" -gt "$WW_MAX_LIST" ] && echo "... and $((count - WW_MAX_LIST)) more"
exit 2
