#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Show DNS
# DESCRIPTION: Shows the configured DNS servers and search domains (resolv.conf, systemd-resolved, NetworkManager) and optionally tests resolution.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         DNS_TEST_NAME=   Host name to resolve as a test (empty = no test)
# EXIT CODES:  0 OK | 1 Error (no DNS servers configured or test lookup failed)
#
set -uo pipefail

DNS_TEST_NAME="${DNS_TEST_NAME:-}"

status=0
details=""

servers=$(awk '/^nameserver/ {print $2}' /etc/resolv.conf 2>/dev/null | paste -sd' ' -)
search=$(awk '/^(search|domain)/ {$1 = ""; print}' /etc/resolv.conf 2>/dev/null | xargs)
details+="--- /etc/resolv.conf$( [ -L /etc/resolv.conf ] && echo " -> $(readlink -f /etc/resolv.conf)")"$'\n'
details+="nameservers: ${servers:-(none)}"$'\n'
details+="search:      ${search:-(none)}"$'\n'

upstream=""
if command -v resolvectl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
    upstream=$(resolvectl dns 2>/dev/null | awk -F': ' 'NF > 1 && $2 != "" {print $2}' | tr ' ' '\n' | sort -u | paste -sd' ' -)
    details+=$'\n'"--- systemd-resolved (per link)"$'\n'
    details+="$(resolvectl dns 2>/dev/null)"$'\n'
    details+="$(resolvectl domain 2>/dev/null | awk -F': ' 'NF > 1 && $2 != ""')"$'\n'
fi

if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
    details+=$'\n'"--- NetworkManager"$'\n'
    details+="$(nmcli -t -f GENERAL.DEVICE,IP4.DNS,IP6.DNS,IP4.DOMAIN device show 2>/dev/null | grep -E 'DNS|DOMAIN|DEVICE' | grep -v ':$')"$'\n'
fi

if [ -n "$DNS_TEST_NAME" ]; then
    if result=$(getent ahosts "$DNS_TEST_NAME" 2>/dev/null | awk '{print $1}' | sort -u | paste -sd' ' -) && [ -n "$result" ]; then
        details+=$'\n'"--- test: $DNS_TEST_NAME -> $result"$'\n'
    else
        details+=$'\n'"--- test: $DNS_TEST_NAME -> FAILED to resolve"$'\n'
        status=1
    fi
fi

effective="${upstream:-$servers}"
if [ -z "$effective" ]; then
    echo "ERROR: no DNS servers configured"
    status=1
elif [ "$status" -ne 0 ]; then
    echo "ERROR: DNS servers ${effective} configured but $DNS_TEST_NAME does not resolve"
else
    echo "OK: DNS servers ${effective}"
fi
printf '%s' "$details"
exit "$status"
