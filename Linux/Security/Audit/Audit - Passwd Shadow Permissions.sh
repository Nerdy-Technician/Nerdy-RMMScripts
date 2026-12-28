#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Passwd Shadow Permissions
# DESCRIPTION: Verifies ownership and permissions of /etc/passwd, /etc/group, /etc/shadow and /etc/gshadow and alerts when they are too open.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 OK | 1 Alert (insecure ownership/permissions or file missing)
#
set -uo pipefail

issues=()
details=""

# check FILE FORBIDDEN_MASK ALLOWED_GROUPS
#   FORBIDDEN_MASK: octal permission bits that must not be set
#   ALLOWED_GROUPS: space separated groups allowed to own the file
check() {
    local file="$1" mask="$2" groups="$3" perms owner group
    if [ ! -e "$file" ]; then
        issues+=("$file is missing")
        return
    fi
    read -r perms owner group < <(stat -c '%a %U %G' "$file")
    details+=$(printf '%-14s %4s  %s:%s' "$file" "$perms" "$owner" "$group")$'\n'
    if [ $((8#$perms & 8#$mask)) -ne 0 ]; then
        issues+=("$file mode $perms is too permissive (bits $(printf '%04o' $((8#$perms & 8#$mask))) must not be set)")
    fi
    [ "$owner" != "root" ] && issues+=("$file is owned by $owner (expected root)")
    [[ " $groups " == *" $group "* ]] || issues+=("$file group is $group (expected one of: $groups)")
}

# passwd/group: world-readable is expected, but nobody except root may write (no group/other write, no exec/special bits).
check /etc/passwd 7133 "root"
check /etc/group 7133 "root"
# shadow/gshadow: no access for others, group read only (Debian group "shadow"; RHEL uses 000/root).
check /etc/shadow 7137 "root shadow"
check /etc/gshadow 7137 "root shadow"

if [ "${#issues[@]}" -gt 0 ]; then
    echo "ALERT: ${#issues[@]} account file permission issue(s)"
    printf '  - %s\n' "${issues[@]}"
    printf '%s' "$details"
    exit 1
fi
echo "OK: account file ownership and permissions are correct"
printf '%s' "$details"
exit 0
