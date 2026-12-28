#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Pending Security Updates
# DESCRIPTION: Counts pending security updates (apt, dnf/yum or zypper) and alerts above the thresholds. Refreshes stale apt package lists only.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         SEC_UPDATES_WARN=1          Warning when at least this many security updates are pending
# ENV:         SEC_UPDATES_ALERT=10        Alert when at least this many security updates are pending
# ENV:         APT_MAX_LIST_AGE_HOURS=24   apt only: run 'apt-get update' first if package lists are older than this (0 = never refresh)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
# Note: on apt systems the only change made is refreshing the package lists (apt-get update)
# when they are stale; nothing is installed. dnf/yum may refresh expired repository metadata
# as part of a normal query. zypper is queried with --no-refresh.
#
set -uo pipefail

SEC_UPDATES_WARN="${SEC_UPDATES_WARN:-1}"
SEC_UPDATES_ALERT="${SEC_UPDATES_ALERT:-10}"
APT_MAX_LIST_AGE_HOURS="${APT_MAX_LIST_AGE_HOURS:-24}"

run() {
    local secs="$1"; shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$secs" "$@"
    else
        "$@"
    fi
}

count=0
manager=""
packages=""
notes=()

if command -v apt-get >/dev/null 2>&1 && [ -d /var/lib/apt/lists ]; then
    manager="apt"
    export DEBIAN_FRONTEND=noninteractive

    newest=$(find /var/lib/apt/lists -maxdepth 1 -type f -name '*Packages*' -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1)
    newest="${newest%%.*}"
    now=$(date +%s)
    age_h=-1
    [ -n "$newest" ] && age_h=$(( (now - newest) / 3600 ))
    if [ "$APT_MAX_LIST_AGE_HOURS" -gt 0 ] && { [ "$age_h" -lt 0 ] || [ "$age_h" -ge "$APT_MAX_LIST_AGE_HOURS" ]; }; then
        if run 180 apt-get update -qq -o DPkg::Lock::Timeout=60 </dev/null >/dev/null 2>&1; then
            notes+=("package lists refreshed (were ${age_h}h old)")
        else
            notes+=("apt-get update failed; using package lists ${age_h}h old")
        fi
    else
        notes+=("package lists ${age_h}h old")
    fi

    # Inst lines look like: Inst libssl3 [3.0.2-0ubuntu1.10] (3.0.2-0ubuntu1.12 Ubuntu:22.04/jammy-security [amd64])
    sim=$(run 120 apt-get -s -o Debug::NoLocking=1 dist-upgrade </dev/null 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "ERROR: apt-get upgrade simulation failed (exit $rc)"
        exit 1
    fi
    packages=$(printf '%s\n' "$sim" | awk '/^Inst / && tolower($0) ~ /[-\/]security|debian-security/ {print $2}' | sort -u)

elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    if command -v dnf >/dev/null 2>&1; then manager="dnf"; else manager="yum"; fi
    out=$(run 240 "$manager" -q updateinfo list --security </dev/null 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ] && [ "$manager" = "dnf" ]; then
        out=$(run 240 dnf -q advisory list --security </dev/null 2>/dev/null)
        rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        echo "ERROR: '$manager updateinfo list --security' failed (exit $rc)"
        exit 1
    fi
    # Pick the field that looks like a package NEVRA (works for dnf4, dnf5 and yum column layouts).
    packages=$(printf '%s\n' "$out" | awk '{
        for (i = 1; i <= NF; i++) if ($i ~ /\.(x86_64|noarch|aarch64|i686|ppc64le|s390x|armv7hl)$/) { print $i; break }
    }' | sort -u)
    notes+=("from $manager updateinfo (needs errata metadata from the repositories)")

elif command -v zypper >/dev/null 2>&1; then
    manager="zypper"
    out=$(run 180 zypper --non-interactive --no-refresh --quiet list-patches --category security </dev/null 2>/dev/null)
    rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "ERROR: 'zypper list-patches' failed (exit $rc)"
        exit 1
    fi
    # Table: Repository | Name | Category | Severity | Interactive | Status | Summary
    packages=$(printf '%s\n' "$out" | awk -F'|' 'NF >= 6 && $0 ~ /needed/ {gsub(/^[ \t]+|[ \t]+$/, "", $2); gsub(/^[ \t]+|[ \t]+$/, "", $4); print $2 " (" $4 ")"}' | sort -u)
    notes+=("counted as security patches; repository metadata not refreshed")

else
    echo "SKIP: no supported package manager found (apt, dnf, yum, zypper)"
    exit 0
fi

[ -n "$packages" ] && count=$(printf '%s\n' "$packages" | grep -c .)

unit="security update(s)"
[ "$manager" = "zypper" ] && unit="security patch(es)"

if [ "$count" -ge "$SEC_UPDATES_ALERT" ]; then
    echo "ALERT: $count pending $unit ($manager)"
    status=1
elif [ "$count" -ge "$SEC_UPDATES_WARN" ] && [ "$count" -gt 0 ]; then
    echo "WARNING: $count pending $unit ($manager)"
    status=2
else
    echo "OK: $count pending $unit ($manager)"
    status=0
fi
for n in "${notes[@]}"; do
    echo "Note: $n"
done
if [ "$count" -gt 0 ]; then
    echo "Pending:"
    printf '%s\n' "$packages" | head -n 50 | sed 's/^/  /'
    [ "$count" -gt 50 ] && echo "  ... and $((count - 50)) more"
fi
exit "$status"
