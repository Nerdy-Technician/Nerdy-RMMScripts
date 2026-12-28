#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Reset Interfaces
# DESCRIPTION: Bounces (down/up) physical network interfaces via the active network manager and restores lost routes afterwards.
# MODIFIES:    Yes
# TIMEOUT:     120
# ENV:         RESET_IFACES=   Space separated interfaces to reset (empty = all physical interfaces that are up)
# ENV:         EXCLUDE_IFACES=^(lo|docker|veth|br-|virbr|tun|tap|wg|cali|flannel|cni)   Regex of interface names never reset
# ENV:         RESET_DELAY=2   Seconds to keep each interface down
# ENV:         RESET_WAIT=20   Seconds to wait for an interface to come back up
# EXIT CODES:  0 All interfaces reset and up | 1 Failed | 2 Some interfaces did not come back
#
set -uo pipefail

RESET_IFACES="${RESET_IFACES:-}"
EXCLUDE_IFACES="${EXCLUDE_IFACES:-^(lo|docker|veth|br-|virbr|tun|tap|wg|cali|flannel|cni)}"
RESET_DELAY="${RESET_DELAY:-2}"
RESET_WAIT="${RESET_WAIT:-20}"

# The link must never be left down: ignore hangups/termination while bouncing it.
trap '' HUP INT TERM

if [ -n "$RESET_IFACES" ]; then
    read -r -a ifaces <<< "$RESET_IFACES"
else
    ifaces=()
    for path in /sys/class/net/*; do
        name="${path##*/}"
        [ -e "$path/device" ] || continue                 # physical NICs only
        [ "$(cat "$path/operstate" 2>/dev/null)" = "up" ] || continue
        ifaces+=("$name")
    done
fi

details=""
targets=()
for i in "${ifaces[@]}"; do
    if [[ "$i" =~ $EXCLUDE_IFACES ]]; then
        details+="skipped $i (excluded)"$'\n'
    elif [ ! -e "/sys/class/net/$i" ]; then
        details+="skipped $i (no such interface)"$'\n'
    else
        targets+=("$i")
    fi
done
if [ "${#targets[@]}" -eq 0 ]; then
    echo "ERROR: no interfaces to reset"
    printf '%s' "$details"
    exit 1
fi

nm_managed() {
    command -v nmcli >/dev/null 2>&1 && systemctl is-active --quiet NetworkManager 2>/dev/null &&
        nmcli -t -f DEVICE,STATE device status 2>/dev/null | grep -qE "^$1:(connected|connecting)"
}
networkd_managed() {
    command -v networkctl >/dev/null 2>&1 && systemctl is-active --quiet systemd-networkd 2>/dev/null &&
        networkctl status "$1" 2>/dev/null | grep -qE 'State: .*\((configured|configuring)\)'
}

wait_up() {
    local i="$1" n=0
    while [ "$n" -lt "$RESET_WAIT" ]; do
        [ "$(cat "/sys/class/net/$i/operstate" 2>/dev/null)" = "up" ] && return 0
        sleep 1
        n=$((n + 1))
    done
    return 1
}

failed=0
for i in "${targets[@]}"; do
    # Save the routes through this interface so they can be restored if the manager does not.
    saved_routes=$(ip route show dev "$i" 2>/dev/null | grep -v ' proto kernel ')

    if nm_managed "$i"; then
        method="NetworkManager"
        conn=$(nmcli -g GENERAL.CONNECTION device show "$i" 2>/dev/null)
        { nmcli device disconnect "$i" >/dev/null 2>&1; sleep "$RESET_DELAY"
          if [ -n "$conn" ]; then nmcli connection up "$conn" >/dev/null 2>&1; else nmcli device connect "$i" >/dev/null 2>&1; fi; }
    elif networkd_managed "$i"; then
        method="systemd-networkd"
        { networkctl down "$i" >/dev/null 2>&1; sleep "$RESET_DELAY"; networkctl up "$i" >/dev/null 2>&1
          networkctl reconfigure "$i" >/dev/null 2>&1 || true; }
    else
        method="ip link"
        { ip link set dev "$i" down; sleep "$RESET_DELAY"; ip link set dev "$i" up; }
    fi

    if ! wait_up "$i"; then
        # Last resort: make sure the link is at least administratively up.
        ip link set dev "$i" up 2>/dev/null
        if ! wait_up "$i"; then
            details+="FAILED  $i ($method): did not come back up within ${RESET_WAIT}s"$'\n'
            failed=$((failed + 1))
            continue
        fi
    fi

    # Give DHCP a moment, then restore any static/default routes that disappeared.
    sleep 2
    restored=0
    while read -r route; do
        [ -z "$route" ] && continue
        if [ -z "$(ip route show "${route%% *}" dev "$i" 2>/dev/null)" ]; then
            # shellcheck disable=SC2086 # route is a list of ip-route arguments
            ip route replace $route dev "$i" 2>/dev/null && restored=$((restored + 1))
        fi
    done <<< "$(printf '%s\n' "$saved_routes" | sed -E 's/ dev [^ ]+//; s/ linkdown//')"
    note=""
    [ "$restored" -gt 0 ] && note=", restored $restored route(s)"
    details+="ok      $i ($method)$note"$'\n'
done

total="${#targets[@]}"
if [ "$failed" -eq "$total" ]; then
    echo "ERROR: none of $total interface(s) came back up"
    status=1
elif [ "$failed" -gt 0 ]; then
    echo "WARNING: $failed of $total interface(s) did not come back up"
    status=2
else
    echo "OK: reset $total interface(s): ${targets[*]}"
    status=0
fi
printf '%s' "$details"
exit "$status"
