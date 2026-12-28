#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Internet Speed
# DESCRIPTION: Runs a speed test (Ookla speedtest or speedtest-cli) and alerts when download/upload fall below the thresholds.
# MODIFIES:    No
# TIMEOUT:     180
# ENV:         DOWN_WARN_MBPS=0    Warning below this download speed in Mbit/s (0 disables)
# ENV:         DOWN_ALERT_MBPS=0   Alert below this download speed in Mbit/s (0 disables)
# ENV:         UP_WARN_MBPS=0      Warning below this upload speed in Mbit/s (0 disables)
# ENV:         UP_ALERT_MBPS=0     Alert below this upload speed in Mbit/s (0 disables)
# EXIT CODES:  0 OK | 1 Alert (below alert threshold or test failed) | 2 Warning
# REQUIRES:    speedtest (Ookla) or speedtest-cli
#
set -uo pipefail

DOWN_WARN_MBPS="${DOWN_WARN_MBPS:-0}"
DOWN_ALERT_MBPS="${DOWN_ALERT_MBPS:-0}"
UP_WARN_MBPS="${UP_WARN_MBPS:-0}"
UP_ALERT_MBPS="${UP_ALERT_MBPS:-0}"

# Both tools print "Download: <number> <unit>" / "Upload: <number> <unit>" in Mbit/s.
if command -v speedtest >/dev/null 2>&1 && speedtest --version 2>/dev/null | grep -qi ookla; then
    output=$(speedtest --accept-license --accept-gdpr 2>&1)
elif command -v speedtest-cli >/dev/null 2>&1; then
    output=$(speedtest-cli --simple --secure 2>&1)
else
    echo "SKIP: no speed test tool installed (install Ookla speedtest or speedtest-cli)"
    exit 0
fi

down=$(printf '%s\n' "$output" | awk '/Download:/ {print $2; exit}')
up=$(printf '%s\n' "$output" | awk '/Upload:/ {print $2; exit}')
latency=$(printf '%s\n' "$output" | awk '/(Ping|Latency):/ {for (i = 1; i <= NF; i++) if ($i ~ /^[0-9.]+$/) {print $i; exit}}')

if ! [[ "${down:-}" =~ ^[0-9.]+$ && "${up:-}" =~ ^[0-9.]+$ ]]; then
    echo "ERROR: speed test failed"
    printf '%s\n' "$output" | tail -n 5
    exit 1
fi

# below VALUE LIMIT -> true when LIMIT > 0 and VALUE < LIMIT
below() { awk -v v="$1" -v l="$2" 'BEGIN { exit !(l > 0 && v < l) }'; }

status=0
reasons=""
if below "$down" "$DOWN_ALERT_MBPS"; then status=1; reasons+=" download<${DOWN_ALERT_MBPS}"; fi
if below "$up" "$UP_ALERT_MBPS"; then status=1; reasons+=" upload<${UP_ALERT_MBPS}"; fi
if [ "$status" -eq 0 ]; then
    if below "$down" "$DOWN_WARN_MBPS"; then status=2; reasons+=" download<${DOWN_WARN_MBPS}"; fi
    if below "$up" "$UP_WARN_MBPS"; then status=2; reasons+=" upload<${UP_WARN_MBPS}"; fi
fi

summary="download ${down} Mbit/s, upload ${up} Mbit/s, latency ${latency:-?} ms"
case "$status" in
    1) echo "ALERT: $summary (${reasons# })" ;;
    2) echo "WARNING: $summary (${reasons# })" ;;
    *) echo "OK: $summary" ;;
esac
printf '%s\n' "$output" | grep -E 'Server|ISP|Hosted by|Result URL' || true
exit "$status"
