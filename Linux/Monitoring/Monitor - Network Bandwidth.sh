#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Network Bandwidth
# DESCRIPTION: Samples receive/transmit throughput on an interface and alerts when it exceeds a share of link speed or a fixed Mbit/s limit.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         IFACE=   Interface to measure (default: the interface of the default route)
# ENV:         NET_SAMPLE_SECONDS=5   Length of the sample (seconds)
# ENV:         NET_UTIL_WARN=80   Warning threshold (% of link speed, when the speed is known)
# ENV:         NET_UTIL_ALERT=95   Alert threshold (% of link speed, when the speed is known)
# ENV:         NET_WARN_MBPS=0   Warning threshold in Mbit/s for either direction (0 = off)
# ENV:         NET_ALERT_MBPS=0   Alert threshold in Mbit/s for either direction (0 = off)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

NET_SAMPLE_SECONDS="${NET_SAMPLE_SECONDS:-5}"
NET_UTIL_WARN="${NET_UTIL_WARN:-80}"
NET_UTIL_ALERT="${NET_UTIL_ALERT:-95}"
NET_WARN_MBPS="${NET_WARN_MBPS:-0}"
NET_ALERT_MBPS="${NET_ALERT_MBPS:-0}"

IFACE="${IFACE:-}"
if [ -z "$IFACE" ]; then
    IFACE=$(ip -o route show default 2>/dev/null | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
fi
if [ -z "$IFACE" ]; then
    echo "SKIP: no default route found; set IFACE to choose an interface"
    exit 0
fi

stats="/sys/class/net/$IFACE/statistics"
if [ ! -r "$stats/rx_bytes" ]; then
    echo "ERROR: interface $IFACE not found"
    exit 1
fi

rx1=$(cat "$stats/rx_bytes"); tx1=$(cat "$stats/tx_bytes")
sleep "$NET_SAMPLE_SECONDS"
rx2=$(cat "$stats/rx_bytes"); tx2=$(cat "$stats/tx_bytes")

# Link speed in Mbit/s; virtual NICs report -1 or nothing.
speed=$(cat "/sys/class/net/$IFACE/speed" 2>/dev/null)
case "$speed" in ''|-*|*[!0-9]*) speed=0 ;; esac

read -r rx_mbps tx_mbps peak_pct level <<< "$(awk \
    -v rx=$((rx2 - rx1)) -v tx=$((tx2 - tx1)) -v s="$NET_SAMPLE_SECONDS" -v speed="$speed" \
    -v uw="$NET_UTIL_WARN" -v ua="$NET_UTIL_ALERT" -v mw="$NET_WARN_MBPS" -v ma="$NET_ALERT_MBPS" 'BEGIN {
        r = rx * 8 / s / 1000000; t = tx * 8 / s / 1000000
        peak = (r > t) ? r : t
        pct = (speed > 0) ? peak * 100 / speed : -1
        lvl = 0
        if ((pct >= 0 && pct >= ua) || (ma > 0 && peak >= ma)) lvl = 1
        else if ((pct >= 0 && pct >= uw) || (mw > 0 && peak >= mw)) lvl = 2
        printf "%.2f %.2f %.1f %d", r, t, pct, lvl }')"

link="unknown speed"
[ "$speed" -gt 0 ] && link="${speed} Mbit/s link, peak ${peak_pct}%"
summary="$IFACE RX ${rx_mbps} Mbit/s, TX ${tx_mbps} Mbit/s over ${NET_SAMPLE_SECONDS}s ($link)"

case "$level" in
    1) echo "ALERT: $summary" ;;
    2) echo "WARNING: $summary" ;;
    *) echo "OK: $summary" ;;
esac
echo "Interface: $IFACE  state: $(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null)"
echo "Errors (rx/tx): $(cat "$stats/rx_errors")/$(cat "$stats/tx_errors")  Drops (rx/tx): $(cat "$stats/rx_dropped")/$(cat "$stats/tx_dropped")"
exit "$level"
