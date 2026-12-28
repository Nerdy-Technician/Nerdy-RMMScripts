#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - Patchmon Status
# DESCRIPTION: Checks that the PatchMon agent is installed and its service is running, and restarts the service if it is down.
# MODIFIES:    Yes
# TIMEOUT:     60
# ENV:         PATCHMON_SERVICE=patchmon-agent.service   systemd unit name of the agent
# ENV:         AUTO_RESTART=1   Set to 0 to only report, without attempting a restart
# ENV:         RESTART_WAIT=15   Seconds to wait for the service to come up after a restart
# EXIT CODES:  0 Running | 1 Not installed or still down | 2 Was down and restarted, or installed without a schedule
#
set -uo pipefail

PATCHMON_SERVICE="${PATCHMON_SERVICE:-patchmon-agent.service}"
AUTO_RESTART="${AUTO_RESTART:-1}"
RESTART_WAIT="${RESTART_WAIT:-15}"

# Locate the agent binary (current Go agent) or the legacy shell agent.
agent_bin=""
for candidate in patchmon-agent patchmon-agent.sh; do
    if path=$(command -v "$candidate" 2>/dev/null); then
        agent_bin="$path"
        break
    fi
    if [ -x "/usr/local/bin/$candidate" ]; then
        agent_bin="/usr/local/bin/$candidate"
        break
    fi
done

has_systemd=0
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    has_systemd=1
fi

unit_loaded=0
if [ "$has_systemd" -eq 1 ] &&
   [ "$(systemctl show -p LoadState --value "$PATCHMON_SERVICE" 2>/dev/null)" = "loaded" ]; then
    unit_loaded=1
fi

if [ -z "$agent_bin" ] && [ "$unit_loaded" -eq 0 ]; then
    echo "ALERT: PatchMon agent is not installed"
    exit 1
fi

# Legacy agent: no service, runs from cron.
if [ "$unit_loaded" -eq 0 ]; then
    if grep -rqs "patchmon" /etc/crontab /etc/cron.d /var/spool/cron 2>/dev/null; then
        echo "OK: PatchMon agent installed ($agent_bin), scheduled via cron"
        exit 0
    fi
    echo "WARNING: PatchMon agent installed ($agent_bin) but no service or cron schedule found"
    exit 2
fi

state=$(systemctl is-active "$PATCHMON_SERVICE" 2>/dev/null)
if [ "$state" = "active" ]; then
    echo "OK: PatchMon agent is running"
    [ -n "$agent_bin" ] && echo "Binary: $agent_bin"
    systemctl show -p MainPID -p ActiveEnterTimestamp "$PATCHMON_SERVICE" 2>/dev/null
    exit 0
fi

if [ "$AUTO_RESTART" != "1" ]; then
    echo "ALERT: PatchMon agent is not running (state: ${state:-unknown})"
    exit 1
fi

systemctl reset-failed "$PATCHMON_SERVICE" >/dev/null 2>&1
systemctl restart "$PATCHMON_SERVICE" >/dev/null 2>&1

waited=0
while [ "$waited" -lt "$RESTART_WAIT" ]; do
    sleep 1
    waited=$((waited + 1))
    state=$(systemctl is-active "$PATCHMON_SERVICE" 2>/dev/null)
    [ "$state" = "active" ] && break
done

if [ "$state" = "active" ]; then
    echo "WARNING: PatchMon agent was down and has been restarted"
    exit 2
fi

echo "ALERT: PatchMon agent is down and failed to restart (state: ${state:-unknown})"
journalctl -u "$PATCHMON_SERVICE" -n 10 --no-pager 2>/dev/null
exit 1
