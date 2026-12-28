#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Third Party Patch Status
# DESCRIPTION: Counts installed packages with pending updates (apt, dnf, yum or zypper) and warns or alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         UPDATES_WARN=1       Warning when at least this many packages have updates (0 = never)
# ENV:         UPDATES_ALERT=50     Alert when at least this many packages have updates (0 = never)
# ENV:         SECURITY_ALERT=Yes   Yes = alert when any security update is pending (apt and dnf only)
# ENV:         MAX_LIST=50          Maximum number of pending packages to list in the output
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

UPDATES_WARN="${UPDATES_WARN:-1}"
UPDATES_ALERT="${UPDATES_ALERT:-50}"
SECURITY_ALERT="${SECURITY_ALERT:-Yes}"
MAX_LIST="${MAX_LIST:-50}"

# Each branch fills "pending" with one "package installed -> available" line per update
# and sets "security" to the number of security updates (empty when unknown).
pending=""
security=""
if command -v apt-get >/dev/null 2>&1; then
    pm="apt"
    # Uses the package lists refreshed by the apt-daily timer; nothing is downloaded.
    raw=$(LC_ALL=C apt list --upgradable 2>/dev/null | grep -F '[upgradable from')
    pending=$(awk '{split($1, a, "/"); v = $NF; sub(/\]$/, "", v); print a[1], v, "->", $2}' <<< "$raw")
    security=$(grep -c -- '-security' <<< "$raw")
elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    pm=$(command -v dnf >/dev/null 2>&1 && echo dnf || echo yum)
    raw=$("$pm" -q check-update 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 100 ]; then
        echo "ERROR: $pm check-update failed (exit $rc)"
        exit 1
    fi
    pending=$(awk 'NF == 3 && $1 ~ /\./ && $1 !~ /^(Obsoleting|Security:)/ {print $1, "->", $2}' <<< "$raw")
    security=$("$pm" -q updateinfo list --security --available 2>/dev/null | awk 'NF >= 3' | wc -l)
elif command -v zypper >/dev/null 2>&1; then
    pm="zypper"
    raw=$(zypper --non-interactive --quiet list-updates 2>/dev/null)
    pending=$(awk -F'|' '$1 ~ /^v/ {gsub(/ /, "", $3); gsub(/ /, "", $4); gsub(/ /, "", $5); print $3, $4, "->", $5}' <<< "$raw")
else
    echo "SKIP: no supported package manager (apt, dnf, yum, zypper)"
    exit 0
fi

count=0
[ -n "$pending" ] && count=$(wc -l <<< "$pending")

status=0
if [ "$UPDATES_ALERT" -gt 0 ] && [ "$count" -ge "$UPDATES_ALERT" ]; then
    status=1
elif [ "${SECURITY_ALERT,,}" = "yes" ] && [ "${security:-0}" -gt 0 ]; then
    status=1
elif [ "$UPDATES_WARN" -gt 0 ] && [ "$count" -ge "$UPDATES_WARN" ]; then
    status=2
fi

summary="$count package(s) with pending updates via $pm"
[ -n "$security" ] && summary+=" ($security security)"
case "$status" in
    1) echo "ALERT: $summary" ;;
    2) echo "WARNING: $summary" ;;
    *) echo "OK: $summary" ;;
esac

if [ "$count" -gt 0 ]; then
    head -n "$MAX_LIST" <<< "$pending"
    [ "$count" -gt "$MAX_LIST" ] && echo "... and $(( count - MAX_LIST )) more"
fi
exit "$status"
