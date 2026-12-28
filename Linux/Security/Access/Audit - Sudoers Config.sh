#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Sudoers Config
# DESCRIPTION: Validates sudoers syntax and file permissions, lists all rules including drop-ins, and warns on NOPASSWD rules not in the allowed list.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SUDOERS_NOPASSWD_ALLOWED=   Space or comma separated users/%groups allowed to have NOPASSWD rules
# EXIT CODES:  0 OK | 1 Alert (syntax error or insecure sudoers file permissions) | 2 Warning (unapproved NOPASSWD rules or !authenticate)
#
set -uo pipefail

SUDOERS_NOPASSWD_ALLOWED="${SUDOERS_NOPASSWD_ALLOWED:-}"
allowed=" ${SUDOERS_NOPASSWD_ALLOWED//,/ } "

if [ ! -f /etc/sudoers ]; then
    echo "SKIP: sudo is not installed (/etc/sudoers missing)"
    exit 0
fi
if [ ! -r /etc/sudoers ]; then
    echo "ERROR: /etc/sudoers is not readable (run as root)"
    exit 1
fi

alerts=()
warnings=()

files=(/etc/sudoers)
for f in /etc/sudoers.d/*; do
    # sudo ignores drop-ins containing a dot or ending in ~.
    [ -f "$f" ] || continue
    case "${f##*/}" in *.* | *~) continue ;; esac
    files+=("$f")
done

if command -v visudo >/dev/null 2>&1; then
    if ! check=$(visudo -c 2>&1); then
        alerts+=("visudo -c reports errors: $(printf '%s' "$check" | grep -viE 'parsed OK' | head -n 3 | paste -sd';' -)")
    fi
fi

for f in "${files[@]}"; do
    read -r perms owner < <(stat -c '%a %U' "$f")
    [ "$owner" != "root" ] && alerts+=("$f is owned by $owner (expected root)")
    [ $((8#$perms & 8#022)) -ne 0 ] && alerts+=("$f mode $perms is writable by group/others")
done

rules=""
for f in "${files[@]}"; do
    content=$(grep -vE '^[[:space:]]*(#|$)|^[[:space:]]*@?include' "$f" 2>/dev/null)
    [ -z "$content" ] && continue
    rules+="--- $f"$'\n'"$content"$'\n'
    while IFS= read -r line; do
        if [[ "$line" =~ ^[[:space:]]*Defaults ]]; then
            [[ "$line" == *'!authenticate'* ]] && warnings+=("authentication disabled in $f: $line")
            continue
        fi
        [[ "$line" == *NOPASSWD* ]] || continue
        who=$(printf '%s' "$line" | awk '{print $1}')
        if [[ "$allowed" != *" $who "* ]]; then
            warnings+=("NOPASSWD for $who in $f: $(printf '%s' "$line" | tr -s ' \t' ' ')")
        fi
    done <<< "$content"
done

if [ "${#alerts[@]}" -gt 0 ]; then
    echo "ALERT: ${#alerts[@]} sudoers problem(s), ${#warnings[@]} unapproved NOPASSWD rule(s)"
    status=1
elif [ "${#warnings[@]}" -gt 0 ]; then
    echo "WARNING: ${#warnings[@]} NOPASSWD rule(s) not in SUDOERS_NOPASSWD_ALLOWED"
    status=2
else
    echo "OK: sudoers valid, ${#files[@]} file(s), no unapproved NOPASSWD rules"
    status=0
fi
[ "${#alerts[@]}" -gt 0 ] && printf 'ALERT    %s\n' "${alerts[@]}"
[ "${#warnings[@]}" -gt 0 ] && printf 'WARNING  %s\n' "${warnings[@]}"
printf '%s' "$rules"
exit "$status"
