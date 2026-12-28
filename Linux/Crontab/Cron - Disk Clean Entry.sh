#!/usr/bin/env bash
#
# SYNOPSIS:    Cron - Disk Clean Entry
# DESCRIPTION: Adds (or updates) a root cron job that cleans the package cache, removes unused packages and vacuums the journal.
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         DISK_CLEAN_SCHEDULE="0 3 * * 0"   Cron schedule: five fields or a macro such as @daily
# ENV:         JOURNAL_MAX_TIME=14d            Journal entries older than this are removed by the job
# ENV:         DISK_CLEAN_LOG=/var/log/rmm-disk-clean.log   Log file the job appends to
# EXIT CODES:  0 Entry present (added, updated or unchanged) | 1 Failed
# REQUIRES:    cron
#
set -uo pipefail

DISK_CLEAN_SCHEDULE="${DISK_CLEAN_SCHEDULE:-0 3 * * 0}"
JOURNAL_MAX_TIME="${JOURNAL_MAX_TIME:-14d}"
DISK_CLEAN_LOG="${DISK_CLEAN_LOG:-/var/log/rmm-disk-clean.log}"
MARKER="# rmm-managed: disk-clean"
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

if ! [[ "$DISK_CLEAN_SCHEDULE" =~ ^@(reboot|yearly|annually|monthly|weekly|daily|hourly)$ ]] && [ "$(wc -w <<< "$DISK_CLEAN_SCHEDULE")" -ne 5 ]; then
    echo "ERROR: DISK_CLEAN_SCHEDULE must be five cron fields or an @macro, got '$DISK_CLEAN_SCHEDULE'"
    exit 1
fi
if ! [[ "$JOURNAL_MAX_TIME" =~ ^[0-9]+[a-z]*$ ]]; then
    echo "ERROR: JOURNAL_MAX_TIME must look like 14d, got '$JOURNAL_MAX_TIME'"
    exit 1
fi
case "$DISK_CLEAN_LOG" in
    *%*|*\'*|*' '*) echo "ERROR: DISK_CLEAN_LOG must not contain spaces, % or quote characters"; exit 1 ;;
esac

if command -v apt-get >/dev/null 2>&1; then
    pkg_clean="DEBIAN_FRONTEND=noninteractive apt-get -y -q autoremove --purge; apt-get -q clean"
elif command -v dnf >/dev/null 2>&1; then
    pkg_clean="dnf -y -q autoremove; dnf -q clean packages"
elif command -v yum >/dev/null 2>&1; then
    pkg_clean="yum -y -q autoremove; yum -q clean packages"
else
    echo "ERROR: no supported package manager (apt, dnf, yum)"
    exit 1
fi

job="$pkg_clean"
if command -v journalctl >/dev/null 2>&1; then
    job+="; journalctl --vacuum-time=$JOURNAL_MAX_TIME"
fi

# Older versions only checked for an entry and suggested one; respect a hand-made job.
existing=$(crontab -l 2>/dev/null | grep -v '^[[:space:]]*#' | grep -E 'Maintain - Disk Clean|apt(-get)? (clean|autoremove)' | grep -vF -- "$MARKER")
if [ -n "$existing" ]; then
    echo "OK: an unmanaged disk cleanup cron entry already exists, not adding another"
    echo "$existing"
    exit 0
fi

entry="$DISK_CLEAN_SCHEDULE ( $job ) >> $DISK_CLEAN_LOG 2>&1 $MARKER"
install_cron_entry "$entry"
