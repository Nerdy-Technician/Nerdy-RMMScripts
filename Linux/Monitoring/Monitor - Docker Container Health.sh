#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Docker Container Health
# DESCRIPTION: Reports health status and restart counts of Docker containers, alerting on unhealthy or crash-looping containers.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         UNHEALTHY_WARN=1   Alert when at least this many containers are unhealthy, restarting or dead
# ENV:         RESTART_WARN=5   Warn when a container has restarted at least this many times
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    Docker
#
set -uo pipefail

UNHEALTHY_WARN="${UNHEALTHY_WARN:-1}"
RESTART_WARN="${RESTART_WARN:-5}"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: Docker is not installed"
    exit 0
fi

if ! ids=$(docker ps -aq 2>/dev/null); then
    echo "ALERT: cannot talk to the Docker daemon"
    exit 1
fi
if [ -z "$ids" ]; then
    echo "OK: no containers on this host"
    exit 0
fi

# One line per container: name|state|health|restarts|restart policy
# shellcheck disable=SC2086  # $ids is a whitespace-separated list of container IDs
info=$(docker inspect --format \
    '{{.Name}}|{{.State.Status}}|{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}|{{.RestartCount}}|{{.HostConfig.RestartPolicy.Name}}' \
    $ids 2>/dev/null)

running=0
bad=0
restarting=0
details=""
while IFS='|' read -r name state health restarts policy; do
    [ -z "$name" ] && continue
    name="${name#/}"
    level="ok"
    [ "$state" = "running" ] && running=$((running + 1))
    if [ "$health" = "unhealthy" ] || [ "$state" = "restarting" ] || [ "$state" = "dead" ]; then
        level="ALERT"; bad=$((bad + 1))
    elif [ "$restarts" -ge "$RESTART_WARN" ]; then
        level="WARNING"; restarting=$((restarting + 1))
    elif [ "$state" = "exited" ] && [ "$policy" != "no" ] && [ -n "$policy" ]; then
        # Exited despite a restart policy (other than "no") usually means it crashed and gave up.
        level="WARNING"; restarting=$((restarting + 1))
    fi
    details+=$(printf '%-8s %-30s state=%-10s health=%-10s restarts=%s' "$level" "$name" "$state" "$health" "$restarts")$'\n'
done <<< "$info"

total=$(printf '%s' "$details" | grep -c . || true)
summary="$running of $total container(s) running, $bad unhealthy, $restarting with restart problems"
if [ "$bad" -ge "$UNHEALTHY_WARN" ]; then
    echo "ALERT: $summary"
    status=1
elif [ "$restarting" -gt 0 ] || [ "$bad" -gt 0 ]; then
    echo "WARNING: $summary"
    status=2
else
    echo "OK: $summary"
    status=0
fi
printf '%s' "$details" | LC_ALL=C sort
exit "$status"
