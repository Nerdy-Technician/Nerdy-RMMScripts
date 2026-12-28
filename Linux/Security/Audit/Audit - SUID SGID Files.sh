#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - SUID SGID Files
# DESCRIPTION: Finds SUID/SGID files outside the standard system directories (e.g. in /home, /tmp, /opt) and alerts when any exist.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         SUID_EXPECTED_PATHS=/bin,/sbin,/usr/bin,/usr/sbin,/usr/lib,/usr/lib64,/usr/libexec   Comma or space separated directories where SUID/SGID files are expected
# ENV:         SUID_SCAN_PATHS=/   Space separated directories to scan (each stays on its own filesystem)
# ENV:         SCAN_TIMEOUT=240    Seconds allowed for the filesystem scan
# EXIT CODES:  0 OK | 1 Alert (SUID/SGID files outside expected paths, or scan timed out)
#
set -uo pipefail

SUID_EXPECTED_PATHS="${SUID_EXPECTED_PATHS:-/bin,/sbin,/usr/bin,/usr/sbin,/usr/lib,/usr/lib64,/usr/libexec}"
SUID_SCAN_PATHS="${SUID_SCAN_PATHS:-/}"
SCAN_TIMEOUT="${SCAN_TIMEOUT:-240}"

read -r -a expected <<< "${SUID_EXPECTED_PATHS//,/ }"
read -r -a scan_paths <<< "$SUID_SCAN_PATHS"

found=$(timeout "$SCAN_TIMEOUT" find "${scan_paths[@]}" -xdev \
    \( -path /proc -o -path /sys -o -path /dev -o -path /run -o -path /snap -o -path /var/lib/docker -o -path /var/lib/containers \) -prune \
    -o -type f \( -perm -4000 -o -perm -2000 \) -print 2>/dev/null | sort -u)
if [ "$?" -eq 124 ]; then
    echo "ALERT: SUID/SGID scan timed out after ${SCAN_TIMEOUT}s (raise SCAN_TIMEOUT or narrow SUID_SCAN_PATHS)"
    exit 1
fi

total=0
unexpected=()
while IFS= read -r f; do
    [ -z "$f" ] && continue
    total=$((total + 1))
    ok=0
    for p in "${expected[@]}"; do
        [[ "$f" == "${p%/}"/* ]] && ok=1 && break
    done
    [ "$ok" -eq 0 ] && unexpected+=("$f")
done <<< "$found"

if [ "${#unexpected[@]}" -gt 0 ]; then
    echo "ALERT: ${#unexpected[@]} SUID/SGID file(s) outside expected paths ($total total)"
    for f in "${unexpected[@]}"; do
        printf '  %s  %s\n' "$(stat -c '%A %U:%G' "$f" 2>/dev/null)" "$f"
    done
    exit 1
fi
echo "OK: all $total SUID/SGID files are in expected system paths"
exit 0
