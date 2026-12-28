#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Docker Clean
# DESCRIPTION: Prunes stopped containers, dangling images, unused networks and build cache (optionally volumes) and reports space reclaimed.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         PRUNE_UNTIL=24h          Only prune objects older than this (empty = any age; not applied to volumes)
# ENV:         PRUNE_ALL_IMAGES=No      Yes = remove all unused images, not just dangling ones
# ENV:         PRUNE_VOLUMES=No         Yes = also remove unused anonymous volumes (data loss risk)
# ENV:         PRUNE_BUILD_CACHE=Yes    Yes = also remove unused build cache
# EXIT CODES:  0 Success | 1 Failed | 2 Some prune steps failed
# REQUIRES:    Docker
#
set -uo pipefail

PRUNE_UNTIL="${PRUNE_UNTIL:-24h}"
PRUNE_ALL_IMAGES="${PRUNE_ALL_IMAGES:-No}"
PRUNE_VOLUMES="${PRUNE_VOLUMES:-No}"
PRUNE_BUILD_CACHE="${PRUNE_BUILD_CACHE:-Yes}"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: Docker is not installed"
    exit 0
fi
if ! timeout 30 docker info >/dev/null 2>&1; then
    echo "ERROR: Docker daemon is not responding"
    exit 1
fi

until_args=()
[ -n "$PRUNE_UNTIL" ] && until_args=(--filter "until=$PRUNE_UNTIL")

results=()
failures=0
total=0
prune() {
    local label="$1" output reclaimed
    shift
    if output=$(docker "$@" 2>&1); then
        reclaimed=$(awk -F': ' '/^Total reclaimed space/ {print $2}' <<< "$output" | tail -n 1)
        results+=("$(printf 'ok      %-12s reclaimed %s' "$label" "${reclaimed:-0B}")")
    else
        results+=("$(printf 'FAILED  %-12s %s' "$label" "$(tail -n 1 <<< "$output")")")
        failures=$(( failures + 1 ))
    fi
    total=$(( total + 1 ))
}

before=$(docker system df --format '{{.Type}}: {{.Size}} ({{.Reclaimable}} reclaimable)' 2>/dev/null)

prune "containers" container prune -f ${until_args[@]+"${until_args[@]}"}
image_args=(image prune -f ${until_args[@]+"${until_args[@]}"})
[ "${PRUNE_ALL_IMAGES,,}" = "yes" ] && image_args+=(-a)
prune "images" "${image_args[@]}"
prune "networks" network prune -f ${until_args[@]+"${until_args[@]}"}
[ "${PRUNE_VOLUMES,,}" = "yes" ] && prune "volumes" volume prune -f
[ "${PRUNE_BUILD_CACHE,,}" = "yes" ] && prune "build cache" builder prune -f ${until_args[@]+"${until_args[@]}"}

if [ "$failures" -eq "$total" ]; then
    echo "ERROR: Docker cleanup failed"
    status=1
elif [ "$failures" -gt 0 ]; then
    echo "WARNING: Docker cleanup partly completed ($failures step(s) failed)"
    status=2
else
    echo "OK: Docker cleanup completed"
    status=0
fi
printf '  %s\n' "${results[@]}"
echo "Before:"
printf '  %s\n' "$before"
echo "After:"
docker system df --format '  {{.Type}}: {{.Size}} ({{.Reclaimable}} reclaimable)' 2>/dev/null
exit "$status"
