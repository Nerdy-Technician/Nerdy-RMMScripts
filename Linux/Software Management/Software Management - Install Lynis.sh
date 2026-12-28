#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Install Lynis
# DESCRIPTION: Installs the Lynis security auditing tool from the CISOfy repository (or distro packages) with apt or dnf.
# MODIFIES:    Yes
# TIMEOUT:     600
# ENV:         LYNIS_SOURCE=cisofy   cisofy (official repo, latest version) or distro (OS repositories / EPEL)
# EXIT CODES:  0 Installed or already installed | 1 Failed
# REQUIRES:    apt or dnf, curl, HTTPS access to packages.cisofy.com (cisofy source)
#
set -uo pipefail

LYNIS_SOURCE="${LYNIS_SOURCE:-cisofy}"
export DEBIAN_FRONTEND=noninteractive

if command -v lynis >/dev/null 2>&1; then
    echo "OK: Lynis already installed (version $(lynis show version 2>/dev/null))"
    exit 0
fi

case "$LYNIS_SOURCE" in
    cisofy | distro) ;;
    *) echo "ERROR: LYNIS_SOURCE must be 'cisofy' or 'distro'"; exit 1 ;;
esac

log=""
if command -v apt-get >/dev/null 2>&1; then
    if [ "$LYNIS_SOURCE" = "cisofy" ]; then
        keyring="/etc/apt/keyrings/cisofy-software-public.gpg"
        mkdir -p /etc/apt/keyrings
        log+=$(apt-get install -y -qq curl gnupg ca-certificates 2>&1)$'\n'
        if ! curl -fsSL https://packages.cisofy.com/keys/cisofy-software-public.key | gpg --dearmor --yes -o "$keyring"; then
            echo "ERROR: could not download the CISOfy signing key"
            exit 1
        fi
        chmod 644 "$keyring"
        echo "deb [signed-by=$keyring] https://packages.cisofy.com/community/lynis/deb/ stable main" > /etc/apt/sources.list.d/cisofy-lynis.list
    fi
    log+=$(apt-get update -qq 2>&1)$'\n'
    log+=$(apt-get install -y -qq lynis 2>&1)$'\n'
elif command -v dnf >/dev/null 2>&1; then
    if [ "$LYNIS_SOURCE" = "cisofy" ]; then
        printf '%s\n' \
            "[lynis]" \
            "name=CISOfy Software - Lynis package" \
            "baseurl=https://packages.cisofy.com/community/lynis/rpm/" \
            "enabled=1" \
            "gpgkey=https://packages.cisofy.com/keys/cisofy-software-rpms-public.key" \
            "gpgcheck=1" \
            "priority=2" > /etc/yum.repos.d/cisofy-lynis.repo
    elif ! dnf -q list --available lynis >/dev/null 2>&1; then
        log+=$(dnf install -y -q epel-release 2>&1)$'\n'
    fi
    log+=$(dnf install -y -q lynis 2>&1)$'\n'
else
    echo "ERROR: neither apt nor dnf is available"
    exit 1
fi

if command -v lynis >/dev/null 2>&1; then
    echo "OK: Lynis installed from $LYNIS_SOURCE (version $(lynis show version 2>/dev/null))"
    exit 0
fi
echo "ERROR: Lynis installation failed"
printf '%s' "$log" | tail -n 15
exit 1
