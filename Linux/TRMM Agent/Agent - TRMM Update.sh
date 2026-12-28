#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - TRMM Update
# DESCRIPTION: Starts a detached update of the Tactical RMM Linux agent using the community LinuxRMM-Script, outside the agent's own service.
# MODIFIES:    Yes
# TIMEOUT:     120
# ENV:         UPDATE_SCRIPT_URL=https://raw.githubusercontent.com/netvolt/LinuxRMM-Script/532c2fa6ac22f7c887c18a6a4541c03e982d4b6a/rmmagent-linux.sh   HTTPS URL of the update script
# ENV:         UPDATE_SCRIPT_SHA256=111aab0a7c54f670ff706c62861d42d0d2e718275cd310d242e2cee730ea56c5   Required SHA-256 of the update script (set together with UPDATE_SCRIPT_URL)
# ENV:         UPDATE_LOG=/var/log/rmm-agent-update.log   Log file for the detached update
# EXIT CODES:  0 Update started | 1 Failed to start
# REQUIRES:    systemd, curl or wget
#
set -uo pipefail

UPDATE_SCRIPT_URL="${UPDATE_SCRIPT_URL:-https://raw.githubusercontent.com/netvolt/LinuxRMM-Script/532c2fa6ac22f7c887c18a6a4541c03e982d4b6a/rmmagent-linux.sh}"
UPDATE_SCRIPT_SHA256="${UPDATE_SCRIPT_SHA256:-111aab0a7c54f670ff706c62861d42d0d2e718275cd310d242e2cee730ea56c5}"
UPDATE_LOG="${UPDATE_LOG:-/var/log/rmm-agent-update.log}"
# Root-only directory (not /tmp): the script must outlive this run for the detached unit.
WORK_DIR="/var/lib/rmm-agent-update"
UNIT="rmm-agent-update"

case "$UPDATE_SCRIPT_URL" in
    https://*) ;;
    *) echo "ERROR: UPDATE_SCRIPT_URL must use https://"; exit 1 ;;
esac

case "$(uname -m)" in
    x86_64)        arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    armv7l|armv6l) arch="armv6" ;;
    *) echo "ERROR: unsupported architecture $(uname -m)"; exit 1 ;;
esac

if ! command -v systemd-run >/dev/null 2>&1; then
    echo "ERROR: systemd-run is required to run the update outside the agent service"
    exit 1
fi
if systemctl is-active --quiet "$UNIT" 2>/dev/null; then
    echo "OK: an agent update is already running (unit $UNIT); see $UPDATE_LOG"
    exit 0
fi

current=$(/usr/local/bin/rmmagent -version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)

install -d -m 700 -o root -g root "$WORK_DIR" || { echo "ERROR: cannot create $WORK_DIR"; exit 1; }
script="$WORK_DIR/rmmagent-linux.sh"
partial=$(mktemp "$WORK_DIR/download.XXXXXX") || { echo "ERROR: cannot create a temp file in $WORK_DIR"; exit 1; }
trap 'rm -f "$partial"' EXIT

if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$partial" "$UPDATE_SCRIPT_URL"
elif command -v wget >/dev/null 2>&1; then
    wget -q --https-only -O "$partial" "$UPDATE_SCRIPT_URL"
else
    echo "ERROR: neither curl nor wget is installed"
    exit 1
fi
if [ $? -ne 0 ] || [ ! -s "$partial" ] || ! head -n 1 "$partial" | grep -q '^#!'; then
    echo "ERROR: failed to download a valid update script from $UPDATE_SCRIPT_URL"
    exit 1
fi

# The default URL is pinned to a reviewed upstream commit and its checksum. To use a newer
# upstream version, review it and set UPDATE_SCRIPT_URL and UPDATE_SCRIPT_SHA256 together.
actual=$(sha256sum "$partial" | awk '{print $1}')
if [ "${actual,,}" != "${UPDATE_SCRIPT_SHA256,,}" ]; then
    echo "ERROR: update script checksum mismatch (expected $UPDATE_SCRIPT_SHA256, got $actual)"
    exit 1
fi
chmod 700 "$partial" && mv -f "$partial" "$script" || { echo "ERROR: cannot install $script"; exit 1; }

# The update stops and restarts the tacticalagent service. Running it inside this script
# (which is a child of that service) would kill it half-way, so hand it to a transient unit.
mkdir -p "$(dirname "$UPDATE_LOG")"
echo "===== agent update requested $(date '+%F %T') (current ${current:-unknown}, arch $arch) =====" >> "$UPDATE_LOG"
if ! systemd-run --unit="$UNIT" --collect --quiet \
        /bin/bash -c 'bash "$1" update "$2" >> "$3" 2>&1' rmm-agent-update "$script" "$arch" "$UPDATE_LOG"; then
    echo "ERROR: failed to start the detached update unit"
    exit 1
fi

echo "OK: agent update started in the background (unit $UNIT, arch $arch)"
echo "current version: ${current:-unknown}"
echo "Progress is logged to $UPDATE_LOG; run 'Collect - TRMM Agent Version' later to confirm the new version."
exit 0
