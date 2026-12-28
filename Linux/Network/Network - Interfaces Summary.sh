#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Interfaces Summary
# DESCRIPTION: Lists network interfaces with state, MAC, MTU, speed and IP addresses.
# MODIFIES:    No
# TIMEOUT:     15
# ENV:         SHOW_DOWN=0   Include interfaces that are down (1/0)
# ENV:         HIDE_IFACES=^veth   Regex of interface names to leave out of the table (empty = show all)
# EXIT CODES:  0 OK | 1 Error (interfaces could not be read)
#
set -uo pipefail

SHOW_DOWN="${SHOW_DOWN:-0}"
HIDE_IFACES="${HIDE_IFACES-^veth}"

if ! command -v ip >/dev/null 2>&1; then
    echo "ERROR: iproute2 (ip) is not installed"
    exit 1
fi

up=0
total=0
rows=""
for path in /sys/class/net/*; do
    iface="${path##*/}"
    state=$(cat "$path/operstate" 2>/dev/null || echo unknown)
    total=$((total + 1))
    [ "$state" = "up" ] && up=$((up + 1))
    [ -n "$HIDE_IFACES" ] && [[ "$iface" =~ $HIDE_IFACES ]] && continue
    if [ "$SHOW_DOWN" != "1" ] && [ "$state" != "up" ] && [ "$iface" != "lo" ]; then
        continue
    fi
    mac=$(cat "$path/address" 2>/dev/null || echo -)
    mtu=$(cat "$path/mtu" 2>/dev/null || echo -)
    speed=$(cat "$path/speed" 2>/dev/null || true)
    [[ "$speed" =~ ^[0-9]+$ ]] && [ "$speed" -gt 0 ] && speed="${speed}Mb" || speed="-"
    addrs=$(ip -o addr show dev "$iface" 2>/dev/null | awk '{printf "%s ", $4}')
    rows+=$(printf '%-16s %-8s %-19s %-6s %-8s %s' "$iface" "$state" "$mac" "$mtu" "$speed" "${addrs:--}")$'\n'
done

if [ "$total" -eq 0 ]; then
    echo "ERROR: no network interfaces found"
    exit 1
fi

echo "OK: $up of $total interface(s) up"
printf '%-16s %-8s %-19s %-6s %-8s %s\n' "INTERFACE" "STATE" "MAC" "MTU" "SPEED" "ADDRESSES"
printf '%s' "$rows"
exit 0
