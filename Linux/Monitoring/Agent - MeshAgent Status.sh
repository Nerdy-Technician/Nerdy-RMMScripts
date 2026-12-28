#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - MeshAgent Status
# DESCRIPTION: Checks that the MeshCentral agent (MeshAgent) service is installed and running, and restarts it if it is down.
# MODIFIES:    Yes
# TIMEOUT:     60
# ENV:         MESH_SERVICE=meshagent.service   systemd unit name of the agent
# ENV:         AUTO_RESTART=1   Set to 0 to only report, without attempting a restart
# ENV:         RESTART_WAIT=15   Seconds to wait for the service to come up after a restart
# EXIT CODES:  0 Running | 1 Not installed or still down | 2 Was down, restarted successfully
# REQUIRES:    systemd
#
set -uo pipefail

MESH_SERVICE="${MESH_SERVICE:-meshagent.service}"
AUTO_RESTART="${AUTO_RESTART:-1}"
RESTART_WAIT="${RESTART_WAIT:-15}"
LABEL="MeshCentral agent (MeshAgent)"
SERVICE="$MESH_SERVICE"

if ! command -v systemctl >/dev/null 2>&1 || [ ! -d /run/systemd/system ]; then
    echo "SKIP: systemd is not running on this host"
    exit 0
fi

# LoadState is "not-found" when the unit file does not exist.
load_state=$(systemctl show -p LoadState --value "$SERVICE" 2>/dev/null)
if [ "$load_state" != "loaded" ]; then
    echo "ALERT: $LABEL is not installed (unit $SERVICE not found)"
    exit 1
fi

state=$(systemctl is-active "$SERVICE" 2>/dev/null)
if [ "$state" = "active" ]; then
    echo "OK: $LABEL is running"
    systemctl show -p MainPID -p ActiveEnterTimestamp "$SERVICE" 2>/dev/null
    exit 0
fi

if [ "$AUTO_RESTART" != "1" ]; then
    echo "ALERT: $LABEL is not running (state: ${state:-unknown})"
    exit 1
fi

# Clear a failed/start-limit state so the start is not refused.
systemctl reset-failed "$SERVICE" >/dev/null 2>&1
systemctl restart "$SERVICE" >/dev/null 2>&1

waited=0
while [ "$waited" -lt "$RESTART_WAIT" ]; do
    sleep 1
    waited=$((waited + 1))
    state=$(systemctl is-active "$SERVICE" 2>/dev/null)
    [ "$state" = "active" ] && break
done

if [ "$state" = "active" ]; then
    echo "WARNING: $LABEL was down and has been restarted"
    exit 2
fi

echo "ALERT: $LABEL is down and failed to restart (state: ${state:-unknown})"
journalctl -u "$SERVICE" -n 10 --no-pager 2>/dev/null
exit 1
