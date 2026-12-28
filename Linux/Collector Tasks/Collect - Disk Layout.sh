#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Disk Layout
# DESCRIPTION: Prints the block device tree with size, type, filesystem, mount point and usage.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

if ! command -v lsblk >/dev/null 2>&1; then
    echo "ERROR: lsblk is not available"
    exit 1
fi

# FSUSE% needs util-linux 2.33+; fall back to the basic columns on older systems.
if ! lsblk -e 7,11 -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,FSUSE% 2>/dev/null; then
    lsblk -e 7,11 -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT || { echo "ERROR: could not read block devices"; exit 1; }
fi
exit 0
