#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - Wazuh Install
# DESCRIPTION: Installs and enrols the Wazuh agent from the signed Wazuh repository (apt or dnf/yum), or verifies an existing install and its group.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         WAZUH_MANAGER=        Required. Wazuh manager address(es), comma-separated (legacy name: wazuh_url)
# ENV:         WAZUH_AGENT_GROUP=default   Enrolment group(s), comma-separated (legacy name: Wazuhgroup)
# ENV:         WAZUH_VERSION=4.14.1-1      Agent package version to install (must not be newer than the manager)
# ENV:         WAZUH_REGISTRATION_PASSWORD=   Optional enrolment password (secret; never printed)
# ENV:         WAZUH_AGENT_NAME=     Optional agent name (default: the hostname)
# ENV:         WAZUH_GPG_FINGERPRINT=0DCFCA5547B19D2A6099506096B3EE5F29111145   Expected Wazuh signing key fingerprint
# EXIT CODES:  0 Installed (or already installed and correct) | 1 Failed | 2 Installed but group differs or agent not running
# REQUIRES:    systemd, curl or wget, gpg
#
set -uo pipefail

# Accept the legacy TacticalRMM variable names used by older versions of this script.
WAZUH_MANAGER="${WAZUH_MANAGER:-${wazuh_url:-}}"
WAZUH_AGENT_GROUP="${WAZUH_AGENT_GROUP:-${Wazuhgroup:-default}}"
WAZUH_VERSION="${WAZUH_VERSION:-4.14.1-1}"
WAZUH_REGISTRATION_PASSWORD="${WAZUH_REGISTRATION_PASSWORD:-}"
WAZUH_AGENT_NAME="${WAZUH_AGENT_NAME:-}"
WAZUH_GPG_FINGERPRINT="${WAZUH_GPG_FINGERPRINT:-0DCFCA5547B19D2A6099506096B3EE5F29111145}"

OSSEC_CONF="/var/ossec/etc/ossec.conf"
AGENT_BIN="/var/ossec/bin/wazuh-agentd"
export DEBIAN_FRONTEND=noninteractive

if [ -z "$WAZUH_MANAGER" ]; then
    echo "ERROR: WAZUH_MANAGER is not set (e.g. WAZUH_MANAGER={{client.WazuhManager}})"
    exit 1
fi
if ! [[ "$WAZUH_MANAGER" =~ ^[A-Za-z0-9.:,-]+$ ]]; then
    echo "ERROR: WAZUH_MANAGER contains invalid characters: '$WAZUH_MANAGER'"
    exit 1
fi
if ! [[ "$WAZUH_AGENT_GROUP" =~ ^[A-Za-z0-9._,-]+$ ]]; then
    echo "ERROR: WAZUH_AGENT_GROUP contains invalid characters: '$WAZUH_AGENT_GROUP'"
    exit 1
fi
if ! [[ "$WAZUH_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]]; then
    echo "ERROR: WAZUH_VERSION must look like 4.14.1-1, got '$WAZUH_VERSION'"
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

# Enrolment group(s) from <enrollment><groups> in ossec.conf, without spaces.
configured_groups() {
    sed -n 's:.*<groups>\(.*\)</groups>.*:\1:p' "$OSSEC_CONF" 2>/dev/null | head -n 1 | tr -d '[:space:]'
}

installed_version() {
    if [ "$PM" = "apt" ]; then
        dpkg-query -W -f='${Version}' wazuh-agent 2>/dev/null
    else
        rpm -q --qf '%{VERSION}-%{RELEASE}' wazuh-agent 2>/dev/null
    fi
}

# Report the state of an installed agent: 0 all good, 2 group differs / not running.
verify_agent() {
    local status=0 found
    found=$(configured_groups)
    if ! systemctl is-active --quiet wazuh-agent; then
        systemctl enable --now wazuh-agent >/dev/null 2>&1
        sleep 5
    fi
    if systemctl is-active --quiet wazuh-agent; then
        echo "  service:  running"
    else
        echo "  service:  NOT running"
        status=2
    fi
    if [ -n "$found" ] && [ "$found" != "$WAZUH_AGENT_GROUP" ]; then
        echo "  group:    MISMATCH (expected $WAZUH_AGENT_GROUP, found $found)"
        status=2
    else
        echo "  group:    ${found:-not set in ossec.conf (manager default)}"
    fi
    echo "  manager:  $(sed -n 's:.*<address>\(.*\)</address>.*:\1:p' "$OSSEC_CONF" 2>/dev/null | paste -sd ',' -)"
    echo "  version:  $(installed_version)"
    return "$status"
}

# --- Already installed: verify only ------------------------------------------------------
if [ -x "$AGENT_BIN" ]; then
    details=$(verify_agent)
    rc=$?
    if [ "$rc" -eq 0 ]; then
        echo "OK: Wazuh agent already installed and configured"
    else
        echo "WARNING: Wazuh agent already installed but needs attention"
    fi
    echo "$details"
    exit "$rc"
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

# --- Install ------------------------------------------------------------------------------
setup_wazuh_repo

# The package's install scripts read these deployment variables to write ossec.conf and enrol.
export WAZUH_MANAGER WAZUH_AGENT_GROUP
[ -n "$WAZUH_REGISTRATION_PASSWORD" ] && export WAZUH_REGISTRATION_PASSWORD
[ -n "$WAZUH_AGENT_NAME" ] && export WAZUH_AGENT_NAME

log="$workdir/install.log"
if [ "$PM" = "apt" ]; then
    apt-get install -y -q -o DPkg::Lock::Timeout=300 "wazuh-agent=$WAZUH_VERSION" >"$log" 2>&1
    rc=$?
    [ "$rc" -eq 0 ] && apt-mark hold wazuh-agent >/dev/null 2>&1
else
    "$PM" -y -q --enablerepo=wazuh install "wazuh-agent-$WAZUH_VERSION" >"$log" 2>&1
    rc=$?
fi
# Never let the enrolment password reach the output.
if [ "$rc" -ne 0 ] || [ ! -x "$AGENT_BIN" ]; then
    echo "ERROR: Wazuh agent $WAZUH_VERSION install failed"
    tail -n 15 "$log" | { if [ -n "$WAZUH_REGISTRATION_PASSWORD" ]; then grep -vF -- "$WAZUH_REGISTRATION_PASSWORD"; else cat; fi; }
    exit 1
fi

systemctl daemon-reload
systemctl enable wazuh-agent >/dev/null 2>&1
systemctl restart wazuh-agent
sleep 5

details=$(verify_agent)
rc=$?
if [ "$rc" -eq 0 ]; then
    echo "OK: Wazuh agent $WAZUH_VERSION installed and enrolled with $WAZUH_MANAGER"
else
    echo "WARNING: Wazuh agent $WAZUH_VERSION installed but needs attention"
fi
echo "$details"
exit "$rc"
