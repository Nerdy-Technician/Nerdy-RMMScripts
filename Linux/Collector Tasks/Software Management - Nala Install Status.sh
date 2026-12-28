#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Nala Install Status
# DESCRIPTION: Reports whether the Nala package manager front-end is installed and installs it if it is missing.
# MODIFIES:    Yes
# TIMEOUT:     600
# ENV:         INSTALL_IF_MISSING=Yes   Yes = install Nala when missing; No = only report
# EXIT CODES:  0 Installed (already or now) | 1 Not installed / install failed
# REQUIRES:    Debian 12+ or Ubuntu 22.04+
#
set -uo pipefail

INSTALL_IF_MISSING="${INSTALL_IF_MISSING:-Yes}"
export DEBIAN_FRONTEND=noninteractive

if command -v nala >/dev/null 2>&1; then
    version=$(dpkg-query -W -f='${Version}' nala 2>/dev/null)
    echo "OK: Nala is installed (${version:-unknown version})"
    exit 0
fi

if ! command -v apt-get >/dev/null 2>&1; then
    echo "SKIP: Nala is only available on apt-based systems"
    exit 0
fi

if [ "${INSTALL_IF_MISSING,,}" != "yes" ]; then
    echo "ALERT: Nala is not installed"
    exit 1
fi

apt_opts=(-y -q -o DPkg::Lock::Timeout=300)
log=$(mktemp)
trap 'rm -f "$log"' EXIT

# Try with the current package lists first; refresh them if the package can't be found.
if ! apt-get install "${apt_opts[@]}" nala >"$log" 2>&1; then
    apt-get update -q -o DPkg::Lock::Timeout=300 >>"$log" 2>&1
    apt-get install "${apt_opts[@]}" nala >>"$log" 2>&1
fi

if command -v nala >/dev/null 2>&1; then
    version=$(dpkg-query -W -f='${Version}' nala 2>/dev/null)
    echo "OK: Nala installed (${version:-unknown version})"
    exit 0
fi

echo "ERROR: Nala install failed"
tail -n 15 "$log"
exit 1
