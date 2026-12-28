#!/usr/bin/env bash
#
# SYNOPSIS:    Network - Docker Networks Inspect
# DESCRIPTION: Summarises every Docker network with its driver, subnet, gateway and attached containers.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         DOCKER_NET_FULL=0   Also print the full JSON from docker network inspect (1/0)
# EXIT CODES:  0 OK | 1 Error (Docker command failed)
# REQUIRES:    Docker
#
set -uo pipefail

DOCKER_NET_FULL="${DOCKER_NET_FULL:-0}"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: Docker is not installed"
    exit 0
fi
if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker is installed but the daemon is not reachable"
    exit 1
fi

if ! mapfile -t networks < <(docker network ls --format '{{.Name}}' 2>/dev/null); then
    echo "ERROR: could not list Docker networks"
    exit 1
fi

echo "OK: ${#networks[@]} Docker network(s)"
printf '%-28s %-8s %-6s %-20s %-16s %s\n' "NAME" "DRIVER" "SCOPE" "SUBNET" "GATEWAY" "CONTAINERS"
fmt='{{.Name}}|{{.Driver}}|{{.Scope}}|{{range .IPAM.Config}}{{.Subnet}} {{end}}|{{range .IPAM.Config}}{{.Gateway}} {{end}}|{{range .Containers}}{{.Name}} {{end}}'
for net in "${networks[@]}"; do
    line=$(docker network inspect --format "$fmt" "$net" 2>/dev/null) || continue
    IFS='|' read -r name driver scope subnet gateway containers <<< "$line"
    printf '%-28s %-8s %-6s %-20s %-16s %s\n' "$name" "$driver" "$scope" \
        "${subnet:--}" "${gateway:--}" "${containers:--}"
done

if [ "$DOCKER_NET_FULL" = "1" ]; then
    for net in "${networks[@]}"; do
        echo
        echo "--- $net"
        docker network inspect "$net"
    done
fi
exit 0
