#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Basic System
# DESCRIPTION: Scores 10 baseline security controls (SSH, firewall, auto-updates, fail2ban, MAC, files, /tmp, passwords, UID 0) and warns on a low score.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         AUDIT_WARN_SCORE=7      Warning when the score is below this (out of 10)
# ENV:         AUDIT_ALERT_SCORE=4     Alert when the score is below this (out of 10)
# ENV:         AUDIT_MIN_PASSLEN=8     Minimum acceptable password length policy
# ENV:         AUDIT_SCAN_TIMEOUT=120  Seconds allowed for the world-writable file scan
# EXIT CODES:  0 OK | 1 Alert (score below AUDIT_ALERT_SCORE) | 2 Warning (score below AUDIT_WARN_SCORE)
#
set -uo pipefail

AUDIT_WARN_SCORE="${AUDIT_WARN_SCORE:-7}"
AUDIT_ALERT_SCORE="${AUDIT_ALERT_SCORE:-4}"
AUDIT_MIN_PASSLEN="${AUDIT_MIN_PASSLEN:-8}"
AUDIT_SCAN_TIMEOUT="${AUDIT_SCAN_TIMEOUT:-120}"

score=0
total=10
results=""

# record NUMBER TITLE PASS(0/1) DETAIL
record() {
    local mark="FAIL"
    if [ "$3" -eq 0 ]; then mark="PASS"; score=$((score + 1)); fi
    results+=$(printf '[%2s] %-4s  %-42s %s' "$1" "$mark" "$2" "$4")$'\n'
}

# --- SSH: prefer the effective config from "sshd -T", fall back to parsing the files.
sshd_bin=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)
ssh_cfg=""
if [ -x "$sshd_bin" ]; then
    ssh_cfg=$("$sshd_bin" -T 2>/dev/null)
    if [ -z "$ssh_cfg" ] && [ -f /etc/ssh/sshd_config ]; then
        # First occurrence wins in sshd_config; include drop-ins before the main file like sshd does.
        ssh_cfg=$(cat /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config 2>/dev/null |
            awk '/^[[:space:]]*[Mm]atch[[:space:]]/ {exit} /^[[:space:]]*[A-Za-z]/ {k = tolower($1); if (!(k in seen)) {seen[k] = 1; print k, $2}}')
    fi
fi
ssh_value() { printf '%s\n' "$ssh_cfg" | awk -v k="$1" '$1 == k {print tolower($2); exit}'; }

if [ ! -x "$sshd_bin" ]; then
    record 1 "Root login via SSH disabled" 0 "(sshd not installed)"
    record 2 "SSH password authentication disabled" 0 "(sshd not installed)"
else
    v=$(ssh_value permitrootlogin); v="${v:-prohibit-password}"
    if [ "$v" = "no" ]; then r=0; else r=1; fi
    record 1 "Root login via SSH disabled" "$r" "PermitRootLogin=$v"
    v=$(ssh_value passwordauthentication); v="${v:-yes}"
    if [ "$v" = "no" ]; then r=0; else r=1; fi
    record 2 "SSH password authentication disabled" "$r" "PasswordAuthentication=$v"
fi

# --- 3. Firewall: UFW, firewalld, or nftables/iptables actually filtering INPUT.
fw=""
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q '^Status: active'; then
    fw="UFW"
elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    fw="firewalld"
elif command -v nft >/dev/null 2>&1 && nft list ruleset 2>/dev/null | grep -qE 'hook input .* policy (drop|reject)'; then
    fw="nftables"
elif command -v iptables >/dev/null 2>&1; then
    pol=$(iptables -S INPUT 2>/dev/null | awk '/^-P INPUT/ {print $3}')
    rules=$(iptables -S INPUT 2>/dev/null | grep -c '^-A INPUT' || true)
    { [ "$pol" = "DROP" ] || [ "$rules" -gt 0 ]; } && fw="iptables (policy ${pol:-?}, $rules rules)"
fi
if [ -n "$fw" ]; then r=0; else r=1; fi
record 3 "Firewall active" "$r" "${fw:-none found}"

# --- 4. Automatic security updates.
au=""
if command -v apt-config >/dev/null 2>&1; then
    if dpkg-query -W -f='${Status}' unattended-upgrades 2>/dev/null | grep -q 'ok installed' &&
        apt-config dump 2>/dev/null | grep -qE '^APT::Periodic::Unattended-Upgrade "(1|always)"'; then
        au="unattended-upgrades"
    fi
elif command -v systemctl >/dev/null 2>&1; then
    for t in dnf-automatic.timer dnf-automatic-install.timer dnf5-automatic.timer; do
        systemctl is-enabled --quiet "$t" 2>/dev/null && au="$t" && break
    done
fi
if [ -n "$au" ]; then r=0; else r=1; fi
record 4 "Automatic security updates enabled" "$r" "${au:-not configured}"

# --- 5. Brute-force protection.
bf=""
for svc in fail2ban crowdsec; do
    systemctl is-active --quiet "$svc" 2>/dev/null && bf="$svc" && break
done
if [ -n "$bf" ]; then r=0; else r=1; fi
record 5 "Fail2Ban (or CrowdSec) running" "$r" "${bf:-not running}"

