#!/usr/bin/env bash
#
# SYNOPSIS:    Security - SSH Root Access
# DESCRIPTION: Reports the effective SSH PermitRootLogin setting and alerts when root can log in with a password.
# MODIFIES:    No
# TIMEOUT:     15
# ENV:         ALLOW_ROOT_KEY_LOGIN=Yes   Yes = key-only root login (prohibit-password) is OK; No = alert on it too
# EXIT CODES:  0 OK | 1 Alert
#
set -uo pipefail

ALLOW_ROOT_KEY_LOGIN="${ALLOW_ROOT_KEY_LOGIN:-Yes}"

sshd_bin=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)
if [ ! -x "$sshd_bin" ] && [ ! -r /etc/ssh/sshd_config ]; then
    echo "SKIP: OpenSSH server is not installed"
    exit 0
fi

# Prefer the effective configuration (handles Include drop-ins and Match defaults).
value=""
if [ -x "$sshd_bin" ]; then
    value=$("$sshd_bin" -T 2>/dev/null | awk '$1 == "permitrootlogin" {print $2; exit}')
fi
if [ -z "$value" ]; then
    files=()
    for f in /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config; do
        [ -r "$f" ] && files+=("$f")
    done
    # sshd uses the first value it reads; drop-ins are included at the top of sshd_config.
    if [ "${#files[@]}" -gt 0 ]; then
        value=$(awk 'tolower($1) == "permitrootlogin" {print tolower($2); exit}' "${files[@]}")
    fi
    value="${value:-prohibit-password}"
fi

case "$value" in
    no)
        echo "OK: root SSH login is disabled (PermitRootLogin $value)"
        exit 0
        ;;
    prohibit-password|without-password|forced-commands-only)
        if [ "${ALLOW_ROOT_KEY_LOGIN,,}" = "yes" ]; then
            echo "OK: root SSH login is key-only (PermitRootLogin $value)"
            exit 0
        fi
        echo "ALERT: root can log in over SSH with a key (PermitRootLogin $value)"
        exit 1
        ;;
    *)
        echo "ALERT: root can log in over SSH with a password (PermitRootLogin $value)"
        exit 1
        ;;
esac
