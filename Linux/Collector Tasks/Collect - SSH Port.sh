#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - SSH Port
# DESCRIPTION: Prints the TCP port(s) the OpenSSH server is configured to listen on.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

ports=""
sshd_bin=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)

# sshd -T prints the effective configuration, including Include'd drop-ins.
if [ -x "$sshd_bin" ]; then
    ports=$("$sshd_bin" -T 2>/dev/null | awk '$1 == "port" {print $2}' | sort -un | paste -sd ',' -)
fi

# Fallback: parse sshd_config and its drop-in directory.
if [ -z "$ports" ]; then
    files=()
    [ -r /etc/ssh/sshd_config ] && files+=(/etc/ssh/sshd_config)
    for f in /etc/ssh/sshd_config.d/*.conf; do
        [ -r "$f" ] && files+=("$f")
    done
    if [ "${#files[@]}" -eq 0 ]; then
        echo "ERROR: OpenSSH server configuration not found"
        exit 1
    fi
    ports=$(awk 'tolower($1) == "port" {print $2}' "${files[@]}" | sort -un | paste -sd ',' -)
    [ -z "$ports" ] && ports="22"
fi

echo "$ports"
exit 0
