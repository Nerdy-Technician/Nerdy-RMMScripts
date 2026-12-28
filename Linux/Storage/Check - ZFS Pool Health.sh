#!/usr/bin/env bash
#
# SYNOPSIS:    Check - ZFS Pool Health
# DESCRIPTION: Checks every ZFS pool for health state, capacity, device/data errors and last scrub age.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         ZFS_CAP_WARN=80         Warning threshold (% capacity used)
# ENV:         ZFS_CAP_ALERT=90        Alert threshold (% capacity used)
# ENV:         ZFS_SCRUB_MAX_DAYS=35   Warn when the last completed scrub is older than this (days, 0 = off)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    ZFS (zpool)
#
set -uo pipefail

ZFS_CAP_WARN="${ZFS_CAP_WARN:-80}"
ZFS_CAP_ALERT="${ZFS_CAP_ALERT:-90}"
ZFS_SCRUB_MAX_DAYS="${ZFS_SCRUB_MAX_DAYS:-35}"
CMD_TIMEOUT=30

run() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$CMD_TIMEOUT" "$@"
    else
        "$@"
    fi
}

if ! command -v zpool >/dev/null 2>&1; then
    echo "SKIP: zpool not found (ZFS is not installed)"
    exit 0
fi

pools=$(run zpool list -H -o name,health,capacity,size,allocated 2>/dev/null)
rc=$?
if [ "$rc" -ne 0 ]; then
    echo "ERROR: 'zpool list' failed (exit $rc)"
    exit 1
fi
if [ -z "$pools" ]; then
    echo "SKIP: no ZFS pools imported"
    exit 0
fi

status=0
problems=0
details=""
now=$(date +%s)

warn()  { [ "$status" -eq 0 ] && status=2; problems=$((problems + 1)); }
alert() { status=1; problems=$((problems + 1)); }

while IFS=$'\t' read -r name health cap size alloc; do
    [ -n "$name" ] || continue
    notes=()
    level="ok"
    cap_num="${cap%\%}"
    [[ "$cap_num" =~ ^[0-9]+$ ]] || cap_num=0

    case "$health" in
        ONLINE) ;;
        *) notes+=("state $health"); level="ALERT"; alert ;;
    esac

    if [ "$cap_num" -ge "$ZFS_CAP_ALERT" ]; then
        notes+=("capacity ${cap_num}% >= ${ZFS_CAP_ALERT}%"); level="ALERT"; alert
    elif [ "$cap_num" -ge "$ZFS_CAP_WARN" ]; then
        notes+=("capacity ${cap_num}% >= ${ZFS_CAP_WARN}%"); [ "$level" = "ok" ] && level="WARNING"; warn
    fi

    pstatus=$(run zpool status "$name" 2>/dev/null)

    # Data errors ("errors: No known data errors" is the healthy line).
    errline=$(printf '%s\n' "$pstatus" | awk '/^errors:/ {sub(/^errors:[ \t]*/, ""); print; exit}')
    if [ -n "$errline" ] && [ "$errline" != "No known data errors" ]; then
        notes+=("data errors: $errline"); level="ALERT"; alert
    fi

    # Device READ/WRITE/CKSUM counters in the config section.
    deverrs=$(printf '%s\n' "$pstatus" | awk '
        /^[ \t]*NAME[ \t]+STATE[ \t]+READ/ {incfg=1; next}
        incfg && /^[ \t]*$/ {incfg=0}
        incfg && NF >= 5 && ($3 != "0" || $4 != "0" || $5 != "0") && $3 ~ /^[0-9.]+[KMGT]?$/ {
            printf "%s(r=%s w=%s c=%s) ", $1, $3, $4, $5
        }')
    if [ -n "$deverrs" ]; then
        notes+=("device errors: ${deverrs% }"); [ "$level" = "ok" ] && level="WARNING"; warn
    fi

    # Scrub / resilver state.
    scan=$(printf '%s\n' "$pstatus" | awk '/^[ \t]*scan:/ {sub(/^[ \t]*scan:[ \t]*/, ""); print; exit}')
    if [[ "$scan" == *"resilver in progress"* ]]; then
        notes+=("resilver in progress"); [ "$level" = "ok" ] && level="WARNING"; warn
    elif [[ "$scan" == *"scrub in progress"* ]]; then
        notes+=("scrub in progress")
    elif [ "$ZFS_SCRUB_MAX_DAYS" -gt 0 ]; then
        if [[ "$scan" == *"scrub repaired"* ]] && [[ "$scan" == *" on "* ]]; then
            scrub_date="${scan##* on }"
            scrub_ts=$(date -d "$scrub_date" +%s 2>/dev/null || echo "")
            if [ -n "$scrub_ts" ]; then
                age_days=$(( (now - scrub_ts) / 86400 ))
                if [ "$age_days" -gt "$ZFS_SCRUB_MAX_DAYS" ]; then
                    notes+=("last scrub ${age_days}d ago > ${ZFS_SCRUB_MAX_DAYS}d"); [ "$level" = "ok" ] && level="WARNING"; warn
                else
                    notes+=("last scrub ${age_days}d ago")
                fi
            else
                notes+=("last scrub date unreadable: $scrub_date")
            fi
        elif [[ "$scan" == *"none requested"* ]] || [ -z "$scan" ]; then
            notes+=("never scrubbed"); [ "$level" = "ok" ] && level="WARNING"; warn
        else
            notes+=("scan: $scan")
        fi
    fi

    note_str=""
    if [ "${#notes[@]}" -gt 0 ]; then
        note_str=$(printf '%s; ' "${notes[@]}")
        note_str="${note_str%; }"
    fi
    details+=$(printf '%-8s %-16s %-9s %4s%% used (%s of %s)  %s' "$level" "$name" "$health" "$cap_num" "$alloc" "$size" "$note_str")$'\n'
done <<< "$pools"

pool_count=$(printf '%s\n' "$pools" | grep -c .)
case "$status" in
    1) echo "ALERT: $problems ZFS problem(s) across $pool_count pool(s)" ;;
    2) echo "WARNING: $problems ZFS issue(s) across $pool_count pool(s)" ;;
    *) echo "OK: $pool_count ZFS pool(s) healthy" ;;
esac
printf '%s' "$details"

xstatus=$(run zpool status -x 2>/dev/null)
if [ "$status" -ne 0 ] && [ -n "$xstatus" ] && [ "$xstatus" != "all pools are healthy" ]; then
    echo ""
    echo "zpool status -x:"
    printf '%s\n' "$xstatus" | head -n 60
fi
exit "$status"
