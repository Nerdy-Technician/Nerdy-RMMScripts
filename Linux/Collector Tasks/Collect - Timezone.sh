#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Timezone
# DESCRIPTION: Prints the system timezone name (for example Europe/London).
# MODIFIES:    No
# TIMEOUT:     10
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

tz=""
if command -v timedatectl >/dev/null 2>&1; then
    tz=$(timedatectl show --property=Timezone --value 2>/dev/null)
fi
if [ -z "$tz" ] && [ -r /etc/timezone ]; then
    tz=$(head -n 1 /etc/timezone)
fi
if [ -z "$tz" ] && [ -L /etc/localtime ]; then
    tz=$(readlink -f /etc/localtime | sed 's|.*/zoneinfo/||')
fi
if [ -z "$tz" ]; then
    echo "ERROR: could not determine the timezone"
    exit 1
fi
echo "$tz"
exit 0
