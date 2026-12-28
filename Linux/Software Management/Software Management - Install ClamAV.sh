#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Install ClamAV
# DESCRIPTION: Installs the ClamAV scanner and signature updater (optionally the clamd daemon) non-interactively with apt or dnf.
# MODIFIES:    Yes
# TIMEOUT:     900
# ENV:         CLAMAV_DAEMON=0   Also install and enable the clamd daemon (1/0)
# ENV:         ALLOW_EPEL=1      On RHEL-family hosts, install epel-release if ClamAV is not available (1/0)
# EXIT CODES:  0 Installed or already installed | 1 Failed | 2 Installed but signature updater/daemon not running
# REQUIRES:    apt or dnf, systemd
#
set -uo pipefail

CLAMAV_DAEMON="${CLAMAV_DAEMON:-0}"
ALLOW_EPEL="${ALLOW_EPEL:-1}"
export DEBIAN_FRONTEND=noninteractive

if command -v apt-get >/dev/null 2>&1; then
    pm="apt"
    pkgs=(clamav clamav-freshclam)
    [ "$CLAMAV_DAEMON" = "1" ] && pkgs+=(clamav-daemon)
    fresh_svc="clamav-freshclam"
    daemon_svc="clamav-daemon"
elif command -v dnf >/dev/null 2>&1; then
    pm="dnf"
    pkgs=(clamav clamav-update)
    [ "$CLAMAV_DAEMON" = "1" ] && pkgs+=(clamd)
    fresh_svc="clamav-freshclam"
    daemon_svc="clamd@scan"
else
    echo "ERROR: neither apt nor dnf is available"
    exit 1
fi

daemon_ok() {
    [ "$CLAMAV_DAEMON" != "1" ] || command -v clamd >/dev/null 2>&1
}

if command -v clamscan >/dev/null 2>&1 && command -v freshclam >/dev/null 2>&1 && daemon_ok; then
    echo "OK: ClamAV already installed ($(clamscan --version 2>/dev/null | head -n 1))"
    exit 0
fi

log=""
if [ "$pm" = "apt" ]; then
    log+=$(apt-get update -qq 2>&1)$'\n'
    log+=$(apt-get install -y -qq -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${pkgs[@]}" 2>&1)$'\n'
else
    if ! dnf -q list --available clamav >/dev/null 2>&1 && ! rpm -q clamav >/dev/null 2>&1; then
        if [ "$ALLOW_EPEL" = "1" ] && ! rpm -q epel-release >/dev/null 2>&1; then
            log+=$(dnf install -y -q epel-release 2>&1)$'\n'
        fi
    fi
    log+=$(dnf install -y -q "${pkgs[@]}" 2>&1)$'\n'
fi

if ! command -v clamscan >/dev/null 2>&1 || ! command -v freshclam >/dev/null 2>&1; then
    echo "ERROR: ClamAV installation failed ($pm)"
    printf '%s' "$log" | tail -n 15
    exit 1
fi

status=0
notes=""
if command -v systemctl >/dev/null 2>&1; then
    if systemctl cat "${fresh_svc}.service" >/dev/null 2>&1; then
        systemctl enable --now "${fresh_svc}.service" >/dev/null 2>&1
        if systemctl is-active --quiet "${fresh_svc}.service"; then
            notes+="signature updater ${fresh_svc} running"$'\n'
        else
            notes+="signature updater ${fresh_svc} is NOT running"$'\n'; status=2
        fi
    else
        # No updater service (older RHEL packages): fetch signatures once now.
        freshclam --quiet >/dev/null 2>&1 && notes+="signatures updated with freshclam"$'\n' ||
            { notes+="freshclam signature update failed"$'\n'; status=2; }
    fi
    if [ "$CLAMAV_DAEMON" = "1" ]; then
        systemctl enable --now "$daemon_svc" >/dev/null 2>&1
        if systemctl is-active --quiet "$daemon_svc"; then
            notes+="daemon $daemon_svc running"$'\n'
        else
            notes+="daemon $daemon_svc is NOT running (it starts once signatures are downloaded)"$'\n'; status=2
        fi
    fi
fi

if [ "$status" -eq 0 ]; then
    echo "OK: ClamAV installed ($(clamscan --version 2>/dev/null | head -n 1))"
else
    echo "WARNING: ClamAV installed but not all services are running"
fi
printf '%s' "$notes"
exit "$status"
