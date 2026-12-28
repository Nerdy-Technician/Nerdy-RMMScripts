#!/usr/bin/env bash
#
# SYNOPSIS:    Network - ARP Table
# DESCRIPTION: Lists the IPv4/IPv6 neighbour (ARP/NDP) table with a count of reachable and failed entries.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 OK | 1 Error (table could not be read)
#
set -uo pipefail

if ! command -v ip >/dev/null 2>&1; then
    echo "ERROR: iproute2 (ip) is not installed"
    exit 1
fi

if ! table=$(ip neigh show 2>&1); then
    echo "ERROR: could not read neighbour table: $table"
    exit 1
fi

total=$(printf '%s\n' "$table" | grep -c . || true)
failed=$(printf '%s\n' "$table" | grep -cE 'FAILED|INCOMPLETE' || true)

echo "OK: $total neighbour entries ($failed failed/incomplete)"
printf '%-40s %-10s %-19s %s\n' "ADDRESS" "DEVICE" "MAC" "STATE"
printf '%s\n' "$table" | awk 'NF {
    addr = $1; dev = "-"; mac = "-"; state = $NF
    for (i = 2; i < NF; i++) { if ($i == "dev") dev = $(i + 1); if ($i == "lladdr") mac = $(i + 1) }
    printf "%-40s %-10s %-19s %s\n", addr, dev, mac, state
}'
exit 0
