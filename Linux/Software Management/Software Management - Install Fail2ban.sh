#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Install Fail2ban
# DESCRIPTION: Installs fail2ban with apt or dnf, enables an SSH jail when none is configured, and starts the service.
# MODIFIES:    Yes
# TIMEOUT:     600
# ENV:         F2B_SSHD_JAIL=1   Create /etc/fail2ban/jail.d/sshd.local when no sshd jail is configured (1/0)
# ENV:         ALLOW_EPEL=1      On RHEL-family hosts, install epel-release if fail2ban is not available (1/0)
# EXIT CODES:  0 Installed and running, or already running | 1 Failed
# REQUIRES:    apt or dnf, systemd
#
set -uo pipefail

F2B_SSHD_JAIL="${F2B_SSHD_JAIL:-1}"
ALLOW_EPEL="${ALLOW_EPEL:-1}"
export DEBIAN_FRONTEND=noninteractive

if command -v fail2ban-client >/dev/null 2>&1 && systemctl is-active --quiet fail2ban 2>/dev/null; then
    echo "OK: fail2ban is already installed and running"
    fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:\s*/jails: /p'
    exit 0
fi

log=""
if ! command -v fail2ban-client >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        log+=$(apt-get update -qq 2>&1)$'\n'
        # python3-systemd lets the jail read the journal on hosts without /var/log/auth.log.
        log+=$(apt-get install -y -qq -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold fail2ban python3-systemd 2>&1)$'\n'
    elif command -v dnf >/dev/null 2>&1; then
        if ! dnf -q list --available fail2ban >/dev/null 2>&1 && [ "$ALLOW_EPEL" = "1" ]; then
            log+=$(dnf install -y -q epel-release 2>&1)$'\n'
        fi
        log+=$(dnf install -y -q fail2ban 2>&1)$'\n'
    else
        echo "ERROR: neither apt nor dnf is available"
        exit 1
    fi
fi

if ! command -v fail2ban-client >/dev/null 2>&1; then
    echo "ERROR: fail2ban installation failed"
    printf '%s' "$log" | tail -n 15
    exit 1
fi

jail_note=""
if [ "$F2B_SSHD_JAIL" = "1" ]; then
    if ! grep -qsE '^\s*\[sshd\]' /etc/fail2ban/jail.local /etc/fail2ban/jail.d/*.conf /etc/fail2ban/jail.d/*.local; then
        backend="auto"
        [ ! -f /var/log/auth.log ] && [ ! -f /var/log/secure ] && backend="systemd"
        if printf '%s\n' \
            "# Created by RMM script 'Software Management - Install Fail2ban'" \
            "[sshd]" \
            "enabled = true" \
            "backend = $backend" > /etc/fail2ban/jail.d/sshd.local; then
            jail_note="created sshd jail (backend $backend)"
        fi
    fi
fi

systemctl enable --now fail2ban >/dev/null 2>&1
systemctl restart fail2ban >/dev/null 2>&1
sleep 2
if systemctl is-active --quiet fail2ban; then
    echo "OK: fail2ban installed and running${jail_note:+, $jail_note}"
    fail2ban-client status 2>/dev/null | sed -n 's/.*Jail list:\s*/jails: /p'
    exit 0
fi
echo "ERROR: fail2ban is installed but failed to start"
journalctl -u fail2ban -n 15 --no-pager 2>/dev/null
exit 1
