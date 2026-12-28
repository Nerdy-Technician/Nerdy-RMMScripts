#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Repository Health
# DESCRIPTION: Refreshes package metadata (apt-get update / dnf makecache) and alerts on unreachable or failing repositories.
# MODIFIES:    No
# TIMEOUT:     300
# EXIT CODES:  0 OK | 1 Alert (repository errors) | 2 Warning (repository warnings)
# REQUIRES:    apt or dnf
#
set -uo pipefail

if command -v apt-get >/dev/null 2>&1; then
    manager="apt"
    output=$(DEBIAN_FRONTEND=noninteractive apt-get update 2>&1)
    rc=$?
    errors=$(printf '%s\n' "$output" | grep -E '^(Err:|E:)' || true)
    warnings=$(printf '%s\n' "$output" | grep -E '^W:' || true)
    repos=$(printf '%s\n' "$output" | grep -cE '^(Hit|Get):' || true)
elif command -v dnf >/dev/null 2>&1; then
    manager="dnf"
    output=$(dnf makecache --refresh -y 2>&1)
    rc=$?
    errors=$(printf '%s\n' "$output" | grep -iE '^(Error|Errors during|Failed to download|Curl error|Status code: [45])' || true)
    warnings=$(printf '%s\n' "$output" | grep -iE '(^Warning|Ignoring repositories|skip_if_unavailable)' || true)
    repos=$(dnf -q repolist --enabled 2>/dev/null | awk 'NR > 1' | grep -c . || true)
else
    echo "SKIP: neither apt nor dnf is available"
    exit 0
fi

if [ "$rc" -ne 0 ] || [ -n "$errors" ]; then
    echo "ALERT: repository errors during metadata refresh ($manager, exit $rc)"
    printf '%s\n' "${errors:-$(printf '%s\n' "$output" | tail -n 10)}"
    [ -n "$warnings" ] && printf '%s\n' "$warnings"
    exit 1
fi
if [ -n "$warnings" ]; then
    echo "WARNING: repository warnings during metadata refresh ($manager)"
    printf '%s\n' "$warnings"
    exit 2
fi
echo "OK: all repositories refreshed cleanly ($manager, $repos source(s))"
exit 0
