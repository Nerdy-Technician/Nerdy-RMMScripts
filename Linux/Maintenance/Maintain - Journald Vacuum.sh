#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Journald Vacuum
# DESCRIPTION: Trims the systemd journal to a maximum size and age and reports the space freed.
# MODIFIES:    Yes
# TIMEOUT:     300
# ENV:         MAX_SIZE=500M     Shrink archived journal files to this total size (empty = no size limit)
# ENV:         MAX_TIME=30days   Remove archived journal entries older than this (empty = no age limit)
# EXIT CODES:  0 Success | 1 Failed
# REQUIRES:    systemd
#
set -uo pipefail

MAX_SIZE="${MAX_SIZE:-500M}"
MAX_TIME="${MAX_TIME:-30days}"

if ! command -v journalctl >/dev/null 2>&1; then
    echo "SKIP: journalctl is not available"
    exit 0
fi
if [ -z "$MAX_SIZE" ] && [ -z "$MAX_TIME" ]; then
    echo "ERROR: set MAX_SIZE and/or MAX_TIME"
    exit 1
fi

# Journal usage in bytes (sum of the journal directories).
journal_bytes() {
    du -sb /var/log/journal /run/log/journal 2>/dev/null | awk '{sum += $1} END {print sum + 0}'
}

args=()
[ -n "$MAX_SIZE" ] && args+=(--vacuum-size="$MAX_SIZE")
[ -n "$MAX_TIME" ] && args+=(--vacuum-time="$MAX_TIME")

before=$(journal_bytes)
# Rotate first so the active files become archived and can be vacuumed too.
journalctl --rotate >/dev/null 2>&1
if ! output=$(journalctl "${args[@]}" 2>&1); then
    echo "ERROR: journal vacuum failed"
    echo "$output"
    exit 1
fi
after=$(journal_bytes)
freed_mb=$(( (before - after) / 1048576 ))
[ "$freed_mb" -lt 0 ] && freed_mb=0

echo "OK: journal vacuumed (size cap ${MAX_SIZE:-none}, age cap ${MAX_TIME:-none}), freed ${freed_mb} MB"
journalctl --disk-usage 2>/dev/null
exit 0
