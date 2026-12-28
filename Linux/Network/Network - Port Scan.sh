#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Port Scan
# DESCRIPTION: Lists listening ports on this host or scans the configured targets for open TCP ports (nmap, or bash fallback).
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         SCAN_TARGETS=localhost   Comma or space separated hosts/IPs to scan (localhost lists local listeners)
# ENV:         SCAN_PORTS=   Ports for remote scans, e.g. 22,80,443 or 1-1024 (empty = nmap top 1000 / common list)
# ENV:         SCAN_TIMEOUT=1   Seconds per port for the bash fallback scanner
# EXIT CODES:  0 Scan completed | 1 Error (target could not be scanned)
#
set -uo pipefail

SCAN_TARGETS="${SCAN_TARGETS:-localhost}"
SCAN_PORTS="${SCAN_PORTS:-}"
SCAN_TIMEOUT="${SCAN_TIMEOUT:-1}"
COMMON_PORTS="21 22 23 25 53 80 110 111 135 139 143 443 445 993 995 1433 1723 3306 3389 5432 5900 6379 8080 8443 9200 27017"

read -r -a targets <<< "${SCAN_TARGETS//,/ }"
if [ "${#targets[@]}" -eq 0 ]; then
    echo "ERROR: SCAN_TARGETS is empty"
    exit 1
fi

# Expand "22,80,8000-8005" into a space separated list for the fallback scanner.
expand_ports() {
    local spec="$1" part
    for part in ${spec//,/ }; do
        if [[ "$part" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            seq "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
        elif [[ "$part" =~ ^[0-9]+$ ]]; then
            echo "$part"
        fi
    done
}

scan_local() {
    echo "--- localhost: listening sockets"
    ss -H -tuln 2>/dev/null | awk '{printf "%-5s %s\n", $1, $5}' | sort -u -k2
}

scan_remote() {
    local target="$1" open=() port
    if command -v nmap >/dev/null 2>&1; then
        echo "--- $target: nmap"
        local args=(-Pn -T4 --open)
        [ -n "$SCAN_PORTS" ] && args+=(-p "$SCAN_PORTS")
        local out rc
        out=$(nmap "${args[@]}" "$target" 2>&1)
        rc=$?
        printf '%s\n' "$out" | grep -E '^[0-9]+/|^Nmap scan report|Host seems down|Failed|0 hosts up' || true
        return "$rc"
    fi
    if ! getent ahosts "$target" >/dev/null 2>&1; then
        echo "--- $target: cannot resolve host"
        return 1
    fi
    echo "--- $target: bash /dev/tcp scan (install nmap for a full scan)"
    local ports
    if [ -n "$SCAN_PORTS" ]; then ports=$(expand_ports "$SCAN_PORTS"); else ports="$COMMON_PORTS"; fi
    for port in $ports; do
        if timeout "$SCAN_TIMEOUT" bash -c 'exec 3<>"/dev/tcp/$0/$1"' "$target" "$port" 2>/dev/null; then
            open+=("$port")
        fi
    done
    if [ "${#open[@]}" -gt 0 ]; then
        printf '%s/tcp open\n' "${open[@]}"
    else
        echo "no open ports found in the scanned list"
    fi
}

errors=0
output=""
for t in "${targets[@]}"; do
    case "$t" in
        localhost | 127.0.0.1 | ::1) result=$(scan_local) || errors=$((errors + 1)) ;;
        *) result=$(scan_remote "$t") || errors=$((errors + 1)) ;;
    esac
    output+="$result"$'\n'
done

if [ "$errors" -gt 0 ]; then
    echo "ERROR: $errors of ${#targets[@]} target(s) could not be scanned"
    printf '%s' "$output"
    exit 1
fi
echo "OK: scanned ${#targets[@]} target(s): ${targets[*]}"
printf '%s' "$output"
exit 0
