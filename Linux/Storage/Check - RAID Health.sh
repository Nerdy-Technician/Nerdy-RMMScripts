#!/usr/bin/env bash
#
# SYNOPSIS:    Check - RAID Health
# DESCRIPTION: Checks every mdadm software RAID array for degraded or failed members and resync/recovery in progress.
# MODIFIES:    No
# TIMEOUT:     30
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    Linux software RAID (md); mdadm recommended for extra detail
#
set -uo pipefail

CMD_TIMEOUT=15

run() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$CMD_TIMEOUT" "$@"
    else
        "$@"
    fi
}

if [ ! -r /proc/mdstat ]; then
    echo "SKIP: /proc/mdstat not present (no software RAID support loaded)"
    exit 0
fi

mdstat=$(cat /proc/mdstat 2>/dev/null)
arrays=$(printf '%s\n' "$mdstat" | awk '/^md[^ ]* *:/ {print $1}')
if [ -z "$arrays" ]; then
    echo "SKIP: no md software RAID arrays found"
    exit 0
fi

have_mdadm=0
command -v mdadm >/dev/null 2>&1 && have_mdadm=1

status=0
problems=0
details=""

warn()  { [ "$status" -eq 0 ] && status=2; problems=$((problems + 1)); }
alert() { status=1; problems=$((problems + 1)); }

while read -r md; do
    [ -n "$md" ] || continue
    notes=()
    level="ok"

    # The array's block in /proc/mdstat: its own line plus indented lines until the next blank line.
    block=$(printf '%s\n' "$mdstat" | awk -v md="$md" '
        $1 == md && $2 == ":" {inb=1; print; next}
        inb && /^[ \t]*$/ {exit}
        inb && /^md/ {exit}
        inb {print}')
    head_line=$(printf '%s\n' "$block" | head -n 1)
    raid_level=$(printf '%s\n' "$head_line" | grep -oE 'raid[0-9]+|linear|multipath' | head -n 1)
    [ -n "$raid_level" ] || raid_level="unknown"

    if [[ "$head_line" == *" inactive"* ]]; then
        notes+=("array inactive"); level="ALERT"; alert
    fi
    if [[ "$head_line" == *"(F)"* ]]; then
        failed=$(printf '%s\n' "$head_line" | grep -oE '[^ ]+\(F\)' | tr '\n' ' ')
        notes+=("failed member(s): ${failed% }"); level="ALERT"; alert
    fi

    counts=$(printf '%s\n' "$block" | grep -oE '\[[0-9]+/[0-9]+\]' | head -n 1)
    map=$(printf '%s\n' "$block" | grep -oE '\[[U_]+\]' | head -n 1)
    if [ -n "$counts" ]; then
        want="${counts#[}"; want="${want%%/*}"
        have="${counts##*/}"; have="${have%]}"
        if [ "$have" -lt "$want" ] || [[ "$map" == *"_"* ]]; then
            notes+=("degraded ${counts} ${map}"); level="ALERT"; alert
        fi
    fi

    progress=$(printf '%s\n' "$block" | grep -oE '(resync|recovery|reshape|check|repair) *= *[0-9.]+%' | head -n 1)
    if [ -z "$progress" ] && printf '%s\n' "$block" | grep -qE 'resync=(DELAYED|PENDING)'; then
        progress="resync pending"
    fi
    if [ -n "$progress" ]; then
        case "$progress" in
            check*|repair*) notes+=("scrub: $progress") ;;
            *) notes+=("in progress: $progress"); [ "$level" = "ok" ] && level="WARNING"; warn ;;
        esac
    fi

    if [ "$have_mdadm" -eq 1 ]; then
        detail=$(run mdadm --detail "/dev/$md" 2>/dev/null)
        state=$(printf '%s\n' "$detail" | awk -F' : ' '/^[ \t]*State :/ {print $2; exit}' | sed 's/[ \t]*$//')
        failed_devs=$(printf '%s\n' "$detail" | awk -F' : ' '/^[ \t]*Failed Devices :/ {print $2+0; exit}')
        if [ -n "$state" ]; then
            notes+=("state: $state")
            if [[ "$state" =~ (degraded|FAILED|[Ff]ailed|inactive|Not Started) ]] && [ "$level" != "ALERT" ]; then
                level="ALERT"; alert
            elif [[ "$state" =~ (resyncing|recovering|reshaping) ]] && [ "$level" = "ok" ]; then
                level="WARNING"; warn
            fi
        fi
        if [ -n "$failed_devs" ] && [ "$failed_devs" -gt 0 ] && [ "$level" != "ALERT" ]; then
            notes+=("failed devices: $failed_devs"); level="ALERT"; alert
        fi
    fi

    note_str=""
    if [ "${#notes[@]}" -gt 0 ]; then
        note_str=$(printf '%s; ' "${notes[@]}")
        note_str="${note_str%; }"
    fi
    details+=$(printf '%-8s /dev/%-8s %-8s %s' "$level" "$md" "$raid_level" "$note_str")$'\n'
done <<< "$arrays"

array_count=$(printf '%s\n' "$arrays" | grep -c .)
case "$status" in
    1) echo "ALERT: $problems RAID problem(s) across $array_count array(s)" ;;
    2) echo "WARNING: RAID resync/recovery in progress on $array_count array(s) checked" ;;
    *) echo "OK: $array_count software RAID array(s) healthy" ;;
esac
printf '%s' "$details"
[ "$have_mdadm" -eq 0 ] && echo "(mdadm not installed; status taken from /proc/mdstat only)"
exit "$status"
