#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Systemd Failed Units
# DESCRIPTION: Lists systemd units in the failed state, ignoring any configured exceptions, and alerts when one or more are found.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         FAILED_UNITS_IGNORE=   Units to ignore (comma separated, shell globs allowed, e.g. snapd*.service)
# EXIT CODES:  0 OK | 1 Alert
# REQUIRES:    systemd
#
set -uo pipefail

FAILED_UNITS_IGNORE="${FAILED_UNITS_IGNORE:-}"

if ! command -v systemctl >/dev/null 2>&1 || [ ! -d /run/systemd/system ]; then
    echo "SKIP: systemd is not running on this host"
    exit 0
fi

read -r -a ignore <<< "${FAILED_UNITS_IGNORE//,/ }"

failed=()
ignored=0
while read -r unit _; do
    [ -z "$unit" ] && continue
    skip=0
    for pattern in ${ignore[@]+"${ignore[@]}"}; do
        # shellcheck disable=SC2053  # pattern is intentionally a glob
        if [[ "$unit" == $pattern ]]; then
            skip=1
            break
        fi
    done
    if [ "$skip" -eq 1 ]; then
        ignored=$((ignored + 1))
    else
        failed+=("$unit")
    fi
done < <(systemctl list-units --state=failed --all --no-legend --plain --no-pager 2>/dev/null)

if [ "${#failed[@]}" -eq 0 ]; then
    if [ "$ignored" -gt 0 ]; then
        echo "OK: no failed systemd units ($ignored ignored)"
    else
        echo "OK: no failed systemd units"
    fi
    exit 0
fi

echo "ALERT: ${#failed[@]} failed systemd unit(s): ${failed[*]}"
for unit in "${failed[@]}"; do
    since=$(systemctl show -p StateChangeTimestamp --value "$unit" 2>/dev/null)
    result=$(systemctl show -p Result --value "$unit" 2>/dev/null)
    echo "--- $unit (result: ${result:-unknown}, since: ${since:-unknown})"
    journalctl -u "$unit" -n 3 --no-pager -q 2>/dev/null | cut -c1-200
done
exit 1
