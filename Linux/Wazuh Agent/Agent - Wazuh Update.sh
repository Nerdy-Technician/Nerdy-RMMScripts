#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - Wazuh Update
# DESCRIPTION: Upgrades an installed Wazuh agent to a given version from the signed Wazuh repository and confirms it is running.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         WA_VERSION=          Required. Target agent version, e.g. 4.14.1-1 (must not be newer than the manager)
# ENV:         WAZUH_GPG_FINGERPRINT=0DCFCA5547B19D2A6099506096B3EE5F29111145   Expected Wazuh signing key fingerprint
# EXIT CODES:  0 Updated or already at that version | 1 Failed | 2 Updated but the agent is not running
# REQUIRES:    systemd, curl or wget, gpg
#
set -uo pipefail

WA_VERSION="${WA_VERSION:-}"
WAZUH_GPG_FINGERPRINT="${WAZUH_GPG_FINGERPRINT:-0DCFCA5547B19D2A6099506096B3EE5F29111145}"
export DEBIAN_FRONTEND=noninteractive

if [ -z "$WA_VERSION" ]; then
    echo "ERROR: WA_VERSION is not set (e.g. WA_VERSION=4.14.1-1)"
    exit 1
fi
if ! [[ "$WA_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]]; then
    echo "ERROR: WA_VERSION must look like 4.14.1-1, got '$WA_VERSION'"
    exit 1
fi

if command -v apt-get >/dev/null 2>&1; then
    PM="apt"
elif command -v dnf >/dev/null 2>&1; then
    PM="dnf"
elif command -v yum >/dev/null 2>&1; then
    PM="yum"
else
    echo "ERROR: no supported package manager (apt, dnf, yum)"
    exit 1
fi

installed_version() {
    if [ "$PM" = "apt" ]; then
        dpkg-query -W -f='${Version}' wazuh-agent 2>/dev/null
    else
        rpm -q --qf '%{VERSION}-%{RELEASE}' wazuh-agent 2>/dev/null
    fi
}

current=$(installed_version)
if [ -z "$current" ]; then
    echo "ERROR: Wazuh agent is not installed (use 'Agent - Wazuh Install')"
    exit 1
fi
if [ "$current" = "$WA_VERSION" ]; then
    if systemctl is-active --quiet wazuh-agent; then
        echo "OK: Wazuh agent is already at $WA_VERSION and running"
        exit 0
    fi
    echo "WARNING: Wazuh agent is at $WA_VERSION but not running"
    exit 2
fi

# --- Wazuh signed package repository ---------------------------------------------------
# Downloads the Wazuh signing key over HTTPS, checks its fingerprint, then registers the
# official repository so apt/dnf verify every package signature. The yum repo is added
# disabled and the apt package is held, so routine OS updates never change the agent version.
WAZUH_GPG_URL="https://packages.wazuh.com/key/GPG-KEY-WAZUH"
APT_KEYRING="/usr/share/keyrings/wazuh.gpg"
APT_LIST="/etc/apt/sources.list.d/wazuh.list"
YUM_REPO="/etc/yum.repos.d/wazuh.repo"

workdir=$(mktemp -d) || { echo "ERROR: cannot create a temporary directory"; exit 1; }
trap 'rm -rf "$workdir"' EXIT

download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q --https-only -O "$2" "$1"
    else
        echo "ERROR: neither curl nor wget is installed"
        return 1
    fi
}

setup_wazuh_repo() {
    local key="$workdir/GPG-KEY-WAZUH" fpr
    if ! command -v gpg >/dev/null 2>&1; then
        if [ "$PM" = "apt" ]; then
            apt-get install -y -q -o DPkg::Lock::Timeout=300 gnupg >/dev/null 2>&1
        else
            "$PM" -y -q install gnupg2 >/dev/null 2>&1
        fi
        command -v gpg >/dev/null 2>&1 || { echo "ERROR: gpg is required to verify the Wazuh signing key"; exit 1; }
    fi
    download "$WAZUH_GPG_URL" "$key" || { echo "ERROR: failed to download the Wazuh signing key"; exit 1; }
    mkdir -m 700 "$workdir/gnupg"
    fpr=$(GNUPGHOME="$workdir/gnupg" gpg --batch --with-colons --show-keys "$key" 2>/dev/null | awk -F: '$1 == "fpr" {print $10; exit}')
    if [ "${fpr^^}" != "${WAZUH_GPG_FINGERPRINT^^}" ]; then
        echo "ERROR: Wazuh signing key fingerprint mismatch (expected $WAZUH_GPG_FINGERPRINT, got ${fpr:-none})"
        exit 1
    fi

    if [ "$PM" = "apt" ]; then
        GNUPGHOME="$workdir/gnupg" gpg --batch --yes --dearmor -o "$APT_KEYRING" "$key" && chmod 644 "$APT_KEYRING" \
            || { echo "ERROR: failed to install $APT_KEYRING"; exit 1; }
        echo "deb [signed-by=$APT_KEYRING] https://packages.wazuh.com/4.x/apt/ stable main" > "$APT_LIST"
        if ! apt-get update -q -o DPkg::Lock::Timeout=300 -o Dir::Etc::sourcelist="$APT_LIST" \
                -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 >"$workdir/apt.log" 2>&1; then
            echo "ERROR: failed to read the Wazuh apt repository"
            tail -n 10 "$workdir/apt.log"
            exit 1
        fi
    else
        rpm --import "$key" || { echo "ERROR: failed to import the Wazuh signing key"; exit 1; }
        cat > "$YUM_REPO" <<REPO
[wazuh]
name=Wazuh repository
baseurl=https://packages.wazuh.com/4.x/yum/
gpgcheck=1
gpgkey=$WAZUH_GPG_URL
enabled=0
protect=1
REPO
    fi
}

setup_wazuh_repo

# Package upgrades keep ossec.conf and the client keys, and restart the service themselves.
log="$workdir/update.log"
if [ "$PM" = "apt" ]; then
    apt-mark unhold wazuh-agent >/dev/null 2>&1
    apt-get install -y -q -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold "wazuh-agent=$WA_VERSION" >"$log" 2>&1
    rc=$?
    apt-mark hold wazuh-agent >/dev/null 2>&1
else
    "$PM" -y -q --enablerepo=wazuh install "wazuh-agent-$WA_VERSION" >"$log" 2>&1
    rc=$?
fi

new=$(installed_version)
if [ "$rc" -ne 0 ] || [ "$new" != "$WA_VERSION" ]; then
    echo "ERROR: Wazuh agent update to $WA_VERSION failed (installed: ${new:-none})"
    tail -n 15 "$log"
    exit 1
fi

systemctl daemon-reload
systemctl enable wazuh-agent >/dev/null 2>&1
systemctl restart wazuh-agent
sleep 5
if ! systemctl is-active --quiet wazuh-agent; then
    echo "WARNING: Wazuh agent updated $current -> $new but the service is not running"
    exit 2
fi
echo "OK: Wazuh agent updated $current -> $new"
exit 0
