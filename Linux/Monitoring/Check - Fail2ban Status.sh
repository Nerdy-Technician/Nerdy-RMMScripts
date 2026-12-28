#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Fail2ban Status
# DESCRIPTION: Checks that the fail2ban service is running with at least one jail and lists banned IP counts per jail.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         FAIL2BAN_REQUIRED=0   Set to 1 to alert when fail2ban is not installed instead of skipping
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

FAIL2BAN_REQUIRED="${FAIL2BAN_REQUIRED:-0}"

if ! command -v fail2ban-client >/dev/null 2>&1; then
    if [ "$FAIL2BAN_REQUIRED" = "1" ]; then
        echo "ALERT: fail2ban is not installed"
        exit 1
    fi
    echo "SKIP: fail2ban is not installed"
    exit 0
fi

# fail2ban-client ping talks to the server socket, which works with or without systemd.
if ! timeout 10 fail2ban-client ping >/dev/null 2>&1; then
    echo "ALERT: fail2ban is installed but the server is not running"
    if command -v systemctl >/dev/null 2>&1; then
        systemctl status fail2ban --no-pager -n 5 2>/dev/null | tail -n 8
    fi
    exit 1
fi

jails=$(timeout 10 fail2ban-client status 2>/dev/null |
    awk -F: '/Jail list/ {gsub(/[ \t]/, "", $2); gsub(/,/, "\n", $2); print $2}')

if [ -z "$jails" ]; then
    echo "WARNING: fail2ban is running but no jails are enabled"
    exit 2
fi

jail_count=0
total_banned=0
details=""
while IFS= read -r jail; do
    [ -z "$jail" ] && continue
    jail_count=$((jail_count + 1))
    jail_status=$(timeout 10 fail2ban-client status "$jail" 2>/dev/null)
    banned=$(echo "$jail_status" | awk -F: '/Currently banned/ {gsub(/[ \t]/, "", $2); print $2}')
    total=$(echo "$jail_status" | awk -F: '/Total banned/ {gsub(/[ \t]/, "", $2); print $2}')
    banned="${banned:-0}"
    total_banned=$((total_banned + banned))
    details+=$(printf '  %-20s %5s banned now  %6s total' "$jail" "$banned" "${total:-0}")$'\n'
done <<< "$jails"

echo "OK: fail2ban running with $jail_count jail(s), $total_banned IP(s) currently banned"
printf '%s' "$details"
exit 0
