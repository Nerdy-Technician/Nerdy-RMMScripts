#!/usr/bin/env bash
#
# SYNOPSIS:    Check - SSH Service
# DESCRIPTION: Checks that the OpenSSH server service (ssh or sshd) is running and listening.
# MODIFIES:    No
# TIMEOUT:     30
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    systemd
#
set -uo pipefail

if ! command -v systemctl >/dev/null 2>&1; then
    echo "SKIP: systemd is not available"
    exit 0
fi

# Debian/Ubuntu use ssh.service (socket-activated ssh.socket on Ubuntu 22.10+); RHEL uses sshd.service.
active_unit=""
for unit in ssh.service sshd.service ssh.socket; do
    if systemctl is-active --quiet "$unit"; then
        active_unit="$unit"
        break
    fi
done

if [ -z "$active_unit" ]; then
    if ! command -v sshd >/dev/null 2>&1 && [ ! -x /usr/sbin/sshd ]; then
        echo "ALERT: OpenSSH server is not installed"
    else
        echo "ALERT: SSH service is not running"
    fi
    exit 1
fi

# Configured port(s): effective config first, then sshd_config and drop-ins, default 22.
ports=$(sshd -T 2>/dev/null | awk '$1 == "port" {print $2}' | sort -un)
if [ -z "$ports" ]; then
    ports=$(cat /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config 2>/dev/null | awk 'tolower($1) == "port" {print $2}' | sort -un)
fi
ports="${ports:-22}"

if ! command -v ss >/dev/null 2>&1; then
    echo "OK: SSH service is running ($active_unit)"
    exit 0
fi

listening=""
missing=""
local_addrs=$(ss -Htln 2>/dev/null | awk '{print $4}')
for port in $ports; do
    if grep -qE ":${port}\$" <<< "$local_addrs"; then
        listening+="${port} "
    else
        missing+="${port} "
    fi
done

if [ -z "$missing" ]; then
    echo "OK: SSH service is running ($active_unit) and listening on port(s): ${listening% }"
    exit 0
fi

echo "WARNING: $active_unit is active but nothing is listening on port(s): ${missing% }"
exit 2
