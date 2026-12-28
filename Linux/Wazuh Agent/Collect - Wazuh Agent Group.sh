#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Wazuh Agent Group
# DESCRIPTION: Prints the Wazuh agent's group(s), comma-separated, from the manager-pushed shared config or the enrolment settings.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Wazuh agent not installed or no group found
#
set -uo pipefail

OSSEC_DIR="/var/ossec"
CFG="$OSSEC_DIR/etc/ossec.conf"
MERGED="$OSSEC_DIR/etc/shared/merged.mg"

if [ ! -f "$CFG" ]; then
    echo "ERROR: Wazuh agent is not installed ($CFG not found)"
    exit 1
fi

# merged.mg is pushed by the manager and reflects the groups actually assigned there:
# each group's agent.conf appears as "<!-- Source file: <group>/agent.conf -->".
groups=""
if [ -r "$MERGED" ]; then
    groups=$(sed -n 's|.*Source file: \([^/]*\)/agent\.conf.*|\1|p' "$MERGED" | awk '!seen[$0]++' | paste -sd ',' -)
fi

# Fallback: the group(s) requested at enrolment.
if [ -z "$groups" ]; then
    groups=$(sed -n 's:.*<groups>\(.*\)</groups>.*:\1:p' "$CFG" | head -n 1 | tr -d '[:space:]')
fi

if [ -z "$groups" ]; then
    echo "ERROR: no Wazuh group found"
    exit 1
fi
echo "$groups"
exit 0
