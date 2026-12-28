#!/usr/bin/env bash
#
# SYNOPSIS:    Security - Firewall Status
# DESCRIPTION: Detects the active firewall (UFW, firewalld, nftables or iptables), shows its rules and alerts when none is active.
# MODIFIES:    No
# TIMEOUT:     30
# EXIT CODES:  0 OK (a firewall is active) | 1 Alert (no active firewall found)
#
set -uo pipefail

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
    echo "OK: UFW is active"
    ufw status verbose
    exit 0
fi

if command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    echo "OK: firewalld is running (default zone: $(firewall-cmd --get-default-zone 2>/dev/null))"
    firewall-cmd --list-all
    exit 0
fi

# Raw nftables / iptables: count it as a firewall only when the INPUT path filters something.
if command -v nft >/dev/null 2>&1; then
    input_chains=$(nft list ruleset 2>/dev/null | grep -cE 'hook input .* policy (drop|reject)' || true)
    input_rules=$(nft list ruleset 2>/dev/null | awk '/hook input/ {in_c = 1; next} in_c && /^\s*}/ {in_c = 0} in_c && NF' | grep -cE 'drop|reject|accept' || true)
    if [ "$input_chains" -gt 0 ] || [ "$input_rules" -gt 0 ]; then
        echo "OK: nftables input filtering is active"
        nft list ruleset 2>/dev/null
        exit 0
    fi
fi

if command -v iptables >/dev/null 2>&1; then
    policy=$(iptables -S INPUT 2>/dev/null | awk '/^-P INPUT/ {print $3}')
    rules=$(iptables -S INPUT 2>/dev/null | grep -c '^-A INPUT' || true)
    if [ "$policy" = "DROP" ] || [ "$policy" = "REJECT" ] || [ "$rules" -gt 0 ]; then
        echo "OK: iptables INPUT filtering is active (policy ${policy:-?}, $rules rule(s))"
        iptables -L INPUT -n -v --line-numbers 2>/dev/null
        exit 0
    fi
fi

echo "ALERT: no active firewall found (UFW, firewalld, nftables or iptables INPUT rules)"
exit 1
