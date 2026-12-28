#!/usr/bin/env bash
#
# SYNOPSIS:    Cron - ClamScan Entry
# DESCRIPTION: Adds (or updates) a root cron job that runs a scheduled ClamAV scan and logs infected files.
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         CLAMSCAN_SCHEDULE="0 1 * * *"   Cron schedule: five fields or a macro such as @daily
# ENV:         CLAMSCAN_PATH=/               Directory to scan recursively
# ENV:         CLAMSCAN_LOG=/var/log/clamav/clamscan-cron.log   Log file the scan appends to
# EXIT CODES:  0 Entry present (added, updated or unchanged) | 1 Failed
# REQUIRES:    ClamAV (clamscan), cron
#
set -uo pipefail

CLAMSCAN_SCHEDULE="${CLAMSCAN_SCHEDULE:-0 1 * * *}"
CLAMSCAN_PATH="${CLAMSCAN_PATH:-/}"
CLAMSCAN_LOG="${CLAMSCAN_LOG:-/var/log/clamav/clamscan-cron.log}"
MARKER="# rmm-managed: clamscan"
LEGACY_LINE=""

# --- Idempotent root crontab management ------------------------------------------------
# The managed line ends with "$MARKER". Re-running replaces it (so schedule changes apply)
# and never adds a second copy. LEGACY_LINE, when set, is an exact line added by older
# versions of this script; it is removed so the job is not scheduled twice.
install_cron_entry() {
    local entry="$1" current new
    if ! command -v crontab >/dev/null 2>&1; then
        echo "ERROR: crontab command not found (install cron or cronie)"
        exit 1
    fi
    current=$(crontab -l 2>/dev/null || true)
    if grep -qxF -- "$entry" <<< "$current" && [ "$(grep -cF -- "$MARKER" <<< "$current")" -eq 1 ] \
        && { [ -z "${LEGACY_LINE:-}" ] || ! grep -qxF -- "$LEGACY_LINE" <<< "$current"; }; then
        echo "OK: cron entry already present, no change"
        echo "$entry"
        exit 0
    fi
    if grep -qF -- "$MARKER" <<< "$current"; then action="updated"; else action="added"; fi
    new=$(printf '%s\n' "$current" | grep -vF -- "$MARKER" | { if [ -n "${LEGACY_LINE:-}" ]; then grep -vxF -- "$LEGACY_LINE"; else cat; fi; } | sed '/./,$!d')
    if ! { [ -n "$new" ] && printf '%s\n' "$new"; printf '%s\n' "$entry"; } | crontab -; then
        echo "ERROR: failed to write the root crontab"
        exit 1
    fi
    if ! crontab -l 2>/dev/null | grep -qxF -- "$entry"; then
        echo "ERROR: cron entry was not found after writing the crontab"
        exit 1
    fi
    echo "OK: cron entry $action"
    echo "$entry"
    exit 0
}

clamscan_bin=$(command -v clamscan 2>/dev/null)
if [ -z "$clamscan_bin" ]; then
    echo "SKIP: clamscan is not installed"
    exit 0
fi

if ! [[ "$CLAMSCAN_SCHEDULE" =~ ^@(reboot|yearly|annually|monthly|weekly|daily|hourly)$ ]] && [ "$(wc -w <<< "$CLAMSCAN_SCHEDULE")" -ne 5 ]; then
    echo "ERROR: CLAMSCAN_SCHEDULE must be five cron fields or an @macro, got '$CLAMSCAN_SCHEDULE'"
    exit 1
fi
# '%' is special in crontab lines; reject it rather than produce a broken entry.
case "$CLAMSCAN_PATH$CLAMSCAN_LOG" in
    *%*|*\'*) echo "ERROR: CLAMSCAN_PATH and CLAMSCAN_LOG must not contain % or quote characters"; exit 1 ;;
esac

# An unmanaged clamscan job (added by hand) is left alone so scans don't run twice.
existing=$(crontab -l 2>/dev/null | grep -v '^[[:space:]]*#' | grep -F clamscan | grep -vF -- "$MARKER")
if [ -n "$existing" ]; then
    echo "OK: an unmanaged clamscan cron entry already exists, not adding another"
    echo "$existing"
    exit 0
fi

mkdir -p "$(dirname "$CLAMSCAN_LOG")"
entry="$CLAMSCAN_SCHEDULE nice -n 19 ionice -c3 $clamscan_bin -r -i --cross-fs=no --exclude-dir='^/(proc|sys|dev|run)' '$CLAMSCAN_PATH' >> '$CLAMSCAN_LOG' 2>&1 $MARKER"
install_cron_entry "$entry"
