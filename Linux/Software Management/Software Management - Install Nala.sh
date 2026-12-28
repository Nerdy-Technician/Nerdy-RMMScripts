#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Install Nala
# DESCRIPTION: Installs the Nala apt front-end non-interactively on Debian/Ubuntu hosts.
# MODIFIES:    Yes
# TIMEOUT:     600
# EXIT CODES:  0 Installed or already installed | 1 Failed
# REQUIRES:    apt (Debian 12+ / Ubuntu 22.04+)
#
set -uo pipefail

export DEBIAN_FRONTEND=noninteractive

if command -v nala >/dev/null 2>&1; then
    echo "OK: Nala already installed ($(nala --version 2>/dev/null | head -n 1))"
    exit 0
fi
if ! command -v apt-get >/dev/null 2>&1; then
    echo "SKIP: Nala is an apt front-end; this host does not use apt"
    exit 0
fi

log=$(apt-get update -qq 2>&1)$'\n'
if ! apt-cache show nala >/dev/null 2>&1; then
    echo "ERROR: nala is not available in this release's repositories (needs Debian 12+ or Ubuntu 22.04+)"
    exit 1
fi
log+=$(apt-get install -y -qq -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold nala 2>&1)

if command -v nala >/dev/null 2>&1; then
    echo "OK: Nala installed ($(nala --version 2>/dev/null | head -n 1))"
    exit 0
fi
echo "ERROR: Nala installation failed"
printf '%s\n' "$log" | tail -n 15
exit 1
