#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Broken Packages
# DESCRIPTION: Checks the package database for broken dependencies and half-installed packages (apt/dpkg or dnf/rpm).
# MODIFIES:    No
# TIMEOUT:     120
# EXIT CODES:  0 OK | 1 Alert (broken or half-installed packages found)
# REQUIRES:    apt or dnf
#
set -uo pipefail

problems=""

if command -v dpkg >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
    manager="apt"
    if ! check=$(apt-get check -q -o Debug::NoLocking=1 2>&1); then
        problems+="--- apt-get check"$'\n'"$(printf '%s\n' "$check" | grep -vE '^(Reading|Building)')"$'\n'
    fi
    audit=$(dpkg --audit 2>&1)
    [ -n "$audit" ] && problems+="--- dpkg --audit"$'\n'"$audit"$'\n'
    # Any state other than installed (ii/hi), removed-with-config (rc) or not installed (un/pn).
    half=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 2>/dev/null | awk '$1 !~ /^(ii|rc|hi|un|pn)$/ {print}')
    [ -n "$half" ] && problems+="--- packages in an unfinished state"$'\n'"$half"$'\n'
elif command -v dnf >/dev/null 2>&1; then
    manager="dnf"
    if ! check=$(dnf -q check 2>&1) || [ -n "$check" ]; then
        problems+="--- dnf check"$'\n'"$check"$'\n'
    fi
    deps=$(rpm -Va --nofiles --nodigest --noscripts 2>/dev/null | grep -i 'unsatisfied\|missing' || true)
    [ -n "$deps" ] && problems+="--- rpm dependency verification"$'\n'"$deps"$'\n'
else
    echo "SKIP: neither apt nor dnf is available"
    exit 0
fi

if [ -n "$problems" ]; then
    echo "ALERT: broken or half-installed packages found ($manager)"
    printf '%s' "$problems"
    exit 1
fi
echo "OK: no broken packages ($manager)"
exit 0
