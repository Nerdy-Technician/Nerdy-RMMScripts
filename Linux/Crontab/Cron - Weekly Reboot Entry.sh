#!/usr/bin/env bash
#
# SYNOPSIS:    Cron - Weekly Reboot Entry
# DESCRIPTION: Adds (or updates) a root cron job that reboots the machine on a schedule (weekly by default).
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         REBOOT_SCHEDULE="0 3 * * 0"   Cron schedule: five fields or a macro such as @daily
# EXIT CODES:  0 Entry present (added, updated or unchanged) | 1 Failed
# REQUIRES:    cron
#
set -uo pipefail

REBOOT_SCHEDULE="${REBOOT_SCHEDULE:-0 3 * * 0}"
MARKER="# rmm-managed: weekly-reboot"
# Exact line written by the previous version of this script; replaced by the managed one.
LEGACY_LINE="0 3 * * 0 /sbin/shutdown -r now"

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

if ! [[ "$REBOOT_SCHEDULE" =~ ^@(reboot|yearly|annually|monthly|weekly|daily|hourly)$ ]] && [ "$(wc -w <<< "$REBOOT_SCHEDULE")" -ne 5 ]; then
    echo "ERROR: REBOOT_SCHEDULE must be five cron fields or an @macro, got '$REBOOT_SCHEDULE'"
    exit 1
fi

shutdown_bin=$(command -v shutdown 2>/dev/null || echo /sbin/shutdown)
if [ ! -x "$shutdown_bin" ]; then
    echo "ERROR: shutdown command not found"
    exit 1
fi

entry="$REBOOT_SCHEDULE $shutdown_bin -r now $MARKER"
install_cron_entry "$entry"
