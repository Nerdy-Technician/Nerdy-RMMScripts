#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Trim SSD
# DESCRIPTION: Runs fstrim on every mounted filesystem that supports discard and reports how much was trimmed.
# MODIFIES:    Yes
# TIMEOUT:     1800
# EXIT CODES:  0 Success (or nothing supports TRIM) | 1 Failed | 2 Some filesystems failed
#
set -uo pipefail

if ! command -v fstrim >/dev/null 2>&1; then
    echo "SKIP: fstrim is not available (install util-linux)"
    exit 0
fi
if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --container --quiet; then
    echo "SKIP: running in a container; trim from the host instead"
    exit 0
fi

# fstrim -a: 0 = all OK, 32 = all failed, 64 = some failed (util-linux 2.33+).
output=$(fstrim --all --verbose 2>&1)
rc=$?
trimmed=$(grep -c 'trimmed' <<< "$output")

case "$rc" in
    0)
        if [ "$trimmed" -eq 0 ]; then
            echo "OK: no mounted filesystem supports TRIM"
        else
            echo "OK: trimmed $trimmed filesystem(s)"
        fi
        status=0
        ;;
    64)
        echo "WARNING: trimmed $trimmed filesystem(s), some failed"
        status=2
        ;;
    *)
        echo "ERROR: fstrim failed (exit $rc)"
        status=1
        ;;
esac
[ -n "$output" ] && echo "$output"
exit "$status"
