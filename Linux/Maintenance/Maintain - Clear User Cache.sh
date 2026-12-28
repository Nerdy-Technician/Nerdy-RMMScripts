#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Clear User Cache
# DESCRIPTION: Empties ~/.cache for every local user (and optionally root) and reports the space freed.
# MODIFIES:    Yes
# TIMEOUT:     600
# ENV:         CACHE_MIN_AGE_DAYS=0   Only delete cache files not modified for this many days (0 = everything)
# ENV:         INCLUDE_ROOT=Yes       Yes = also clear /root/.cache
# EXIT CODES:  0 Success | 1 Failed | 2 Some caches could not be cleared
#
set -uo pipefail

CACHE_MIN_AGE_DAYS="${CACHE_MIN_AGE_DAYS:-0}"
INCLUDE_ROOT="${INCLUDE_ROOT:-Yes}"

if ! [[ "$CACHE_MIN_AGE_DAYS" =~ ^[0-9]+$ ]]; then
    echo "ERROR: CACHE_MIN_AGE_DAYS must be a whole number, got '$CACHE_MIN_AGE_DAYS'"
    exit 1
fi

# Home directories of regular users (UID 1000-59999) plus root when requested.
# Each line: "<uid> <home>".
homes=$(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 {print $3, $6}')
[ "${INCLUDE_ROOT,,}" = "yes" ] && homes=$(printf '0 /root\n%s' "$homes")

age_args=()
[ "$CACHE_MIN_AGE_DAYS" -gt 0 ] && age_args=(-mtime "+$CACHE_MIN_AGE_DAYS")

total_kb=0
cleared=0
failed=0
details=""
skipped=""
while read -r uid home; do
    [ -n "${home:-}" ] || continue
    cache="$home/.cache"
    [ -e "$cache" ] || [ -L "$cache" ] || continue
    # Users control their home directories and this runs as root: skip a cache that is a
    # symlink (it could point anywhere), is not a directory, or is not owned by that user.
    if [ -L "$home" ] || [ -L "$cache" ] || [ ! -d "$cache" ] || [ "$(stat -c %u "$cache" 2>/dev/null)" != "$uid" ]; then
        skipped+="  skipped $cache (symlink, not a directory, or not owned by UID $uid)"$'\n'
        continue
    fi
    before=$(du -sxk "$cache" 2>/dev/null | awk '{print $1}')
    # -xdev: stay on this filesystem. find never follows symlinks inside the tree.
    find "$cache" -xdev -mindepth 1 \( -type f -o -type l -o -type s -o -type p \) ${age_args[@]+"${age_args[@]}"} -delete 2>/dev/null
    find "$cache" -xdev -mindepth 1 -type d -empty -delete 2>/dev/null
    after=$(du -sxk "$cache" 2>/dev/null | awk '{print $1}')
    freed=$(( ${before:-0} - ${after:-0} ))
    [ "$freed" -lt 0 ] && freed=0
    total_kb=$(( total_kb + freed ))
    if [ "$CACHE_MIN_AGE_DAYS" -eq 0 ] && [ "${after:-0}" -gt 64 ]; then
        failed=$(( failed + 1 ))
        details+=$(printf '  %-40s freed %6d MB (%d MB could not be removed)' "$cache" $(( freed / 1024 )) $(( after / 1024 )))$'\n'
    else
        details+=$(printf '  %-40s freed %6d MB' "$cache" $(( freed / 1024 )))$'\n'
    fi
    cleared=$(( cleared + 1 ))
done <<< "$homes"

details+="$skipped"
if [ "$cleared" -eq 0 ]; then
    echo "OK: no user cache directories cleared"
    printf '%s' "$details"
    exit 0
fi

if [ "$failed" -gt 0 ]; then
    echo "WARNING: cleared $cleared cache director(ies), freed $(( total_kb / 1024 )) MB; $failed not fully cleared"
    printf '%s' "$details"
    exit 2
fi
echo "OK: cleared $cleared cache director(ies), freed $(( total_kb / 1024 )) MB"
printf '%s' "$details"
exit 0
