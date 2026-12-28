#!/usr/bin/env bash
#
# SYNOPSIS:    Check - DNS Resolution Latency
# DESCRIPTION: Resolves a list of hostnames through the system resolver and alerts on failures or slow lookups.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         HOSTS=google.com,cloudflare.com,github.com   Hostnames to resolve (comma or space separated)
# ENV:         DNS_LATENCY_WARN=300   Warning threshold per lookup (ms)
# ENV:         DNS_LATENCY_ALERT=1000   Alert threshold per lookup (ms)
# ENV:         DNS_TIMEOUT=5   Give up on a lookup after this many seconds
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

HOSTS="${HOSTS:-google.com,cloudflare.com,github.com}"
DNS_LATENCY_WARN="${DNS_LATENCY_WARN:-300}"
DNS_LATENCY_ALERT="${DNS_LATENCY_ALERT:-1000}"
DNS_TIMEOUT="${DNS_TIMEOUT:-5}"

read -r -a host_list <<< "${HOSTS//,/ }"
if [ "${#host_list[@]}" -eq 0 ]; then
    echo "ERROR: no hostnames configured in HOSTS"
    exit 1
fi

status=0
failed=0
slow=0
details=""
for host in "${host_list[@]}"; do
    start=$(date +%s%3N)
    if address=$(timeout "$DNS_TIMEOUT" getent ahosts "$host" 2>/dev/null | awk 'NR == 1 {print $1}') && [ -n "$address" ]; then
        latency=$(( $(date +%s%3N) - start ))
        level="ok"
        if [ "$latency" -ge "$DNS_LATENCY_ALERT" ]; then
            level="ALERT"; status=1; slow=$((slow + 1))
        elif [ "$latency" -ge "$DNS_LATENCY_WARN" ]; then
            level="WARNING"; [ "$status" -eq 0 ] && status=2; slow=$((slow + 1))
        fi
        details+=$(printf '%-8s %6s ms  %s -> %s' "$level" "$latency" "$host" "$address")$'\n'
    else
        status=1
        failed=$((failed + 1))
        details+=$(printf '%-8s %9s  %s' "ALERT" "failed" "$host")$'\n'
    fi
done

resolvers=$(awk '/^nameserver/ {print $2}' /etc/resolv.conf 2>/dev/null | paste -sd ' ' -)

if [ "$failed" -gt 0 ]; then
    echo "ALERT: $failed of ${#host_list[@]} hostname(s) failed to resolve"
elif [ "$status" -eq 1 ]; then
    echo "ALERT: $slow lookup(s) took ${DNS_LATENCY_ALERT} ms or longer"
elif [ "$status" -eq 2 ]; then
    echo "WARNING: $slow lookup(s) took ${DNS_LATENCY_WARN} ms or longer"
else
    echo "OK: all ${#host_list[@]} hostname(s) resolved in under ${DNS_LATENCY_WARN} ms"
fi
printf '%s' "$details"
echo "Resolvers: ${resolvers:-unknown}"
exit "$status"
