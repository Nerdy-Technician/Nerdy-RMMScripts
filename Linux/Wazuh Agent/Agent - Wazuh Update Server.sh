#!/usr/bin/env bash
#
# SYNOPSIS:    Agent - Wazuh Update Server
# DESCRIPTION: Points the Wazuh agent at a new manager address in ossec.conf (with a backup) and restarts the agent.
# MODIFIES:    Yes
# TIMEOUT:     120
# ENV:         SERVER_ADDRESS=   Required. New Wazuh manager hostname or IP address
# EXIT CODES:  0 Updated or already set | 1 Failed
# REQUIRES:    Wazuh agent, systemd
#
set -uo pipefail

SERVER_ADDRESS="${SERVER_ADDRESS:-}"
CONFIG_FILE="/var/ossec/etc/ossec.conf"

if [ -z "$SERVER_ADDRESS" ]; then
    echo "ERROR: SERVER_ADDRESS is not set"
    exit 1
fi
# Hostname, IPv4 or IPv6 only; this also keeps the value safe to use in sed.
if ! [[ "$SERVER_ADDRESS" =~ ^[A-Za-z0-9.:-]+$ ]]; then
    echo "ERROR: SERVER_ADDRESS contains invalid characters: '$SERVER_ADDRESS'"
    exit 1
fi
if [ ! -f "$CONFIG_FILE" ]; then
    echo "ERROR: $CONFIG_FILE not found; is the Wazuh agent installed?"
    exit 1
fi

current=$(sed -n 's:.*<address>\(.*\)</address>.*:\1:p' "$CONFIG_FILE" | paste -sd ',' -)
if [ -z "$current" ]; then
    echo "ERROR: no <address> entry found in $CONFIG_FILE"
    exit 1
fi
if [ "$current" = "$SERVER_ADDRESS" ]; then
    echo "OK: Wazuh manager address is already $SERVER_ADDRESS"
    exit 0
fi

backup="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
if ! cp -p "$CONFIG_FILE" "$backup"; then
    echo "ERROR: failed to back up $CONFIG_FILE"
    exit 1
fi

if ! sed -i "s|<address>.*</address>|<address>${SERVER_ADDRESS}</address>|" "$CONFIG_FILE"; then
    echo "ERROR: failed to update $CONFIG_FILE (backup: $backup)"
    exit 1
fi

if ! systemctl restart wazuh-agent; then
    echo "ERROR: manager address changed but wazuh-agent failed to restart; restoring $backup"
    cp -p "$backup" "$CONFIG_FILE" && systemctl restart wazuh-agent
    exit 1
fi
sleep 5
if ! systemctl is-active --quiet wazuh-agent; then
    echo "ERROR: wazuh-agent is not running after the change; restoring $backup"
    cp -p "$backup" "$CONFIG_FILE" && systemctl restart wazuh-agent
    exit 1
fi

echo "OK: Wazuh manager address changed $current -> $SERVER_ADDRESS and agent restarted"
echo "backup: $backup"
exit 0
