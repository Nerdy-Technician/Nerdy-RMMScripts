#!/usr/bin/env bash
#
# SYNOPSIS:    Cron - Nala Update Entry
# DESCRIPTION: Adds (or updates) a root cron job that runs an unattended 'nala upgrade' on a schedule.
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         NALA_SCHEDULE="0 2 * * 0"   Cron schedule: five fields or a macro such as @daily
# ENV:         NALA_LOG=/var/log/rmm-nala-upgrade.log   Log file the job appends to
# EXIT CODES:  0 Entry present (added, updated or unchanged) | 1 Failed
# REQUIRES:    Nala, cron
#
set -uo pipefail

NALA_SCHEDULE="${NALA_SCHEDULE:-0 2 * * 0}"
NALA_LOG="${NALA_LOG:-/var/log/rmm-nala-upgrade.log}"
MARKER="# rmm-managed: nala-upgrade"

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

nala_bin=$(command -v nala 2>/dev/null)
if [ -z "$nala_bin" ]; then
    echo "SKIP: Nala is not installed"
    exit 0
fi

if ! [[ "$NALA_SCHEDULE" =~ ^@(reboot|yearly|annually|monthly|weekly|daily|hourly)$ ]] && [ "$(wc -w <<< "$NALA_SCHEDULE")" -ne 5 ]; then
    echo "ERROR: NALA_SCHEDULE must be five cron fields or an @macro, got '$NALA_SCHEDULE'"
    exit 1
fi
case "$NALA_LOG" in
    *%*|*\'*|*' '*) echo "ERROR: NALA_LOG must not contain spaces, % or quote characters"; exit 1 ;;
esac

# Exact line written by the previous version of this script; replaced by the managed one.
LEGACY_LINE="0 2 * * 0 $nala_bin upgrade -y"

entry="$NALA_SCHEDULE DEBIAN_FRONTEND=noninteractive $nala_bin upgrade -y >> $NALA_LOG 2>&1 $MARKER"
install_cron_entry "$entry"
