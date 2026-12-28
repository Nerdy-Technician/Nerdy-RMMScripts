#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Rotate Old Logs
# DESCRIPTION: Compresses log files that have not changed for a while and deletes old compressed logs, then reports the space freed.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         LOG_DIR=/var/log         Directory to process (recursively, same filesystem only)
# ENV:         COMPRESS_AFTER_DAYS=7    Gzip *.log and rotated *.log.N files not modified for this many days
# ENV:         DELETE_AFTER_DAYS=30     Delete *.gz logs not modified for this many days (0 = never delete)
# EXIT CODES:  0 Success | 1 Failed | 2 Some files could not be processed
#
set -uo pipefail

LOG_DIR="${LOG_DIR:-/var/log}"
COMPRESS_AFTER_DAYS="${COMPRESS_AFTER_DAYS:-7}"
DELETE_AFTER_DAYS="${DELETE_AFTER_DAYS:-30}"

for var in COMPRESS_AFTER_DAYS DELETE_AFTER_DAYS; do
    if ! [[ "${!var}" =~ ^[0-9]+$ ]]; then
        echo "ERROR: $var must be a whole number, got '${!var}'"
        exit 1
    fi
done
if [ ! -d "$LOG_DIR" ] || [ -L "$LOG_DIR" ]; then
    echo "ERROR: $LOG_DIR is not a directory"
    exit 1
fi

dir_kb() { du -sxk "$LOG_DIR" 2>/dev/null | awk '{print $1}'; }
before=$(dir_kb)

compressed=0
deleted=0
errors=0

# Compress: plain *.log and rotated *.log.1, *.log.2 ... (never the journal or open files).
while IFS= read -r -d '' file; do
    if command -v fuser >/dev/null 2>&1 && fuser -s "$file" 2>/dev/null; then
        continue
    fi
    if gzip -f -- "$file" 2>/dev/null; then
        compressed=$(( compressed + 1 ))
    else
        errors=$(( errors + 1 ))
    fi
done < <(find "$LOG_DIR" -xdev -path "$LOG_DIR/journal" -prune -o -type f \
            \( -name '*.log' -o -regex '.*\.log\.[0-9]+' \) -mtime "+$COMPRESS_AFTER_DAYS" -print0 2>/dev/null)

# Delete old compressed logs.
if [ "$DELETE_AFTER_DAYS" -gt 0 ]; then
    while IFS= read -r -d '' file; do
        if rm -f -- "$file" 2>/dev/null; then
            deleted=$(( deleted + 1 ))
        else
            errors=$(( errors + 1 ))
        fi
    done < <(find "$LOG_DIR" -xdev -path "$LOG_DIR/journal" -prune -o -type f -name '*.gz' -mtime "+$DELETE_AFTER_DAYS" -print0 2>/dev/null)
fi

after=$(dir_kb)
freed_mb=$(( (${before:-0} - ${after:-0}) / 1024 ))
[ "$freed_mb" -lt 0 ] && freed_mb=0

summary="compressed $compressed file(s), deleted $deleted file(s), freed ${freed_mb} MB in $LOG_DIR"
if [ "$errors" -gt 0 ]; then
    echo "WARNING: $summary; $errors file(s) failed"
    exit 2
fi
echo "OK: $summary"
exit 0
