#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Last Reboot
# DESCRIPTION: Reports the last boot time and uptime, alerts when uptime exceeds the thresholds and warns when a reboot is pending.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         UPTIME_WARN_DAYS=60   Warning threshold (days since last reboot)
# ENV:         UPTIME_ALERT_DAYS=90   Alert threshold (days since last reboot)
# ENV:         CHECK_REBOOT_REQUIRED=1   Set to 0 to ignore pending-reboot flags from package updates
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

UPTIME_WARN_DAYS="${UPTIME_WARN_DAYS:-60}"
UPTIME_ALERT_DAYS="${UPTIME_ALERT_DAYS:-90}"
CHECK_REBOOT_REQUIRED="${CHECK_REBOOT_REQUIRED:-1}"

uptime_seconds=$(awk '{print int($1)}' /proc/uptime 2>/dev/null)
if [ -z "$uptime_seconds" ]; then
    echo "ERROR: could not read /proc/uptime"
    exit 1
fi
uptime_days=$((uptime_seconds / 86400))
uptime_hours=$(((uptime_seconds % 86400) / 3600))
last_boot=$(date -d "@$(( $(date +%s) - uptime_seconds ))" '+%Y-%m-%d %H:%M:%S %Z')

# Pending reboot after updates: Debian/Ubuntu flag file, or needs-restarting on RHEL family.
reboot_reason=""
if [ "$CHECK_REBOOT_REQUIRED" = "1" ]; then
    if [ -f /var/run/reboot-required ]; then
        pkgs=$(paste -sd ' ' /var/run/reboot-required.pkgs 2>/dev/null)
        reboot_reason="reboot-required flag set${pkgs:+ by: $pkgs}"
    elif command -v needs-restarting >/dev/null 2>&1; then
        # Exit code 1 means a reboot is needed; anything else is treated as "no".
        timeout 30 needs-restarting -r >/dev/null 2>&1
        [ "$?" -eq 1 ] && reboot_reason="needs-restarting reports updated core packages"
    fi
fi

uptime_text="up ${uptime_days}d ${uptime_hours}h since $last_boot"
if [ "$uptime_days" -ge "$UPTIME_ALERT_DAYS" ]; then
    echo "ALERT: $uptime_text (limit ${UPTIME_ALERT_DAYS} days)"
    status=1
elif [ "$uptime_days" -ge "$UPTIME_WARN_DAYS" ]; then
    echo "WARNING: $uptime_text (limit ${UPTIME_WARN_DAYS} days)"
    status=2
elif [ -n "$reboot_reason" ]; then
    echo "WARNING: reboot pending, $uptime_text"
    status=2
else
    echo "OK: $uptime_text"
    status=0
fi

echo "Last boot: $last_boot"
echo "Uptime:    ${uptime_days} day(s) ${uptime_hours} hour(s)"
[ -n "$reboot_reason" ] && echo "Pending:   $reboot_reason"
exit "$status"
