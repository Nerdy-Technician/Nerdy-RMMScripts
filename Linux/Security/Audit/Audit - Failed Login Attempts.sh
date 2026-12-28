#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Failed Login Attempts
# DESCRIPTION: Counts failed SSH/login attempts in the lookback window (journal or auth log) and lists the top source addresses.
# MODIFIES:    No
# TIMEOUT:     120
# ENV:         FAILED_LOGIN_WARN=10    Warning when more failed attempts than this
# ENV:         FAILED_LOGIN_ALERT=100  Alert when more failed attempts than this
# ENV:         LOOKBACK_HOURS=24       Hours of logs to examine (journal only; log files are read whole)
# ENV:         TOP_SOURCES=10          Number of top source addresses to list
# EXIT CODES:  0 OK | 1 Alert | 2 Warning (above warning threshold, or no auth log available)
#
set -uo pipefail

FAILED_LOGIN_WARN="${FAILED_LOGIN_WARN:-10}"
FAILED_LOGIN_ALERT="${FAILED_LOGIN_ALERT:-100}"
LOOKBACK_HOURS="${LOOKBACK_HOURS:-24}"
TOP_SOURCES="${TOP_SOURCES:-10}"
PATTERN='Failed password|Failed publickey|Invalid user|authentication failure;'

lines=""
source=""
if command -v journalctl >/dev/null 2>&1 && journalctl -q -n 1 >/dev/null 2>&1; then
    # Facilities 4 (auth) and 10 (authpriv) cover sshd, login, su and PAM.
    lines=$(journalctl -q --no-pager -o short --since "-${LOOKBACK_HOURS}h" SYSLOG_FACILITY=4 + SYSLOG_FACILITY=10 2>/dev/null | grep -E "$PATTERN")
    source="journal, last ${LOOKBACK_HOURS}h"
fi
if [ -z "$source" ]; then
    for f in /var/log/auth.log /var/log/secure; do
        if [ -r "$f" ]; then
            lines=$(grep -E "$PATTERN" "$f" 2>/dev/null)
            source="$f"
            break
        fi
    done
fi
if [ -z "$source" ]; then
    echo "WARNING: no readable systemd journal or auth log found"
    exit 2
fi

count=$(printf '%s\n' "$lines" | grep -c . || true)
summary="$count failed login attempt(s) ($source)"

if [ "$count" -gt "$FAILED_LOGIN_ALERT" ]; then
    echo "ALERT: $summary - above $FAILED_LOGIN_ALERT"
    status=1
elif [ "$count" -gt "$FAILED_LOGIN_WARN" ]; then
    echo "WARNING: $summary - above $FAILED_LOGIN_WARN"
    status=2
else
    echo "OK: $summary"
    status=0
fi

if [ "$count" -gt 0 ]; then
    echo "--- Top source addresses"
    printf '%s\n' "$lines" | grep -oE 'from [0-9a-fA-F:.]+|rhost=[0-9a-fA-F:.]+' | sed -E 's/^(from |rhost=)//' |
        sort | uniq -c | sort -rn | head -n "$TOP_SOURCES"
    echo "--- Targeted users"
    printf '%s\n' "$lines" | grep -oE '(Invalid user|for invalid user|Failed [a-z]+ for) [^ ]+' | awk '{print $NF}' |
        sort | uniq -c | sort -rn | head -n "$TOP_SOURCES"
    echo "--- Most recent"
    printf '%s\n' "$lines" | tail -n 10
fi
exit "$status"
