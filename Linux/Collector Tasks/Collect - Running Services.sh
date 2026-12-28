#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Running Services
# DESCRIPTION: Prints the names of all running systemd services, one per line.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Could not collect
# REQUIRES:    systemd
#
set -uo pipefail

if ! command -v systemctl >/dev/null 2>&1; then
    echo "ERROR: systemd is not available"
    exit 1
fi

services=$(systemctl list-units --type=service --state=running --no-pager --no-legend --plain 2>/dev/null | awk '{print $1}')
if [ -z "$services" ]; then
    echo "ERROR: could not list running services"
    exit 1
fi
echo "$services"
exit 0
