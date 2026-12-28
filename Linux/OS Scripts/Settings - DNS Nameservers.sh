#!/usr/bin/env bash
#
# SYNOPSIS:    Settings - DNS Nameservers
# DESCRIPTION: Sets the system DNS servers via systemd-resolved, NetworkManager or /etc/resolv.conf (whichever manages DNS) and shows the result.
# MODIFIES:    Yes
# TIMEOUT:     60
# ENV:         NAMESERVERS=1.1.1.1,8.8.8.8   DNS servers to use, separated by commas or spaces (IPv4 or IPv6)
# EXIT CODES:  0 Applied or already set | 1 Failed
#
set -uo pipefail

NAMESERVERS="${NAMESERVERS:-1.1.1.1,8.8.8.8}"
RESOLV="/etc/resolv.conf"

# Normalise to a space-separated list and validate each address.
servers=()
for ns in ${NAMESERVERS//,/ }; do
    if [[ "$ns" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || [[ "$ns" =~ ^[0-9A-Fa-f:]+:[0-9A-Fa-f:.]*$ ]]; then
        servers+=("$ns")
    else
        echo "ERROR: '$ns' is not a valid IPv4 or IPv6 address"
        exit 1
    fi
done
if [ "${#servers[@]}" -eq 0 ]; then
    echo "ERROR: NAMESERVERS is empty"
    exit 1
fi
list="${servers[*]}"

show_result() {
    echo "Current resolver configuration:"
    if command -v resolvectl >/dev/null 2>&1 && systemctl is-active --quiet systemd-resolved 2>/dev/null; then
        resolvectl dns 2>/dev/null | sed 's/^/  /'
    else
        grep -E '^(nameserver|search)' "$RESOLV" 2>/dev/null | sed 's/^/  /'
    fi
}

# --- systemd-resolved: /etc/resolv.conf points at the resolved stub or its generated file.
resolv_target=$(readlink -f "$RESOLV" 2>/dev/null)
if systemctl is-active --quiet systemd-resolved 2>/dev/null && [[ "$resolv_target" == /run/systemd/resolve/* ]]; then
    dropin_dir="/etc/systemd/resolved.conf.d"
    dropin="$dropin_dir/90-rmm-dns.conf"
    content=$(printf '# Managed by RMM (Settings - DNS Nameservers)\n[Resolve]\nDNS=%s\n' "$list")
    if [ -f "$dropin" ] && [ "$(cat "$dropin")" = "$content" ]; then
        echo "OK: DNS servers already set to $list (systemd-resolved)"
        show_result
        exit 0
    fi
    mkdir -p "$dropin_dir" && printf '%s\n' "$content" > "$dropin" || { echo "ERROR: failed to write $dropin"; exit 1; }
    if ! systemctl restart systemd-resolved; then
        echo "ERROR: systemd-resolved failed to restart after writing $dropin"
        exit 1
    fi
    echo "OK: DNS servers set to $list (systemd-resolved drop-in $dropin)"
    show_result
    exit 0
fi

# --- NetworkManager: set DNS on every active connection, ignore DHCP-provided DNS.
if command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null; then
    v4=(); v6=()
    for ns in "${servers[@]}"; do
        if [[ "$ns" == *:* ]]; then v6+=("$ns"); else v4+=("$ns"); fi
    done
    v4_list=$(IFS=' '; echo "${v4[*]:-}")
    v6_list=$(IFS=' '; echo "${v6[*]:-}")
    changed=0
    failed=0
    # Terse output is NAME:DEVICE with ':' inside names escaped as '\:'; devices never contain ':'.
    while IFS= read -r line; do
        con="${line%:*}"
        con="${con//\\:/:}"
        dev="${line##*:}"
        [ -n "$con" ] && [ -n "$dev" ] && [ "$dev" != "lo" ] || continue
        args=()
        [ -n "$v4_list" ] && args+=(ipv4.dns "$v4_list" ipv4.ignore-auto-dns yes)
        [ -n "$v6_list" ] && args+=(ipv6.dns "$v6_list" ipv6.ignore-auto-dns yes)
        if nmcli connection modify "$con" "${args[@]}" && nmcli device reapply "$dev" >/dev/null; then
            echo "  updated connection '$con' ($dev)"
            changed=$(( changed + 1 ))
        else
            echo "  FAILED to update connection '$con' ($dev)"
            failed=$(( failed + 1 ))
        fi
    done < <(nmcli -t -f NAME,DEVICE connection show --active 2>/dev/null)
    if [ "$failed" -gt 0 ] || [ "$changed" -eq 0 ]; then
        echo "ERROR: could not set DNS servers on all active NetworkManager connections"
        exit 1
    fi
    echo "OK: DNS servers set to $list on $changed NetworkManager connection(s)"
    show_result
    exit 0
fi

# --- Plain /etc/resolv.conf (no resolver manager running).
if [ -L "$RESOLV" ]; then
    echo "ERROR: $RESOLV is a symlink to $resolv_target, which is managed by another tool; not changing it"
    exit 1
fi
current=$(awk '/^nameserver/ {print $2}' "$RESOLV" 2>/dev/null | paste -sd ' ' -)
if [ "$current" = "$list" ]; then
    echo "OK: DNS servers already set to $list ($RESOLV)"
    show_result
    exit 0
fi
backup="${RESOLV}.bak.$(date +%Y%m%d%H%M%S)"
cp -p "$RESOLV" "$backup" 2>/dev/null || backup="(none, file did not exist)"
{
    grep -v '^[[:space:]]*nameserver' "$RESOLV" 2>/dev/null
    for ns in "${servers[@]}"; do
        echo "nameserver $ns"
    done
} > "${RESOLV}.rmmtmp" && cat "${RESOLV}.rmmtmp" > "$RESOLV"
rc=$?
rm -f "${RESOLV}.rmmtmp"
if [ "$rc" -ne 0 ]; then
    echo "ERROR: failed to write $RESOLV (backup: $backup)"
    exit 1
fi
echo "OK: DNS servers set to $list in $RESOLV (backup: $backup)"
show_result
exit 0
