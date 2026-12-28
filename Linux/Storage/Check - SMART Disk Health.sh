#!/usr/bin/env bash
#
# SYNOPSIS:    Check - SMART Disk Health
# DESCRIPTION: Reads SMART health, sector/media error counters, NVMe wear and temperature for every SATA, SAS and NVMe disk.
# MODIFIES:    No
# TIMEOUT:     120
# ENV:         SMART_TEMP_WARN=55        Warning threshold for drive temperature (Celsius)
# ENV:         SMART_NVME_WEAR_WARN=80   Warning threshold for NVMe 'Percentage Used' (%)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    smartmontools (smartctl)
#
set -uo pipefail

SMART_TEMP_WARN="${SMART_TEMP_WARN:-55}"
SMART_NVME_WEAR_WARN="${SMART_NVME_WEAR_WARN:-80}"
CMD_TIMEOUT=30

run() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$CMD_TIMEOUT" "$@"
    else
        "$@"
    fi
}

if ! command -v smartctl >/dev/null 2>&1; then
    echo "SKIP: smartctl not found. Install smartmontools (Debian/Ubuntu: apt-get install smartmontools | RHEL/Fedora: dnf install smartmontools | SUSE: zypper install smartmontools)"
    exit 0
fi

# Lines like: /dev/sda -d sat # /dev/sda [SAT], ATA device
scan=$(run smartctl --scan 2>/dev/null | awk '$1 ~ /^\/dev\// {dtype=""; if ($2 == "-d") dtype=$3; print $1 "\t" dtype}')
if [ -z "$scan" ]; then
    echo "SKIP: smartctl found no disks to check"
    exit 0
fi

status=0
problems=0
checked=0
details=""

warn()  { [ "$status" -eq 0 ] && status=2; problems=$((problems + 1)); }
alert() { status=1; problems=$((problems + 1)); }

# Value after "Label:" in smartctl's key/value output, first number only.
field_num() {
    printf '%s\n' "$1" | awk -F: -v k="$2" '$1 == k {sub(/^[ \t]+/, "", $2); gsub(/,/, "", $2); gsub(/[^0-9].*$/, "", $2); print $2; exit}'
}

# RAW_VALUE (first number) of an ATA attribute by ID.
ata_raw() {
    printf '%s\n' "$1" | awk -v id="$2" '$1 == id && NF >= 10 {v=$10; gsub(/[^0-9].*$/, "", v); print v; exit}'
}

