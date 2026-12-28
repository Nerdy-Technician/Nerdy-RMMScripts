#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Kernel Version
# DESCRIPTION: Prints the running kernel release.
# MODIFIES:    No
# TIMEOUT:     10
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

release=$(uname -r 2>/dev/null)
if [ -z "$release" ]; then
    echo "ERROR: could not read the kernel release"
    exit 1
fi
echo "$release"
exit 0
