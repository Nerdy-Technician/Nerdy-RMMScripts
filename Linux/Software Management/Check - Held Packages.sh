#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Held Packages
# DESCRIPTION: Lists packages held or version-locked (apt-mark hold / dnf versionlock) and warns when any are not in the allowed list.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         HELD_ALLOWED=   Space separated package names that are expected to be held
# EXIT CODES:  0 OK | 1 Error (could not query packages) | 2 Warning (unexpected held packages)
# REQUIRES:    apt or dnf
#
set -uo pipefail

HELD_ALLOWED="${HELD_ALLOWED:-}"

if command -v apt-mark >/dev/null 2>&1; then
    manager="apt"
    if ! held=$(apt-mark showhold 2>&1); then
        echo "ERROR: apt-mark showhold failed: $held"
        exit 1
    fi
elif command -v dnf >/dev/null 2>&1; then
    manager="dnf"
    # Lines look like "nginx-0:1.20.1-14.el9.*" (dnf4) or "Package name: nginx" (dnf5).
    held=$(dnf -q versionlock list 2>/dev/null |
        sed -nE 's/^Package name: *//p; s/^([A-Za-z0-9._+-]+)-[0-9]+:.*/\1/p' | sort -u)
else
    echo "SKIP: neither apt nor dnf is available"
    exit 0
fi

unexpected=()
expected=()
while read -r pkg; do
    [ -z "$pkg" ] && continue
    if [[ " $HELD_ALLOWED " == *" $pkg "* ]]; then
        expected+=("$pkg")
    else
        unexpected+=("$pkg")
    fi
done <<< "$held"

if [ "${#unexpected[@]}" -gt 0 ]; then
    echo "WARNING: ${#unexpected[@]} held package(s) not in HELD_ALLOWED ($manager)"
    printf 'held     %s\n' "${unexpected[@]}"
    [ "${#expected[@]}" -gt 0 ] && printf 'allowed  %s\n' "${expected[@]}"
    exit 2
fi

if [ "${#expected[@]}" -gt 0 ]; then
    echo "OK: only allowed packages are held ($manager)"
    printf 'allowed  %s\n' "${expected[@]}"
else
    echo "OK: no packages are held ($manager)"
fi
exit 0
