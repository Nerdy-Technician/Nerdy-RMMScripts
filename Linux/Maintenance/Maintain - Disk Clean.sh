#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Disk Clean
# DESCRIPTION: Cleans the package cache, removes unused packages, vacuums the journal and old temp files, and reports the space freed.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         AUTOREMOVE=Yes         Yes = remove packages that are no longer needed
# ENV:         JOURNAL_MAX_TIME=7d    Remove journal entries older than this (empty = skip)
# ENV:         TMP_MAX_AGE_DAYS=10    Remove files in /tmp and /var/tmp not accessed for this many days (0 = skip)
# EXIT CODES:  0 Success | 1 Failed | 2 Some steps failed
#
set -uo pipefail

AUTOREMOVE="${AUTOREMOVE:-Yes}"
JOURNAL_MAX_TIME="${JOURNAL_MAX_TIME:-7d}"
TMP_MAX_AGE_DAYS="${TMP_MAX_AGE_DAYS:-10}"
export DEBIAN_FRONTEND=noninteractive

if ! [[ "$TMP_MAX_AGE_DAYS" =~ ^[0-9]+$ ]]; then
    echo "ERROR: TMP_MAX_AGE_DAYS must be a whole number, got '$TMP_MAX_AGE_DAYS'"
    exit 1
fi

# Used space (KB) across local, persistent filesystems.
used_kb() {
    df -P -k -l -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs 2>/dev/null | awk 'NR > 1 {sum += $3} END {print sum + 0}'
}

steps=()
failures=0
run_step() {
    local label="$1"
    shift
    if "$@" >/dev/null 2>&1; then
        steps+=("ok      $label")
    else
        steps+=("FAILED  $label")
        failures=$(( failures + 1 ))
    fi
}

before=$(used_kb)

# Package cache and unused packages.
if command -v apt-get >/dev/null 2>&1; then
    run_step "apt-get clean" apt-get -q -o DPkg::Lock::Timeout=300 clean
    if [ "${AUTOREMOVE,,}" = "yes" ]; then
        run_step "apt-get autoremove --purge" apt-get -y -q -o DPkg::Lock::Timeout=300 autoremove --purge
    fi
elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    pm=$(command -v dnf >/dev/null 2>&1 && echo dnf || echo yum)
    run_step "$pm clean all" "$pm" -q clean all
    if [ "${AUTOREMOVE,,}" = "yes" ]; then
        run_step "$pm autoremove" "$pm" -y -q autoremove
    fi
elif command -v zypper >/dev/null 2>&1; then
    run_step "zypper clean" zypper --non-interactive clean --all
else
    steps+=("skipped package cache (no supported package manager)")
fi

# Journal.
if [ -n "$JOURNAL_MAX_TIME" ] && command -v journalctl >/dev/null 2>&1; then
    run_step "journalctl --vacuum-time=$JOURNAL_MAX_TIME" journalctl --vacuum-time="$JOURNAL_MAX_TIME"
fi

# Old temp files. Only regular files not accessed for N days: never sockets, lock files
# or directories in use by running services (unlike 'rm -rf /tmp/*').
if [ "$TMP_MAX_AGE_DAYS" -gt 0 ]; then
    for dir in /tmp /var/tmp; do
        [ -d "$dir" ] && [ ! -L "$dir" ] || continue
        run_step "old files in $dir (> ${TMP_MAX_AGE_DAYS} days)" \
            find "$dir" -xdev -mindepth 1 -type f -atime "+$TMP_MAX_AGE_DAYS" -mtime "+$TMP_MAX_AGE_DAYS" -delete
        find "$dir" -xdev -mindepth 2 -type d -empty -mtime "+$TMP_MAX_AGE_DAYS" -delete 2>/dev/null
    done
fi

after=$(used_kb)
freed_mb=$(( (before - after) / 1024 ))
[ "$freed_mb" -lt 0 ] && freed_mb=0

if [ "$failures" -gt 0 ] && [ "$failures" -eq "${#steps[@]}" ]; then
    echo "ERROR: disk cleanup failed"
    status=1
elif [ "$failures" -gt 0 ]; then
    echo "WARNING: disk cleanup partly completed, freed about ${freed_mb} MB ($failures step(s) failed)"
    status=2
else
    echo "OK: disk cleanup completed, freed about ${freed_mb} MB"
    status=0
fi
printf '  %s\n' "${steps[@]}"
df -h -l -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs 2>/dev/null
exit "$status"
