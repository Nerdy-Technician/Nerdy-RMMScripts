#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Outdated Packages
# DESCRIPTION: Counts packages with pending updates (and how many are security updates) and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         OUTDATED_WARN=10    Warning when more than this many updates are pending
# ENV:         OUTDATED_ALERT=50   Alert when more than this many updates are pending
# ENV:         REFRESH_INDEX=1     Refresh package metadata first (1/0)
# ENV:         LIST_PACKAGES=1     Print the list of upgradable packages (1/0)
# EXIT CODES:  0 OK | 1 Alert (or package query failed) | 2 Warning
# REQUIRES:    apt or dnf
#
set -uo pipefail

OUTDATED_WARN="${OUTDATED_WARN:-10}"
OUTDATED_ALERT="${OUTDATED_ALERT:-50}"
REFRESH_INDEX="${REFRESH_INDEX:-1}"
LIST_PACKAGES="${LIST_PACKAGES:-1}"

if command -v apt-get >/dev/null 2>&1; then
    manager="apt"
    if [ "$REFRESH_INDEX" = "1" ]; then
        DEBIAN_FRONTEND=noninteractive apt-get update -qq >/dev/null 2>&1 || echo "note: apt-get update reported errors, counts may be stale" >&2
    fi
    # "apt-get -s upgrade" is stable for scripting; Inst lines show the origin (e.g. jammy-security).
    if ! sim=$(apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null); then
        echo "ERROR: could not simulate upgrade"
        exit 1
    fi
    list=$(printf '%s\n' "$sim" | awk '/^Inst / {print $2, $3, $4, $5}')
    security=$(printf '%s\n' "$list" | grep -ci 'security' || true)
elif command -v dnf >/dev/null 2>&1; then
    manager="dnf"
    cache_opt=()
    [ "$REFRESH_INDEX" = "1" ] && cache_opt=(--refresh)
    list=$(dnf -q "${cache_opt[@]}" check-update 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 100 ]; then
        echo "ERROR: dnf check-update failed (exit $rc)"
        exit 1
    fi
    # Keep only package lines (name.arch version repo), drop "Obsoleting" sections.
    list=$(printf '%s\n' "$list" | awk 'NF == 3 && $1 ~ /\./ && !/^Obsoleting/')
    security=$(dnf -q updateinfo list --security 2>/dev/null | awk 'NF >= 3' | grep -c . || true)
else
    echo "SKIP: neither apt nor dnf is available"
    exit 0
fi

count=$(printf '%s\n' "$list" | grep -c . || true)
summary="$count update(s) pending, $security security ($manager)"

if [ "$count" -gt "$OUTDATED_ALERT" ]; then
    echo "ALERT: $summary - more than $OUTDATED_ALERT"
    status=1
elif [ "$count" -gt "$OUTDATED_WARN" ]; then
    echo "WARNING: $summary - more than $OUTDATED_WARN"
    status=2
else
    echo "OK: $summary"
    status=0
fi
[ "$LIST_PACKAGES" = "1" ] && [ "$count" -gt 0 ] && printf '%s\n' "$list"
exit "$status"