# --- 6. Mandatory access control.
mac=""
if command -v getenforce >/dev/null 2>&1 && [ "$(getenforce 2>/dev/null)" != "Disabled" ] && [ -n "$(getenforce 2>/dev/null)" ]; then
    mac="SELinux $(getenforce 2>/dev/null)"
elif [ "$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)" = "Y" ]; then
    profiles=$(grep -c 'enforce' /sys/kernel/security/apparmor/profiles 2>/dev/null || true)
    if [ "${profiles:-0}" -gt 0 ]; then
        mac="AppArmor ($profiles enforced profiles)"
    elif command -v aa-status >/dev/null 2>&1 && aa-status --enabled 2>/dev/null; then
        mac="AppArmor"
    fi
fi
if [ -n "$mac" ]; then r=0; else r=1; fi
record 6 "SELinux/AppArmor enabled" "$r" "${mac:-disabled}"

# --- 7. World-writable files on the root filesystem (bounded scan, temp dirs excluded).
ww=$(timeout "$AUDIT_SCAN_TIMEOUT" find / -xdev \
    \( -path /proc -o -path /sys -o -path /dev -o -path /run -o -path /tmp -o -path /var/tmp -o -path /dev/shm \) -prune \
    -o -type f -perm -0002 -print 2>/dev/null | head -n 1000)
scan_rc=$?
ww_count=$(printf '%s\n' "$ww" | grep -c . || true)
if [ "$scan_rc" -eq 124 ]; then
    record 7 "No world-writable files" 1 "scan timed out after ${AUDIT_SCAN_TIMEOUT}s"
else
    if [ "$ww_count" -eq 0 ]; then r=0; else r=1; fi
    record 7 "No world-writable files" "$r" "$ww_count found$([ "$ww_count" -gt 0 ] && printf ', e.g. %s' "$(printf '%s\n' "$ww" | head -n 1)")"
fi

# --- 8. /tmp mounted with noexec.
tmp_opts=$(findmnt -n -o OPTIONS --target /tmp 2>/dev/null)
tmp_src=$(findmnt -n -o TARGET --target /tmp 2>/dev/null)
if [ "$tmp_src" != "/tmp" ]; then
    record 8 "/tmp mounted with noexec" 1 "/tmp is not a separate mount"
else
    if [[ ",$tmp_opts," == *",noexec,"* ]]; then r=0; else r=1; fi
    record 8 "/tmp mounted with noexec" "$r" "options: $tmp_opts"
fi

# --- 9. Password length policy (pam_pwquality / pam_cracklib / pam_unix minlen).
minlen=0
pam_files=()
for f in /etc/pam.d/common-password /etc/pam.d/system-auth /etc/pam.d/password-auth; do
    [ -f "$f" ] && pam_files+=("$f")
done
if [ "${#pam_files[@]}" -gt 0 ]; then
    pam_lines=$(grep -hE '^[[:space:]]*password' "${pam_files[@]}" 2>/dev/null)
    for n in $(printf '%s\n' "$pam_lines" | grep -oE 'minlen=[0-9]+' | cut -d= -f2); do
        [ "$n" -gt "$minlen" ] && minlen="$n"
    done
    if printf '%s\n' "$pam_lines" | grep -qE 'pam_(pwquality|cracklib)\.so'; then
        conf=$(cat /etc/security/pwquality.conf /etc/security/pwquality.conf.d/*.conf 2>/dev/null |
            awk -F= '/^[[:space:]]*minlen[[:space:]]*=/ {gsub(/[[:space:]]/, "", $2); v = $2} END {print v}')
        # pwquality's built-in default minlen is 8 when not configured.
        q="${conf:-8}"
        [ "$q" -gt "$minlen" ] && minlen="$q"
    fi
fi
if [ "$minlen" -ge "$AUDIT_MIN_PASSLEN" ]; then r=0; else r=1; fi
record 9 "Password policy (minlen >= $AUDIT_MIN_PASSLEN)" "$r" "effective minlen: $([ "$minlen" -gt 0 ] && echo "$minlen" || echo "not enforced")"

# --- 10. No UID 0 accounts other than root.
uid0=$(awk -F: '$3 == 0 && $1 != "root" {print $1}' /etc/passwd | paste -sd, -)
if [ -z "$uid0" ]; then r=0; else r=1; fi
record 10 "No UID 0 accounts except root" "$r" "${uid0:+extra UID 0: $uid0}"

# --- Summary
if [ "$score" -eq "$total" ]; then
    grade="excellent"
elif [ "$score" -ge 7 ]; then
    grade="good, could improve"
elif [ "$score" -ge 4 ]; then
    grade="poor, action recommended"
else
    grade="critical, high risk"
fi

if [ "$score" -lt "$AUDIT_ALERT_SCORE" ]; then
    echo "ALERT: security score $score/$total ($grade)"
    status=1
elif [ "$score" -lt "$AUDIT_WARN_SCORE" ]; then
    echo "WARNING: security score $score/$total ($grade)"
    status=2
else
    echo "OK: security score $score/$total ($grade)"
    status=0
fi
printf '%s' "$results"
exit "$status"
