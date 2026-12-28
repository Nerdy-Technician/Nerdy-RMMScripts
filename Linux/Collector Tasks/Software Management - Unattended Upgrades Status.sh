#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Unattended Upgrades Status
# DESCRIPTION: Ensures unattended-upgrades is installed and enabled for automatic security updates, and reports its state.
# MODIFIES:    Yes
# TIMEOUT:     600
# ENV:         ENABLE_AUTO_UPGRADES=Yes   Yes = install and enable when missing; No = only report
# EXIT CODES:  0 Installed and enabled | 1 Failed / not installed | 2 Installed but disabled
# REQUIRES:    Debian or Ubuntu
#
set -uo pipefail

ENABLE_AUTO_UPGRADES="${ENABLE_AUTO_UPGRADES:-Yes}"
AUTO_CONF="/etc/apt/apt.conf.d/20auto-upgrades"
export DEBIAN_FRONTEND=noninteractive

if ! command -v apt-get >/dev/null 2>&1; then
    echo "SKIP: unattended-upgrades is only available on apt-based systems"
    exit 0
fi

is_installed() {
    dpkg-query -W -f='${Status}' unattended-upgrades 2>/dev/null | grep -q 'install ok installed'
}

# APT::Periodic::Unattended-Upgrade must be non-zero for the daily apt timer to run it.
is_enabled() {
    local value
    value=$(apt-config dump 2>/dev/null | awk -F'"' '/^APT::Periodic::Unattended-Upgrade /{print $2}')
    [ -n "$value" ] && [ "$value" != "0" ]
}

changes=()

if ! is_installed; then
    if [ "${ENABLE_AUTO_UPGRADES,,}" != "yes" ]; then
        echo "ALERT: unattended-upgrades is not installed"
        exit 1
    fi
    log=$(mktemp)
    trap 'rm -f "$log"' EXIT
    if ! apt-get install -y -q -o DPkg::Lock::Timeout=300 unattended-upgrades >"$log" 2>&1; then
        apt-get update -q -o DPkg::Lock::Timeout=300 >>"$log" 2>&1
        apt-get install -y -q -o DPkg::Lock::Timeout=300 unattended-upgrades >>"$log" 2>&1
    fi
    if ! is_installed; then
        echo "ERROR: unattended-upgrades install failed"
        tail -n 15 "$log"
        exit 1
    fi
    changes+=("installed unattended-upgrades")
fi

if ! is_enabled; then
    if [ "${ENABLE_AUTO_UPGRADES,,}" != "yes" ]; then
        echo "WARNING: unattended-upgrades is installed but disabled"
        exit 2
    fi
    if [ -f "$AUTO_CONF" ]; then
        cp -p "$AUTO_CONF" "${AUTO_CONF}.bak.$(date +%Y%m%d%H%M%S)"
    fi
    cat > "$AUTO_CONF" <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
CONF
    if ! is_enabled; then
        echo "ERROR: could not enable unattended-upgrades in $AUTO_CONF"
        exit 1
    fi
    changes+=("enabled in $AUTO_CONF")
fi

version=$(dpkg-query -W -f='${Version}' unattended-upgrades 2>/dev/null)
if [ "${#changes[@]}" -gt 0 ]; then
    joined=$(printf '%s, ' "${changes[@]}")
    echo "OK: unattended-upgrades is installed and enabled (${joined%, })"
else
    echo "OK: unattended-upgrades is installed and enabled"
fi
echo "version: ${version:-unknown}"
uu_log="/var/log/unattended-upgrades/unattended-upgrades.log"
if [ -s "$uu_log" ]; then
    echo "last log entry: $(tail -n 1 "$uu_log")"
fi
exit 0
