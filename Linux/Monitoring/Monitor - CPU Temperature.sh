#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - CPU Temperature
# DESCRIPTION: Reads CPU temperature sensors from the kernel (or lm-sensors) and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         CPU_TEMP_WARN=70   Warning threshold (degrees C)
# ENV:         CPU_TEMP_ALERT=85   Alert threshold (degrees C)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

CPU_TEMP_WARN="${CPU_TEMP_WARN:-70}"
CPU_TEMP_ALERT="${CPU_TEMP_ALERT:-85}"

readings=""   # lines of "<degrees C> <label>"

# 1) hwmon drivers for CPU packages/cores (Intel coretemp, AMD k10temp/zenpower, ARM SoCs).
for hw in /sys/class/hwmon/hwmon*; do
    [ -r "$hw/name" ] || continue
    name=$(cat "$hw/name" 2>/dev/null)
    case "$name" in
        coretemp|k10temp|zenpower|cpu_thermal|soc_thermal|cpu*) ;;
        *) continue ;;
    esac
    for input in "$hw"/temp*_input; do
        [ -r "$input" ] || continue
        millideg=$(cat "$input" 2>/dev/null) || continue
        label=$(cat "${input%_input}_label" 2>/dev/null || basename "${input%_input}")
        readings+="$((millideg / 1000)) $name/$label"$'\n'
    done
done

# 2) ACPI thermal zones that describe the CPU.
if [ -z "$readings" ]; then
    for zone in /sys/class/thermal/thermal_zone*; do
        [ -r "$zone/type" ] || continue
        type=$(cat "$zone/type" 2>/dev/null)
        case "$type" in
            x86_pkg_temp|cpu*|soc*|acpitz) ;;
            *) continue ;;
        esac
        millideg=$(cat "$zone/temp" 2>/dev/null) || continue
        readings+="$((millideg / 1000)) $type"$'\n'
    done
fi

# 3) lm-sensors as a last resort: only current readings ("temp1: +45.0°C  (high = ...)").
if [ -z "$readings" ] && command -v sensors >/dev/null 2>&1; then
    readings=$(sensors 2>/dev/null | awk -F: '/°C/ {
        if (match($2, /[+-][0-9]+(\.[0-9]+)?°C/)) {
            v = substr($2, RSTART, RLENGTH); gsub(/[+°C]/, "", v); printf "%d %s\n", v, $1 }
        }')
fi

readings=$(printf '%s' "$readings" | awk 'NF >= 2 && $1 > 0 && $1 < 150')
if [ -z "$readings" ]; then
    echo "SKIP: no CPU temperature sensors found (virtual machine or unsupported hardware)"
    exit 0
fi

max_temp=$(printf '%s\n' "$readings" | sort -rn | awk 'NR == 1 {print $1}')
max_label=$(printf '%s\n' "$readings" | sort -rn | awk 'NR == 1 {$1 = ""; sub(/^ /, ""); print}')

if [ "$max_temp" -ge "$CPU_TEMP_ALERT" ]; then
    echo "ALERT: CPU temperature ${max_temp}C on $max_label (limit ${CPU_TEMP_ALERT}C)"
    status=1
elif [ "$max_temp" -ge "$CPU_TEMP_WARN" ]; then
    echo "WARNING: CPU temperature ${max_temp}C on $max_label (limit ${CPU_TEMP_WARN}C)"
    status=2
else
    echo "OK: CPU temperature ${max_temp}C (hottest: $max_label)"
    status=0
fi
printf '%s\n' "$readings" | sort -rn | awk '{t = $1; $1 = ""; printf "  %4sC %s\n", t, $0}'
exit "$status"
