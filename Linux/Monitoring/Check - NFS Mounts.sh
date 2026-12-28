#!/usr/bin/env bash
#
# SYNOPSIS:    Check - NFS Mounts
# DESCRIPTION: Verifies every mounted NFS share responds and that NFS shares listed in /etc/fstab are mounted.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         NFS_TIMEOUT=5   Seconds to wait for a mount to respond before calling it stale
# ENV:         NFS_CHECK_FSTAB=1   Set to 0 to skip checking that fstab NFS entries are mounted
# EXIT CODES:  0 OK | 1 Alert
#
set -uo pipefail

NFS_TIMEOUT="${NFS_TIMEOUT:-5}"
NFS_CHECK_FSTAB="${NFS_CHECK_FSTAB:-1}"

# Mounted NFS shares, read from /proc so a hung server cannot block us here.
mounted=$(awk '$3 ~ /^nfs4?$/ {print $2}' /proc/mounts 2>/dev/null)

# NFS entries in fstab that should be mounted at boot (not noauto, not commented out).
expected=""
if [ "$NFS_CHECK_FSTAB" = "1" ] && [ -f /etc/fstab ]; then
    expected=$(awk '$1 !~ /^#/ && $3 ~ /^nfs4?$/ && $4 !~ /(^|,)noauto(,|$)/ {print $2}' /etc/fstab)
fi

if [ -z "$mounted" ] && [ -z "$expected" ]; then
    echo "SKIP: no NFS mounts on this host"
    exit 0
fi

problems=0
details=""

while IFS= read -r mp; do
    [ -z "$mp" ] && continue
    # /proc/mounts escapes spaces as \040.
    mp=$(printf '%b' "$mp")
    if timeout -k 2 "$NFS_TIMEOUT" stat -f -c '%b' "$mp" >/dev/null 2>&1; then
        details+="ok       mounted  $mp"$'\n'
    else
        problems=$((problems + 1))
        details+="ALERT    stale    $mp (no response within ${NFS_TIMEOUT}s)"$'\n'
    fi
done <<< "$mounted"

while IFS= read -r mp; do
    [ -z "$mp" ] && continue
    mp=$(printf '%b' "$mp")
    if ! printf '%b\n' "$mounted" | grep -Fxq "$mp"; then
        problems=$((problems + 1))
        details+="ALERT    missing  $mp (in /etc/fstab but not mounted)"$'\n'
    fi
done <<< "$expected"

if [ "$problems" -gt 0 ]; then
    echo "ALERT: $problems NFS mount problem(s) found"
    printf '%s' "$details"
    exit 1
fi

echo "OK: all NFS mounts are responding"
printf '%s' "$details"
exit 0
