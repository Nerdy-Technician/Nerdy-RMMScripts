#!/usr/bin/env bash
#
# SYNOPSIS:    Security - UFW Status
# DESCRIPTION: Checks that the UFW firewall is installed and active, and lists its default policy and rules.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 OK | 1 Alert
#
set -uo pipefail

if ! command -v ufw >/dev/null 2>&1; then
    echo "ALERT: UFW is not installed"
    exit 1
fi

if ! output=$(LC_ALL=C ufw status verbose 2>&1); then
    echo "ERROR: could not read UFW status"
    echo "$output"
    exit 1
fi

if grep -q '^Status: active' <<< "$output"; then
    echo "OK: UFW is active"
    echo "$output"
    exit 0
fi

echo "ALERT: UFW is inactive"
exit 1
