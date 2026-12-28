#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Docker Service
# DESCRIPTION: Checks that the Docker service is running and the daemon answers; reports container counts.
# MODIFIES:    No
# TIMEOUT:     30
# EXIT CODES:  0 OK | 1 Alert
# REQUIRES:    systemd
#
set -uo pipefail

if ! command -v systemctl >/dev/null 2>&1; then
    echo "SKIP: systemd is not available"
    exit 0
fi

if ! systemctl list-unit-files --no-legend docker.service 2>/dev/null | grep -q .; then
    echo "ALERT: docker.service is not installed"
    exit 1
fi

if ! systemctl is-active --quiet docker; then
    state=$(systemctl is-active docker 2>/dev/null)
    echo "ALERT: Docker service is not running (state: ${state:-unknown})"
    exit 1
fi

if ! command -v docker >/dev/null 2>&1 || ! timeout 20 docker info >/dev/null 2>&1; then
    echo "ALERT: Docker service is active but the daemon is not responding"
    exit 1
fi

running=$(docker ps -q 2>/dev/null | wc -l)
total=$(docker ps -aq 2>/dev/null | wc -l)
version=$(docker version --format '{{.Server.Version}}' 2>/dev/null)
echo "OK: Docker service is running"
echo "version:    ${version:-unknown}"
echo "containers: ${running} running / ${total} total"
exit 0
