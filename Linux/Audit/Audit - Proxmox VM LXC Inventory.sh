#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Proxmox VM LXC Inventory
# DESCRIPTION: Lists the VMs and LXC containers on this Proxmox VE node with status and start-on-boot, and warns when an on-boot guest is not running.
# MODIFIES:    No
# TIMEOUT:     120
# ENV:         ONBOOT_CHECK=Yes   Yes = warn when a guest set to start on boot is not running
# EXIT CODES:  0 OK | 2 Warning
# REQUIRES:    Proxmox VE
#
set -uo pipefail

ONBOOT_CHECK="${ONBOOT_CHECK:-Yes}"

if ! command -v qm >/dev/null 2>&1 || ! command -v pct >/dev/null 2>&1; then
    echo "SKIP: this is not a Proxmox VE node (qm/pct not found)"
    exit 0
fi

rows=""
vm_total=0;  vm_running=0
ct_total=0;  ct_running=0
not_running_onboot=()

# onboot value (0/1) from a guest config.
onboot_of() {
    "$1" config "$2" 2>/dev/null | awk -F': ' '$1 == "onboot" {print $2; exit}'
}

# qm list: VMID NAME STATUS MEM(MB) BOOTDISK(GB) PID
while read -r vmid name status _; do
    [[ "$vmid" =~ ^[0-9]+$ ]] || continue
    onboot=$(onboot_of qm "$vmid")
    vm_total=$(( vm_total + 1 ))
    [ "$status" = "running" ] && vm_running=$(( vm_running + 1 ))
    [ "${onboot:-0}" = "1" ] && [ "$status" != "running" ] && not_running_onboot+=("VM $vmid ($name)")
    rows+=$(printf '%-8s %-6s %-28s %-10s %-6s' "$vmid" "VM" "$name" "$status" "$([ "${onboot:-0}" = "1" ] && echo yes || echo no)")$'\n'
done < <(qm list 2>/dev/null)

# pct list: VMID Status Lock Name (Lock is usually empty, so read the name as the last field)
while read -r line; do
    vmid=$(awk '{print $1}' <<< "$line")
    [[ "$vmid" =~ ^[0-9]+$ ]] || continue
    status=$(awk '{print $2}' <<< "$line")
    name=$(awk '{print $NF}' <<< "$line")
    onboot=$(onboot_of pct "$vmid")
    ct_total=$(( ct_total + 1 ))
    [ "$status" = "running" ] && ct_running=$(( ct_running + 1 ))
    [ "${onboot:-0}" = "1" ] && [ "$status" != "running" ] && not_running_onboot+=("CT $vmid ($name)")
    rows+=$(printf '%-8s %-6s %-28s %-10s %-6s' "$vmid" "LXC" "$name" "$status" "$([ "${onboot:-0}" = "1" ] && echo yes || echo no)")$'\n'
done < <(pct list 2>/dev/null)

summary="$(hostname): $vm_total VM(s) ($vm_running running), $ct_total container(s) ($ct_running running)"
status=0
if [ "${ONBOOT_CHECK,,}" = "yes" ] && [ "${#not_running_onboot[@]}" -gt 0 ]; then
    echo "WARNING: $summary; ${#not_running_onboot[@]} start-on-boot guest(s) not running"
    printf '  not running: %s\n' "${not_running_onboot[@]}"
    status=2
else
    echo "OK: $summary"
fi

if [ -n "$rows" ]; then
    printf '%-8s %-6s %-28s %-10s %-6s\n' "ID" "TYPE" "NAME" "STATUS" "ONBOOT"
    printf '%s' "$rows" | sort -n
fi
exit "$status"
