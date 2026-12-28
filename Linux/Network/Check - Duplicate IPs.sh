#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Duplicate IPs
# DESCRIPTION: Runs ARP duplicate address detection for every IPv4 address on active interfaces and alerts on conflicts.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         DAD_COUNT=2   ARP probes sent per address
# ENV:         EXCLUDE_IFACES=^(lo|docker|veth|br-|virbr|tun|tap|wg|cali|flannel|cni)   Regex of interface names to skip
# EXIT CODES:  0 OK | 1 Alert (duplicate found or check failed)
# REQUIRES:    arping (iputils)
#
set -uo pipefail

DAD_COUNT="${DAD_COUNT:-2}"
EXCLUDE_IFACES="${EXCLUDE_IFACES:-^(lo|docker|veth|br-|virbr|tun|tap|wg|cali|flannel|cni)}"

if ! command -v arping >/dev/null 2>&1; then
    echo "SKIP: arping is not installed (package iputils-arping / iputils)"
    exit 0
fi
# Only the iputils arping supports -D (duplicate address detection) with these semantics.
if ! arping -V 2>&1 | grep -qi 'iputils'; then
    echo "SKIP: installed arping is not the iputils version (duplicate detection unsupported)"
    exit 0
fi

checked=0
duplicates=0
details=""

for path in /sys/class/net/*; do
    iface="${path##*/}"
    [[ "$iface" =~ $EXCLUDE_IFACES ]] && continue
    [ "$(cat "$path/operstate" 2>/dev/null)" = "up" ] || continue

    while read -r addr; do
        [ -z "$addr" ] && continue
        ip="${addr%%/*}"
        checked=$((checked + 1))
        # iputils arping -D exits 0 when nobody else answers for the address.
        if arping -q -D -c "$DAD_COUNT" -w "$((DAD_COUNT + 2))" -I "$iface" "$ip" >/dev/null 2>&1; then
            details+=$(printf 'ok         %-16s %s' "$ip" "$iface")$'\n'
        else
            duplicates=$((duplicates + 1))
            owner=$(arping -c 1 -w 2 -I "$iface" "$ip" 2>/dev/null | grep -oE '\[[0-9A-Fa-f:]{17}\]' | head -n 1)
            details+=$(printf 'DUPLICATE  %-16s %s  answered by %s' "$ip" "$iface" "${owner:-unknown MAC}")$'\n'
        fi
    done < <(ip -4 -o addr show dev "$iface" scope global 2>/dev/null | awk '{print $4}')
done

if [ "$checked" -eq 0 ]; then
    echo "OK: no global IPv4 addresses on active interfaces to check"
    exit 0
fi

if [ "$duplicates" -gt 0 ]; then
    echo "ALERT: $duplicates of $checked IPv4 address(es) are in use by another host"
    printf '%s' "$details"
    exit 1
fi

echo "OK: no duplicate IPv4 addresses detected ($checked checked)"
printf '%s' "$details"
exit 0
