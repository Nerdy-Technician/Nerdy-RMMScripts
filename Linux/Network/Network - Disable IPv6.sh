#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Disable IPv6
# DESCRIPTION: Disables IPv6 at runtime and persistently via sysctl, refusing if the host would lose its only connectivity.
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         IPV6_PERSIST=1   Also write /etc/sysctl.d/99-disable-ipv6.conf so the change survives reboot (1/0)
# ENV:         IPV6_FORCE=0     Disable even when there is no IPv4 default route or SSH sessions use IPv6 (1/0)
# EXIT CODES:  0 Success or already disabled | 1 Failed or refused
#
set -uo pipefail

IPV6_PERSIST="${IPV6_PERSIST:-1}"
IPV6_FORCE="${IPV6_FORCE:-0}"
CFG="/etc/sysctl.d/99-disable-ipv6.conf"

if [ ! -d /proc/sys/net/ipv6 ]; then
    echo "OK: IPv6 is not available in this kernel"
    exit 0
fi

runtime_off() {
    [ "$(sysctl -n net.ipv6.conf.all.disable_ipv6 2>/dev/null)" = "1" ] &&
        [ "$(sysctl -n net.ipv6.conf.default.disable_ipv6 2>/dev/null)" = "1" ]
}
persist_ok() {
    [ "$IPV6_PERSIST" != "1" ] ||
        { grep -qE '^\s*net\.ipv6\.conf\.all\.disable_ipv6\s*=\s*1' "$CFG" 2>/dev/null &&
          grep -qE '^\s*net\.ipv6\.conf\.default\.disable_ipv6\s*=\s*1' "$CFG" 2>/dev/null; }
}

if runtime_off && persist_ok; then
    echo "OK: IPv6 is already disabled"
    exit 0
fi

# Safety: never cut off the only path the RMM agent / SSH sessions use.
if [ "$IPV6_FORCE" != "1" ]; then
    if [ -z "$(ip -4 route show default 2>/dev/null)" ]; then
        echo "ERROR: refusing to disable IPv6 - host has no IPv4 default route (set IPV6_FORCE=1 to override)"
        exit 1
    fi
    v6_ssh=$(ss -Htn state established '( sport = :22 )' 2>/dev/null | awk '$3 ~ /^\[/ && $3 !~ /^\[::ffff:/' | wc -l)
    if [ "$v6_ssh" -gt 0 ]; then
        echo "ERROR: refusing to disable IPv6 - $v6_ssh SSH session(s) are connected over IPv6 (set IPV6_FORCE=1 to override)"
        exit 1
    fi
fi

if [ "$IPV6_PERSIST" = "1" ]; then
    if ! printf '%s\n' \
        "# Managed by RMM script 'Network - Disable IPv6'" \
        "net.ipv6.conf.all.disable_ipv6 = 1" \
        "net.ipv6.conf.default.disable_ipv6 = 1" > "$CFG"; then
        echo "ERROR: could not write $CFG"
        exit 1
    fi
fi

if ! sysctl -q -w net.ipv6.conf.all.disable_ipv6=1 || ! sysctl -q -w net.ipv6.conf.default.disable_ipv6=1; then
    echo "ERROR: sysctl failed to disable IPv6"
    exit 1
fi

if runtime_off; then
    if [ "$IPV6_PERSIST" = "1" ]; then
        echo "OK: IPv6 disabled (runtime and persistent in $CFG)"
    else
        echo "OK: IPv6 disabled (runtime only)"
    fi
    exit 0
fi
echo "ERROR: IPv6 still enabled after sysctl change"
exit 1
