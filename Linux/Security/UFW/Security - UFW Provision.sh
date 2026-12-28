#!/usr/bin/env bash
#
# SYNOPSIS:    Security - UFW Provision
# DESCRIPTION: Installs UFW if needed, always allows the active SSH port(s), adds the configured allow rules and enables the firewall.
# MODIFIES:    Yes
# TIMEOUT:     300
# ENV:         UFW_ALLOW=ssh,http,https   Comma or space separated ports/services to allow, e.g. 22/tcp,443,8000:8010/tcp
# ENV:         UFW_DEFAULT_INCOMING=deny  Default policy for incoming traffic (deny, reject or allow)
# ENV:         ALLOW_EPEL=1               On RHEL-family hosts, install epel-release if UFW is not available (1/0)
# EXIT CODES:  0 Firewall active with rules applied | 1 Failed (nothing enabled) | 2 Enabled but some rules failed
# REQUIRES:    apt or dnf
#
set -uo pipefail

UFW_ALLOW="${UFW_ALLOW:-ssh,http,https}"
UFW_DEFAULT_INCOMING="${UFW_DEFAULT_INCOMING:-deny}"
ALLOW_EPEL="${ALLOW_EPEL:-1}"
export DEBIAN_FRONTEND=noninteractive

case "$UFW_DEFAULT_INCOMING" in
    deny | reject | allow) ;;
    *) echo "ERROR: UFW_DEFAULT_INCOMING must be deny, reject or allow"; exit 1 ;;
esac

# Running two firewall managers at once leads to conflicting rule sets.
if systemctl is-active --quiet firewalld 2>/dev/null; then
    echo "ERROR: firewalld is active on this host; refusing to enable UFW alongside it"
    exit 1
fi

if ! command -v ufw >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq >/dev/null 2>&1
        apt-get install -y -qq ufw >/dev/null 2>&1
    elif command -v dnf >/dev/null 2>&1; then
        if ! dnf -q list --available ufw >/dev/null 2>&1 && [ "$ALLOW_EPEL" = "1" ]; then
            dnf install -y -q epel-release >/dev/null 2>&1
        fi
        dnf install -y -q ufw >/dev/null 2>&1
    else
        echo "ERROR: UFW is not installed and neither apt nor dnf is available"
        exit 1
    fi
    if ! command -v ufw >/dev/null 2>&1; then
        echo "ERROR: UFW installation failed"
        exit 1
    fi
fi

# --- SSH lockout protection: collect every port sshd listens on plus the port of the current session.
ssh_ports=()
sshd_bin=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)
if [ -x "$sshd_bin" ]; then
    while read -r p; do [ -n "$p" ] && ssh_ports+=("$p"); done < <("$sshd_bin" -T 2>/dev/null | awk '$1 == "port" {print $2}')
fi
while read -r p; do [ -n "$p" ] && ssh_ports+=("$p"); done < <(ss -Htlnp 2>/dev/null | awk '/"sshd"/ {n = split($4, a, ":"); print a[n]}')
if [ -n "${SSH_CONNECTION:-}" ]; then
    ssh_ports+=("$(printf '%s' "$SSH_CONNECTION" | awk '{print $4}')")
fi
[ "${#ssh_ports[@]}" -eq 0 ] && ssh_ports=(22)
mapfile -t ssh_ports < <(printf '%s\n' "${ssh_ports[@]}" | grep -E '^[0-9]+$' | sort -n -u)

details=""
failed=0

# allow RULE COMMENT -> "ufw allow" is idempotent (it skips rules that already exist).
allow() {
    local out
    if out=$(ufw allow "$1" comment "$2" 2>&1); then
        details+=$(printf '%-8s %-16s %s' "allow" "$1" "$(printf '%s' "$out" | tail -n 1)")$'\n'
    else
        failed=$((failed + 1))
        details+=$(printf '%-8s %-16s %s' "FAILED" "$1" "$(printf '%s' "$out" | tail -n 1)")$'\n'
    fi
}

for p in "${ssh_ports[@]}"; do
    allow "${p}/tcp" "SSH (RMM provision)"
done
ssh_ok=$failed

read -r -a rules <<< "${UFW_ALLOW//,/ }"
for r in "${rules[@]}"; do
    allow "$r" "RMM provision"
done

if [ "$ssh_ok" -gt 0 ]; then
    echo "ERROR: could not add the SSH allow rule(s); UFW was not enabled to avoid a lockout"
    printf '%s' "$details"
    exit 1
fi

ufw default "$UFW_DEFAULT_INCOMING" incoming >/dev/null 2>&1 || { failed=$((failed + 1)); details+="FAILED   default incoming $UFW_DEFAULT_INCOMING"$'\n'; }
ufw default allow outgoing >/dev/null 2>&1 || { failed=$((failed + 1)); details+="FAILED   default outgoing allow"$'\n'; }

if ufw status 2>/dev/null | grep -q '^Status: active'; then
    ufw reload >/dev/null 2>&1
    state="already active, rules updated"
else
    if ! ufw --force enable >/dev/null 2>&1; then
        echo "ERROR: ufw enable failed"
        printf '%s' "$details"
        exit 1
    fi
    state="enabled"
fi
systemctl enable ufw >/dev/null 2>&1 || true

if ! ufw status 2>/dev/null | grep -q '^Status: active'; then
    echo "ERROR: UFW is not active after provisioning"
    printf '%s' "$details"
    exit 1
fi

if [ "$failed" -gt 0 ]; then
    echo "WARNING: UFW $state, but $failed rule(s) failed (SSH ports ${ssh_ports[*]} allowed)"
    status=2
else
    echo "OK: UFW $state, SSH ports ${ssh_ports[*]} allowed, default incoming $UFW_DEFAULT_INCOMING"
    status=0
fi
printf '%s' "$details"
ufw status numbered 2>/dev/null
exit "$status"
