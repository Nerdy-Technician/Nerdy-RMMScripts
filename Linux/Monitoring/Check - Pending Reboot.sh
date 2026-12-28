#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Pending Reboot
# DESCRIPTION: Reports whether the system needs a reboot (reboot-required flags, needs-restarting, newer kernel installed) and lists the reasons.
# MODIFIES:    No
# TIMEOUT:     60
# EXIT CODES:  0 OK | 2 Warning (reboot pending)
#
set -uo pipefail

CMD_TIMEOUT=30

run() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$CMD_TIMEOUT" "$@"
    else
        "$@"
    fi
}

reasons=()
extra=""

# Debian / Ubuntu: set by package maintainer scripts (kernel, libc, dbus...).
for flag in /var/run/reboot-required /run/reboot-required; do
    if [ -f "$flag" ]; then
        reasons+=("$flag exists")
        pkgs="${flag}.pkgs"
        if [ -s "$pkgs" ]; then
            extra+="Packages requesting a reboot:"$'\n'
            extra+=$(sort -u "$pkgs" | head -n 30 | sed 's/^/  /')$'\n'
        fi
        break
    fi
done

# openSUSE / SLES.
if [ -f /run/reboot-needed ]; then
    reasons+=("/run/reboot-needed exists")
fi
if command -v zypper >/dev/null 2>&1; then
    run zypper --non-interactive --quiet needs-rebooting >/dev/null 2>&1
    [ $? -eq 102 ] && reasons+=("zypper needs-rebooting: core packages updated")
fi

# RHEL / Fedora / Alma / Rocky (yum-utils / dnf-utils).
if command -v needs-restarting >/dev/null 2>&1; then
    nr_out=$(run needs-restarting -r 2>/dev/null)
    if [ $? -eq 1 ]; then
        reasons+=("needs-restarting -r: reboot required")
        upd=$(printf '%s\n' "$nr_out" | awk '/^ *\* / {sub(/^ *\* */, ""); print "  " $0}' | head -n 30)
        [ -n "$upd" ] && extra+="Updated since boot (needs-restarting):"$'\n'"$upd"$'\n'
    fi
fi

# Running kernel vs newest installed kernel (skipped in containers, where /boot is empty).
running=$(uname -r)
newest=""
if compgen -G "/boot/vmlinuz-*" >/dev/null 2>&1; then
    newest=$(find /boot -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' 2>/dev/null \
        | sed 's/^vmlinuz-//' \
        | grep -E '^[0-9]+\.[0-9]+' \
        | grep -vE 'rescue' \
        | sort -V | tail -n 1)
fi
if [ -z "$newest" ] && [ -d /lib/modules ]; then
    newest=$(find /lib/modules -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null \
        | grep -E '^[0-9]+\.[0-9]+' | sort -V | tail -n 1)
fi
if [ -n "$newest" ] && [ "$newest" != "$running" ]; then
    higher=$(printf '%s\n%s\n' "$running" "$newest" | sort -V | tail -n 1)
    if [ "$higher" = "$newest" ]; then
        reasons+=("newer kernel installed: running $running, newest $newest")
    fi
fi
if [ -d "/lib/modules" ] && [ -n "$newest" ] && [ ! -d "/lib/modules/$running" ]; then
    reasons+=("modules for the running kernel $running are no longer installed")
fi

uptime_str=$(uptime -p 2>/dev/null || true)

if [ "${#reasons[@]}" -gt 0 ]; then
    echo "WARNING: reboot pending (${#reasons[@]} reason(s))"
    printf '  - %s\n' "${reasons[@]}"
    printf '%s' "$extra"
    echo "Running kernel: $running${uptime_str:+ ($uptime_str)}"
    exit 2
fi

echo "OK: no reboot pending"
echo "Running kernel: $running${newest:+ (newest installed: $newest)}${uptime_str:+, $uptime_str}"
exit 0
