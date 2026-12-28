#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Docker Stale Images
# DESCRIPTION: Lists Docker images older than the configured age plus dangling images, and warns when too many stale images pile up.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         IMAGE_STALE_DAYS=30   Images created more than this many days ago count as stale
# ENV:         IMAGE_STALE_WARN=5   Warn when more than this many stale images exist
# EXIT CODES:  0 OK | 1 Docker daemon unreachable | 2 Too many stale images
# REQUIRES:    Docker
#
set -uo pipefail

IMAGE_STALE_DAYS="${IMAGE_STALE_DAYS:-30}"
IMAGE_STALE_WARN="${IMAGE_STALE_WARN:-5}"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: Docker is not installed"
    exit 0
fi

if ! images=$(docker images --format '{{.ID}}|{{.Repository}}:{{.Tag}}|{{.CreatedAt}}' 2>/dev/null); then
    echo "ERROR: cannot talk to the Docker daemon"
    exit 1
fi

now=$(date +%s)
stale=()
total=0
while IFS='|' read -r id name created; do
    [ -z "$id" ] && continue
    total=$((total + 1))
    # CreatedAt looks like "2024-05-01 10:20:30 +0000 UTC"; date -d needs the first three fields.
    created_epoch=$(date -d "$(echo "$created" | awk '{print $1, $2, $3}')" +%s 2>/dev/null) || continue
    age=$(( (now - created_epoch) / 86400 ))
    if [ "$age" -ge "$IMAGE_STALE_DAYS" ]; then
        stale+=("$(printf '%5sd  %s  %s' "$age" "$id" "$name")")
    fi
done <<< "$images"

dangling=$(docker images -f dangling=true -q 2>/dev/null | sort -u | grep -c . || true)
stale_count=${#stale[@]}

summary="$stale_count of $total image(s) older than ${IMAGE_STALE_DAYS} days, $dangling dangling"
if [ "$stale_count" -gt "$IMAGE_STALE_WARN" ]; then
    echo "WARNING: $summary (more than $IMAGE_STALE_WARN stale)"
    status=2
else
    echo "OK: $summary"
    status=0
fi

if [ "$stale_count" -gt 0 ]; then
    echo "Stale images (age, id, name):"
    printf '%s\n' "${stale[@]}" | sort -rn
fi
[ "$dangling" -gt 0 ] && echo "Reclaim dangling images with: docker image prune"
exit "$status"
