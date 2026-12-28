#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Unowned Files
# DESCRIPTION: Finds files whose owner or group no longer exists on local filesystems (container storage excluded) and warns when any are found.
# MODIFIES:    No
# TIMEOUT:     360
# ENV:         UNOWNED_SCAN_PATHS=/   Space separated directories to scan (each stays on its own filesystem)
# ENV:         UNOWNED_EXCLUDE=/var/lib/docker,/var/lib/containers,/var/lib/lxc,/var/lib/lxd,/snap   Comma or space separated paths to skip
# ENV:         UNOWNED_MAX_LIST=50    Maximum number of files to list
# ENV:         SCAN_TIMEOUT=300       Seconds allowed for the filesystem scan
# EXIT CODES:  0 OK | 1 Error (scan timed out) | 2 Warning (unowned files found)
#
set -uo pipefail

UNOWNED_SCAN_PATHS="${UNOWNED_SCAN_PATHS:-/}"
UNOWNED_EXCLUDE="${UNOWNED_EXCLUDE:-/var/lib/docker,/var/lib/containers,/var/lib/lxc,/var/lib/lxd,/snap}"
UNOWNED_MAX_LIST="${UNOWNED_MAX_LIST:-50}"
SCAN_TIMEOUT="${SCAN_TIMEOUT:-300}"

read -r -a scan_paths <<< "$UNOWNED_SCAN_PATHS"
prune=(-path /proc -o -path /sys -o -path /dev -o -path /run)
for p in ${UNOWNED_EXCLUDE//,/ }; do
    prune+=(-o -path "$p")
done

found=$(timeout "$SCAN_TIMEOUT" find "${scan_paths[@]}" -xdev \( "${prune[@]}" \) -prune \
    -o \( -nouser -o -nogroup \) -print 2>/dev/null)
if [ "$?" -eq 124 ]; then
    echo "ERROR: unowned file scan timed out after ${SCAN_TIMEOUT}s (raise SCAN_TIMEOUT or narrow UNOWNED_SCAN_PATHS)"
    exit 1
fi

count=$(printf '%s\n' "$found" | grep -c . || true)
if [ "$count" -eq 0 ]; then
    echo "OK: no unowned files found"
    exit 0
fi

echo "WARNING: $count file(s) with no valid owner or group"
echo "--- By owner UID:GID"
printf '%s\n' "$found" | head -n 5000 | while IFS= read -r f; do stat -c '%u:%g' "$f" 2>/dev/null; done | sort | uniq -c | sort -rn | head -n 10
echo "--- First $UNOWNED_MAX_LIST"
printf '%s\n' "$found" | head -n "$UNOWNED_MAX_LIST"
exit 2
