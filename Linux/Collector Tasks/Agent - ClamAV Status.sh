#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - ClamAV Status
# DESCRIPTION: Checks that ClamAV is installed, its daemon and signature updater are running and signatures are recent.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SIG_MAX_AGE_DAYS=3   Warn when the newest virus database file is older than this many days (0 = skip)
# ENV:         REQUIRE_DAEMON=Yes   Yes = alert when clamd is not running; No = only freshclam is required
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    systemd
#
set -uo pipefail

SIG_MAX_AGE_DAYS="${SIG_MAX_AGE_DAYS:-3}"
REQUIRE_DAEMON="${REQUIRE_DAEMON:-Yes}"

if ! command -v systemctl >/dev/null 2>&1; then
    echo "SKIP: systemd is not available"
    exit 0
fi

if ! command -v clamscan >/dev/null 2>&1 && ! command -v clamd >/dev/null 2>&1; then
    echo "ALERT: ClamAV is not installed"
    exit 1
fi

# Return the first unit name from the arguments that exists on this host.
first_unit() {
    local unit
    for unit in "$@"; do
        if systemctl list-unit-files --no-legend "${unit}.service" 2>/dev/null | grep -q .; then
            echo "$unit"
            return 0
        fi
    done
    return 1
}

status=0
details=""
version=$(clamscan --version 2>/dev/null | head -n 1)

# Daemon: clamav-daemon (Debian/Ubuntu), clamd@scan (RHEL/EPEL).
daemon_unit=$(first_unit clamav-daemon clamd@scan clamd) || daemon_unit=""
if [ -z "$daemon_unit" ]; then
    details+="clamd:     not installed"$'\n'
    if [ "${REQUIRE_DAEMON,,}" = "yes" ]; then status=1; fi
elif systemctl is-active --quiet "$daemon_unit"; then
    details+="clamd:     running ($daemon_unit)"$'\n'
else
    details+="clamd:     NOT running ($daemon_unit)"$'\n'
    if [ "${REQUIRE_DAEMON,,}" = "yes" ]; then status=1; fi
fi

# Signature updater: clamav-freshclam (Debian/Ubuntu and RHEL).
fresh_unit=$(first_unit clamav-freshclam freshclam) || fresh_unit=""
if [ -z "$fresh_unit" ]; then
    details+="freshclam: no service found"$'\n'
    [ "$status" -eq 0 ] && status=2
elif systemctl is-active --quiet "$fresh_unit"; then
    details+="freshclam: running ($fresh_unit)"$'\n'
else
    details+="freshclam: NOT running ($fresh_unit)"$'\n'
    status=1
fi

# Signature age: newest .cvd/.cld file in the database directory.
if [ "$SIG_MAX_AGE_DAYS" -gt 0 ] 2>/dev/null; then
    newest=""
    for dir in /var/lib/clamav /var/lib/clamav/db; do
        [ -d "$dir" ] || continue
        newest=$(find "$dir" -maxdepth 1 -type f \( -name '*.cvd' -o -name '*.cld' \) -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1)
        [ -n "$newest" ] && break
    done
    if [ -z "$newest" ]; then
        details+="database:  no signature files found"$'\n'
        status=1
    else
        age_days=$(( ( $(date +%s) - ${newest%.*} ) / 86400 ))
        details+="database:  newest signatures ${age_days} day(s) old"$'\n'
        if [ "$age_days" -gt "$SIG_MAX_AGE_DAYS" ] && [ "$status" -eq 0 ]; then status=2; fi
    fi
fi

case "$status" in
    1) echo "ALERT: ClamAV is not fully operational" ;;
    2) echo "WARNING: ClamAV is running with warnings" ;;
    *) echo "OK: ClamAV is running" ;;
esac
[ -n "$version" ] && echo "version:   $version"
printf '%s' "$details"
exit "$status"
