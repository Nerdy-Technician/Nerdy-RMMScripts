#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - Wazuh Agent Version
# DESCRIPTION: Prints the installed Wazuh agent version (for a custom field).
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Wazuh agent not installed
#
set -uo pipefail

version=""
if command -v dpkg-query >/dev/null 2>&1; then
    version=$(dpkg-query -W -f='${Status} ${Version}' wazuh-agent 2>/dev/null | awk '/install ok installed/ {print $NF}')
fi
if [ -z "$version" ] && command -v rpm >/dev/null 2>&1; then
    version=$(rpm -q --qf '%{VERSION}-%{RELEASE}' wazuh-agent 2>/dev/null) || version=""
fi
# Fallback for tarball/other installs: WAZUH_VERSION="v4.x.y" from wazuh-control info.
if [ -z "$version" ] && [ -x /var/ossec/bin/wazuh-control ]; then
    version=$(/var/ossec/bin/wazuh-control info 2>/dev/null | sed -n 's/^WAZUH_VERSION="v\{0,1\}\([^"]*\)"/\1/p')
fi

if [ -z "$version" ]; then
    echo "ERROR: Wazuh agent is not installed"
    exit 1
fi
echo "$version"
exit 0