while IFS=$'\t' read -r dev dtype; do
    [ -n "$dev" ] || continue
    args=(-H -A -i)
    # Don't spin up sleeping disks (not applicable to NVMe).
    case "$dtype" in
        nvme*) ;;
        *) args+=(-n standby) ;;
    esac
    # --scan often reports SATA disks as plain "scsi"; let smartctl auto-detect those so
    # SATA disks get the ATA attribute table. Keep explicit types (sat, nvme, megaraid,N...).
    if [ -n "$dtype" ] && [ "$dtype" != "scsi" ]; then
        args+=(-d "$dtype")
    fi
    out=$(run smartctl "${args[@]}" "$dev" 2>&1)
    rc=$?

    model=$(printf '%s\n' "$out" | awk -F: '/^(Device Model|Model Number|Product):/ {sub(/^[ \t]+/, "", $2); print $2; exit}')
    [ -n "$model" ] || model="unknown model"
    label="$dev${dtype:+ ($dtype)}"

    if printf '%s\n' "$out" | grep -q "Device is in STANDBY mode"; then
        details+=$(printf '%-8s %-24s %s  in standby, not woken' "ok" "$label" "$model")$'\n'
        continue
    fi
    if printf '%s\n' "$out" | grep -qE "SMART support is:[ \t]+(Unavailable|Disabled)"; then
        details+=$(printf '%-8s %-24s %s  SMART not available/enabled' "info" "$label" "$model")$'\n'
        continue
    fi
    if [ $((rc & 2)) -ne 0 ] && ! printf '%s\n' "$out" | grep -qE "self-assessment test result|SMART Health Status"; then
        reason=$(printf '%s\n' "$out" | grep -iE "open|failed|unknown|error" | head -n 1)
        details+=$(printf '%-8s %-24s could not read SMART data: %s' "WARNING" "$label" "${reason:-smartctl exit $rc}")$'\n'
        warn
        continue
    fi

    checked=$((checked + 1))
    notes=()
    level="ok"
    temp=""

    health=$(printf '%s\n' "$out" | awk -F: '/self-assessment test result|SMART Health Status/ {sub(/^[ \t]+/, "", $2); print $2; exit}')
    if [ -n "$health" ]; then
        notes+=("health $health")
        case "$health" in
            PASSED|OK) ;;
            *) level="ALERT"; alert ;;
        esac
    fi
    if [ $((rc & 8)) -ne 0 ] && [ "$level" != "ALERT" ]; then
        notes+=("smartctl reports disk failing"); level="ALERT"; alert
    fi

    if printf '%s\n' "$out" | grep -q "^SMART/Health Information (NVMe"; then
        crit=$(printf '%s\n' "$out" | awk -F: '$1 == "Critical Warning" {gsub(/[ \t]/, "", $2); print $2; exit}')
        media=$(field_num "$out" "Media and Data Integrity Errors")
        used=$(field_num "$out" "Percentage Used")
        temp=$(field_num "$out" "Temperature")
        if [ -n "$crit" ] && [ "$crit" != "0x00" ]; then
            notes+=("NVMe critical warning $crit"); level="ALERT"; alert
        fi
        if [ -n "$media" ] && [ "$media" -gt 0 ]; then
            notes+=("media errors $media"); [ "$level" = "ok" ] && level="WARNING"; warn
        fi
        if [ -n "$used" ]; then
            if [ "$used" -ge "$SMART_NVME_WEAR_WARN" ]; then
                notes+=("wear ${used}% >= ${SMART_NVME_WEAR_WARN}%"); [ "$level" = "ok" ] && level="WARNING"; warn
            else
                notes+=("wear ${used}%")
            fi
        fi
    elif printf '%s\n' "$out" | grep -q "^ID# ATTRIBUTE_NAME"; then
        realloc=$(ata_raw "$out" 5)
        pending=$(ata_raw "$out" 197)
        uncorr=$(ata_raw "$out" 198)
        for pair in "reallocated:$realloc" "pending:$pending" "uncorrectable:$uncorr"; do
            name="${pair%%:*}"; val="${pair#*:}"
            if [ -n "$val" ] && [ "$val" -gt 0 ]; then
                notes+=("$name sectors $val"); [ "$level" = "ok" ] && level="WARNING"; warn
            fi
        done
        failing=$(printf '%s\n' "$out" | awk '$1 ~ /^[0-9]+$/ && NF >= 10 && $9 == "FAILING_NOW" {printf "%s ", $2}')
        if [ -n "$failing" ] && [ "$level" != "ALERT" ]; then
            notes+=("attribute failing now: ${failing% }"); level="ALERT"; alert
        fi
        temp=$(ata_raw "$out" 194)
        [ -n "$temp" ] || temp=$(ata_raw "$out" 190)
    else
        # SAS/SCSI devices.
        temp=$(field_num "$out" "Current Drive Temperature")
        grown=$(field_num "$out" "Elements in grown defect list")
        if [ -n "$grown" ] && [ "$grown" -gt 0 ]; then
            notes+=("grown defects $grown"); [ "$level" = "ok" ] && level="WARNING"; warn
        fi
    fi

    if [ -n "$temp" ] && [ "$temp" -gt 0 ]; then
        if [ "$temp" -ge "$SMART_TEMP_WARN" ]; then
            notes+=("temp ${temp}C >= ${SMART_TEMP_WARN}C"); [ "$level" = "ok" ] && level="WARNING"; warn
        else
            notes+=("temp ${temp}C")
        fi
    fi

    note_str=""
    if [ "${#notes[@]}" -gt 0 ]; then
        note_str=$(printf '%s; ' "${notes[@]}")
        note_str="${note_str%; }"
    fi
    details+=$(printf '%-8s %-24s %s  %s' "$level" "$label" "$model" "$note_str")$'\n'
done <<< "$scan"

if [ "$checked" -eq 0 ] && [ "$status" -eq 0 ]; then
    echo "SKIP: no disk exposes SMART data (virtual machine or unsupported controller?)"
    printf '%s' "$details"
    exit 0
fi

case "$status" in
    1) echo "ALERT: $problems SMART problem(s) found ($checked disk(s) checked)" ;;
    2) echo "WARNING: $problems SMART issue(s) found ($checked disk(s) checked)" ;;
    *) echo "OK: $checked disk(s) healthy" ;;
esac
printf '%s' "$details"
exit "$status"
