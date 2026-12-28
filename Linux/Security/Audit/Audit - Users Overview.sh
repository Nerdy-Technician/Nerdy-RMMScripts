#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Users Overview
# DESCRIPTION: Lists local accounts with UID, home, shell and password status, and alerts on extra UID 0 accounts or empty passwords.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SHOW_SYSTEM_ACCOUNTS=0   Also list system accounts without a login shell (1/0)
# EXIT CODES:  0 OK | 1 Alert (UID 0 account other than root, or account with empty password) | 2 Warning (system account with login shell and password)
#
set -uo pipefail

SHOW_SYSTEM_ACCOUNTS="${SHOW_SYSTEM_ACCOUNTS:-0}"

uid_min=$(awk '/^UID_MIN/ {print $2}' /etc/login.defs 2>/dev/null)
uid_min="${uid_min:-1000}"
shadow_readable=0
[ -r /etc/shadow ] && shadow_readable=1

# Password status from /etc/shadow: empty, locked (! or *), or set.
pw_status() {
    [ "$shadow_readable" -eq 1 ] || { echo "?"; return; }
    awk -F: -v u="$1" '$1 == u {
        if ($2 == "") print "EMPTY"
        else if ($2 ~ /^[!*]/) print "locked"
        else print "set"
        found = 1; exit
    } END { if (!found) print "-" }' /etc/shadow
}

alerts=()
warnings=()
rows=""
humans=0
while IFS=: read -r user _ uid gid _ home shell; do
    [ -z "$user" ] && continue
    pw=$(pw_status "$user")
    login="yes"
    [[ "$shell" =~ (nologin|false|sync|shutdown|halt)$ ]] && login="no"
    type="system"
    [ "$uid" -ge "$uid_min" ] && [ "$uid" -lt 65534 ] && type="user" && humans=$((humans + 1))
    [ "$uid" -eq 0 ] && type="root"

    [ "$uid" -eq 0 ] && [ "$user" != "root" ] && alerts+=("$user has UID 0 (root privileges)")
    [ "$pw" = "EMPTY" ] && [ "$login" = "yes" ] && alerts+=("$user has an empty password and a login shell")
    [ "$type" = "system" ] && [ "$login" = "yes" ] && [ "$pw" = "set" ] &&
        warnings+=("system account $user (UID $uid) has a login shell and a password")

    if [ "$type" != "system" ] || [ "$login" = "yes" ] || [ "$SHOW_SYSTEM_ACCOUNTS" = "1" ]; then
        rows+=$(printf '%-18s %-6s %-6s %-7s %-6s %-8s %-24s %s' "$user" "$uid" "$gid" "$type" "$login" "$pw" "$home" "$shell")$'\n'
    fi
done < /etc/passwd

if [ "${#alerts[@]}" -gt 0 ]; then
    echo "ALERT: ${#alerts[@]} account issue(s) found"
    status=1
elif [ "${#warnings[@]}" -gt 0 ]; then
    echo "WARNING: ${#warnings[@]} account issue(s) found"
    status=2
else
    echo "OK: $humans regular user account(s), no account issues"
    status=0
fi
[ "${#alerts[@]}" -gt 0 ] && printf 'ALERT    %s\n' "${alerts[@]}"
[ "${#warnings[@]}" -gt 0 ] && printf 'WARNING  %s\n' "${warnings[@]}"
[ "$shadow_readable" -eq 0 ] && echo "note: /etc/shadow not readable, password status unknown (run as root)"
printf '%-18s %-6s %-6s %-7s %-6s %-8s %-24s %s\n' "USER" "UID" "GID" "TYPE" "LOGIN" "PASSWORD" "HOME" "SHELL"
printf '%s' "$rows"
exit "$status"
