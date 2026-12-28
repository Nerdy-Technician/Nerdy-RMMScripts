#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Sudo Users
# DESCRIPTION: Lists accounts with root-level access (UID 0, sudo/wheel/admin group members, users named in sudoers) and flags unexpected ones.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SUDO_ALLOWED_USERS=   Space or comma separated accounts expected to have sudo (empty = report only)
# EXIT CODES:  0 OK | 1 Alert (UID 0 account other than root) | 2 Warning (admin accounts not in SUDO_ALLOWED_USERS)
#
set -uo pipefail

SUDO_ALLOWED_USERS="${SUDO_ALLOWED_USERS:-}"
allowed=" root ${SUDO_ALLOWED_USERS//,/ } "

declare -A via=()
add() { via["$1"]="${via[$1]:+${via[$1]}, }$2"; }

# UID 0 accounts.
while IFS=: read -r user _ uid _; do
    [ "$uid" = "0" ] && add "$user" "UID 0"
done < /etc/passwd

# Admin groups: supplementary members and users whose primary group it is.
for grp in sudo wheel admin; do
    entry=$(getent group "$grp") || continue
    gid=$(printf '%s' "$entry" | cut -d: -f3)
    members=$(printf '%s' "$entry" | cut -d: -f4)
    for m in ${members//,/ }; do add "$m" "group $grp"; done
    while IFS=: read -r user _ _ pgid _; do
        [ "$pgid" = "$gid" ] && add "$user" "primary group $grp"
    done < /etc/passwd
done

# Users (not %groups or aliases) granted rules directly in sudoers.
if [ -r /etc/sudoers ]; then
    sudoers_users=$(cat /etc/sudoers /etc/sudoers.d/* 2>/dev/null |
        grep -vE '^[[:space:]]*(#|$|Defaults|@?include|[A-Z_]+_Alias)' |
        awk '$1 !~ /^%/ && $1 != "root" && $1 != "ALL" {print $1}' | sort -u)
    for u in $sudoers_users; do
        getent passwd "$u" >/dev/null 2>&1 && add "$u" "sudoers rule"
    done
fi

alerts=()
unexpected=()
rows=""
for user in $(printf '%s\n' "${!via[@]}" | sort); do
    flag="ok"
    if [[ "${via[$user]}" == *"UID 0"* ]] && [ "$user" != "root" ]; then
        alerts+=("$user")
        flag="ALERT"
    elif [ -n "$SUDO_ALLOWED_USERS" ] && [[ "$allowed" != *" $user "* ]]; then
        unexpected+=("$user")
        flag="UNEXPECTED"
    fi
    rows+=$(printf '%-11s %-20s %s' "$flag" "$user" "${via[$user]}")$'\n'
done

if [ "${#alerts[@]}" -gt 0 ]; then
    echo "ALERT: UID 0 account(s) other than root: ${alerts[*]}"
    status=1
elif [ "${#unexpected[@]}" -gt 0 ]; then
    echo "WARNING: ${#unexpected[@]} admin account(s) not in SUDO_ALLOWED_USERS: ${unexpected[*]}"
    status=2
else
    echo "OK: ${#via[@]} account(s) with root-level access"
    status=0
fi
[ -r /etc/sudoers ] || echo "note: /etc/sudoers not readable, direct sudoers rules not checked (run as root)"
printf '%s' "$rows"
exit "$status"
