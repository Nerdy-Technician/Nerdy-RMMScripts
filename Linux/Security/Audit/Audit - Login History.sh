#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Login History
# DESCRIPTION: Shows logged-in users and recent logins, and warns when root has logged in remotely.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         LOGIN_HISTORY_COUNT=20   Number of recent logins to show
# EXIT CODES:  0 OK | 1 Error (login history unavailable) | 2 Warning (remote root logins found)
#
set -uo pipefail

LOGIN_HISTORY_COUNT="${LOGIN_HISTORY_COUNT:-20}"

# util-linux "last" (wtmp) or wtmpdb on newer distributions.
if command -v last >/dev/null 2>&1; then
    history=$(last -w -i -n "$LOGIN_HISTORY_COUNT" 2>/dev/null | grep -vE '^(wtmp|wtmpdb) begins|^$')
elif command -v wtmpdb >/dev/null 2>&1; then
    history=$(wtmpdb last -n "$LOGIN_HISTORY_COUNT" 2>/dev/null | grep -vE 'begins|^$')
else
    history=""
fi
current=$(who 2>/dev/null)

if [ -z "$history" ] && [ -z "$current" ]; then
    echo "ERROR: no login history available (last/wtmpdb missing or wtmp empty)"
    exit 1
fi

# Root sessions from a remote address (not tty/console, not 0.0.0.0 / local).
root_remote=$(printf '%s\n' "$history" |
    awk '$1 == "root" && $2 ~ /^pts/ && $3 ~ /[0-9]+\.[0-9]+|:/ && $3 != "0.0.0.0" && $3 != "::"')
root_count=$(printf '%s\n' "$root_remote" | grep -c . || true)
users_now=$(printf '%s\n' "$current" | awk 'NF {print $1}' | sort -u | paste -sd' ' -)

if [ "$root_count" -gt 0 ]; then
    echo "WARNING: $root_count remote root login(s) in the last $LOGIN_HISTORY_COUNT sessions"
    status=2
else
    echo "OK: no remote root logins in the last $LOGIN_HISTORY_COUNT sessions; logged in now: ${users_now:-nobody}"
    status=0
fi

echo "--- Currently logged in"
printf '%s\n' "${current:-(nobody)}"
echo "--- Last $LOGIN_HISTORY_COUNT logins"
printf '%s\n' "${history:-(none recorded, or last/wtmpdb not installed)}"
exit "$status"
