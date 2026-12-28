#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Memory Info
# DESCRIPTION: Prints total RAM, available RAM and swap size on one line.
# MODIFIES:    No
# TIMEOUT:     10
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

if [ ! -r /proc/meminfo ]; then
    echo "ERROR: /proc/meminfo is not readable"
    exit 1
fi

awk '
    /^MemTotal:/     { total = $2 }
    /^MemAvailable:/ { avail = $2 }
    /^SwapTotal:/    { swap = $2 }
    END {
        if (total == "") { exit 1 }
        printf "%.1f GB RAM (%.1f GB available) | %.1f GB swap\n", total/1048576, avail/1048576, swap/1048576
    }
' /proc/meminfo || { echo "ERROR: could not parse /proc/meminfo"; exit 1; }
exit 0
