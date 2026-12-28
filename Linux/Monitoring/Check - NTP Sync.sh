#!/usr/bin/env bash
#
# SYNOPSIS:    Check - NTP Sync
# DESCRIPTION: Verifies the system clock is synchronised via chrony, ntpd or systemd-timesyncd and warns when the offset is large.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         NTP_OFFSET_WARN_MS=500   Warning threshold for clock offset (ms, chrony/ntpd only)
# ENV:         NTP_OFFSET_ALERT_MS=5000   Alert threshold for clock offset (ms, chrony/ntpd only)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

NTP_OFFSET_WARN_MS="${NTP_OFFSET_WARN_MS:-500}"
NTP_OFFSET_ALERT_MS="${NTP_OFFSET_ALERT_MS:-5000}"

# Compare an absolute offset in ms against the thresholds and exit.
report_offset() { # source, offset_ms, detail
    local source="$1" offset="$2" detail="$3"
    local abs="${offset#-}"
    abs="${abs%%.*}"
    abs="${abs:-0}"
    if [ "$abs" -ge "$NTP_OFFSET_ALERT_MS" ]; then
        echo "ALERT: clock offset ${offset} ms via $source (limit ${NTP_OFFSET_ALERT_MS} ms)"
        status=1
    elif [ "$abs" -ge "$NTP_OFFSET_WARN_MS" ]; then
        echo "WARNING: clock offset ${offset} ms via $source (limit ${NTP_OFFSET_WARN_MS} ms)"
        status=2
    else
        echo "OK: clock synchronised via $source, offset ${offset} ms"
        status=0
    fi
    printf '%s\n' "$detail"
    exit "$status"
}

# chrony (default on RHEL family, common on Ubuntu)
if command -v chronyc >/dev/null 2>&1 && tracking=$(timeout 10 chronyc tracking 2>/dev/null); then
    leap=$(echo "$tracking" | awk -F': *' '/^Leap status/ {print $2}')
    if [ "$leap" = "Not synchronised" ] || echo "$tracking" | grep -q '^Reference ID *: 00000000'; then
        echo "ALERT: chrony is running but the clock is not synchronised"
        echo "$tracking"
        timeout 10 chronyc -n sources 2>/dev/null
        exit 1
    fi
    # "System time : 0.000012345 seconds fast of NTP time"
    offset_ms=$(echo "$tracking" | awk '/^System time/ {
        ms = $4 * 1000; if ($6 == "slow") ms = -ms; printf "%.1f", ms }')
    report_offset "chrony" "${offset_ms:-0}" "$tracking"
fi

# ntpd
if command -v ntpq >/dev/null 2>&1 && peers=$(timeout 10 ntpq -pn 2>/dev/null) && [ -n "$peers" ]; then
    sys_peer=$(echo "$peers" | awk '/^\*/ {print}')
    if [ -z "$sys_peer" ]; then
        echo "ALERT: ntpd is running but has no selected time source"
        echo "$peers"
        exit 1
    fi
    offset_ms=$(echo "$sys_peer" | awk '{print $9}')
    report_offset "ntpd" "${offset_ms:-0}" "$peers"
fi

# systemd-timesyncd or any client that sets the kernel sync flag
if command -v timedatectl >/dev/null 2>&1 && synced=$(timedatectl show -p NTPSynchronized --value 2>/dev/null); then
    ntp_enabled=$(timedatectl show -p NTP --value 2>/dev/null)
    if [ "$synced" = "yes" ]; then
        echo "OK: clock synchronised (systemd-timesyncd)"
        timedatectl timesync-status 2>/dev/null | head -n 12
        exit 0
    fi
    echo "ALERT: clock is not synchronised (NTP service enabled: ${ntp_enabled:-unknown})"
    timedatectl status 2>/dev/null
    exit 1
fi

echo "SKIP: no supported time sync client found (chrony, ntpd or systemd-timesyncd)"
exit 0
