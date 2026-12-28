#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - TRMM Agent Version
# DESCRIPTION: Prints the installed Tactical RMM agent version (for a custom field).
# MODIFIES:    No
# TIMEOUT:     15
# ENV:         AGENT_BIN=/usr/local/bin/rmmagent   Path to the Tactical RMM agent binary
# EXIT CODES:  0 Collected | 1 Agent not found or version unreadable
#
set -uo pipefail

AGENT_BIN="${AGENT_BIN:-/usr/local/bin/rmmagent}"

if [ ! -x "$AGENT_BIN" ]; then
    AGENT_BIN=$(command -v rmmagent 2>/dev/null)
fi
if [ -z "$AGENT_BIN" ] || [ ! -x "$AGENT_BIN" ]; then
    echo "ERROR: Tactical RMM agent binary not found"
    exit 1
fi

# The agent prints e.g. "Tactical RMM Agent: 2.8.0" for -version.
version=$("$AGENT_BIN" -version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
if [ -z "$version" ]; then
    echo "ERROR: could not read the version from $AGENT_BIN"
    exit 1
fi
echo "$version"
exit 0
