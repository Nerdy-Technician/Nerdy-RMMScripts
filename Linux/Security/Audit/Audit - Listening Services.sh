#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Listening Services
# DESCRIPTION: Lists services listening on non-loopback addresses with their process and warns on ports not in the allowed list.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         LISTEN_ALLOWED_PORTS=22   Space or comma separated ports expected to be exposed
# ENV:         LISTEN_INCLUDE_UDP=0      Also audit UDP sockets (1/0)
# EXIT CODES:  0 OK | 1 Error (sockets could not be read) | 2 Warning (unexpected exposed ports)
#
set -uo pipefail

LISTEN_ALLOWED_PORTS="${LISTEN_ALLOWED_PORTS:-22}"
LISTEN_INCLUDE_UDP="${LISTEN_INCLUDE_UDP:-0}"
allowed=" ${LISTEN_ALLOWED_PORTS//,/ } "

if ! command -v ss >/dev/null 2>&1; then
    echo "ERROR: ss (iproute2) is not installed"
    exit 1
fi

opts="-Htlnp"
[ "$LISTEN_INCLUDE_UDP" = "1" ] && opts="-Htulnp"
if ! sockets=$(ss "$opts" 2>&1); then
    echo "ERROR: could not list sockets: $sockets"
    exit 1
fi

# Columns: Netid (only with -u) State Recv-Q Send-Q Local:Port Peer:Port Process
rows=$(printf '%s\n' "$sockets" | awk -v udp="$LISTEN_INCLUDE_UDP" '
    NF {
        proto = "tcp"; local = $4
        if (udp == "1") { proto = $1; local = $5 }
        port = local; sub(/.*:/, "", port)
        addr = local; sub(/:[^:]*$/, "", addr); gsub(/[][]/, "", addr); sub(/%.*/, "", addr)
        if (addr ~ /^127\./ || addr == "::1" || local ~ /%lo:/) next
        proc = "-"
        if (match($0, /users:\(\("[^"]+",pid=[0-9]+/)) {
            s = substr($0, RSTART + 9, RLENGTH - 9); gsub(/"/, "", s); sub(/,pid=/, " pid ", s); proc = s
        }
        print proto, port, addr, proc
    }' | sort -u -k1,1 -k2,2n -k3,3)

unexpected=0
table=""
while read -r proto port addr proc; do
    [ -z "${port:-}" ] && continue
    if [[ "$allowed" == *" $port "* ]]; then
        flag="allowed"
    else
        flag="UNEXPECTED"
        unexpected=$((unexpected + 1))
    fi
    table+=$(printf '%-10s %-4s %-6s %-28s %s' "$flag" "$proto" "$port" "$addr" "$proc")$'\n'
done <<< "$rows"

exposed=$(printf '%s' "$table" | grep -c . || true)
if [ "$unexpected" -gt 0 ]; then
    echo "WARNING: $unexpected of $exposed exposed listener(s) not in LISTEN_ALLOWED_PORTS ($LISTEN_ALLOWED_PORTS)"
    status=2
else
    echo "OK: $exposed exposed listener(s), all on allowed ports"
    status=0
fi
if [ "$exposed" -gt 0 ]; then
    printf '%-10s %-4s %-6s %-28s %s\n' "STATUS" "PROTO" "PORT" "ADDRESS" "PROCESS"
    printf '%s' "$table"
fi
[ "$(id -u)" -ne 0 ] && echo "note: not running as root, process names may be missing"
exit "$status"
