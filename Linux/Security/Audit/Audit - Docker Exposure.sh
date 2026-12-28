#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Docker Exposure
# DESCRIPTION: Reports container ports published on all interfaces, privileged or host-network containers, docker.sock mounts and an unauthenticated Docker API.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         DOCKER_ALLOWED_PORTS=   Space or comma separated host ports allowed to be published publicly, e.g. 80,443
# EXIT CODES:  0 OK | 1 Alert (Docker API exposed without TLS or daemon unreachable) | 2 Warning (exposure findings)
# REQUIRES:    Docker
#
set -uo pipefail

DOCKER_ALLOWED_PORTS="${DOCKER_ALLOWED_PORTS:-}"
allowed=" ${DOCKER_ALLOWED_PORTS//,/ } "

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: Docker is not installed"
    exit 0
fi
if ! docker info >/dev/null 2>&1; then
    echo "ERROR: Docker is installed but the daemon is not reachable"
    exit 1
fi

alerts=()
findings=()
ports_table=""

# Docker API on TCP 2375 is unauthenticated, unencrypted root access to the host.
if ss -Htln 2>/dev/null | awk '{print $4}' | grep -qE '(^|[:.])2375$'; then
    alerts+=("Docker API listening on TCP 2375 without TLS")
fi

while IFS='|' read -r name ports; do
    [ -z "$name" ] && continue
    public=()
    IFS=',' read -r -a mappings <<< "$ports"
    for m in "${mappings[@]}"; do
        m="${m# }"
        # e.g. 0.0.0.0:8080->80/tcp, [::]:8080->80/tcp, :::8000-8001->8000-8001/tcp
        if [[ "$m" =~ ^(0\.0\.0\.0|::|\[::\]):([0-9]+(-[0-9]+)?)-\>.*/(tcp|udp)$ ]]; then
            hp="${BASH_REMATCH[2]}/${BASH_REMATCH[4]}"
            [[ "$allowed" == *" ${BASH_REMATCH[2]} "* ]] && continue
            [[ " ${public[*]} " == *" $hp "* ]] || public+=("$hp")
        fi
    done
    if [ "${#public[@]}" -gt 0 ]; then
        findings+=("$name publishes ${public[*]} on all interfaces")
        ports_table+=$(printf '%-30s %s' "$name" "${public[*]}")$'\n'
    fi
done < <(docker ps --format '{{.Names}}|{{.Ports}}' 2>/dev/null)

ids=$(docker ps -q 2>/dev/null)
if [ -n "$ids" ]; then
    # shellcheck disable=SC2086 # ids is a whitespace separated list of container IDs
    while IFS='|' read -r name priv net mounts; do
        name="${name#/}"
        [ "$priv" = "true" ] && findings+=("$name runs privileged")
        [ "$net" = "host" ] && findings+=("$name uses host networking (all its ports are exposed directly)")
        [[ "$mounts" == *docker.sock* ]] && findings+=("$name mounts the Docker socket (root on the host)")
    done < <(docker inspect --format '{{.Name}}|{{.HostConfig.Privileged}}|{{.HostConfig.NetworkMode}}|{{range .Mounts}}{{.Source}} {{end}}' $ids 2>/dev/null)
fi

running=$(printf '%s\n' "$ids" | grep -c . || true)
if [ "${#alerts[@]}" -gt 0 ]; then
    echo "ALERT: Docker API exposed, plus ${#findings[@]} container finding(s) across $running running container(s)"
    status=1
elif [ "${#findings[@]}" -gt 0 ]; then
    echo "WARNING: ${#findings[@]} exposure finding(s) across $running running container(s)"
    status=2
else
    echo "OK: no publicly published ports or risky container settings ($running running container(s))"
    status=0
fi
[ "${#alerts[@]}" -gt 0 ] && printf 'ALERT    %s\n' "${alerts[@]}"
[ "${#findings[@]}" -gt 0 ] && printf 'WARNING  %s\n' "${findings[@]}"
if [ -n "$ports_table" ]; then
    echo "--- Publicly published ports"
    printf '%s' "$ports_table"
fi
exit "$status"
