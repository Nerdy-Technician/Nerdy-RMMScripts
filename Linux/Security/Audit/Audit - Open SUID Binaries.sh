#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Open SUID Binaries
# DESCRIPTION: Lists SUID/SGID binaries on local filesystems and warns on any that are not in the known-safe allowlist.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         SUID_EXTRA_ALLOWED=   Space separated extra paths to treat as known-safe
# ENV:         SUID_SCAN_PATHS=/     Space separated directories to scan (each stays on its own filesystem)
# ENV:         SCAN_TIMEOUT=240      Seconds allowed for the filesystem scan
# EXIT CODES:  0 OK | 1 Error (scan failed or timed out) | 2 Warning (binaries not in the allowlist)
#
set -uo pipefail

SUID_EXTRA_ALLOWED="${SUID_EXTRA_ALLOWED:-}"
SUID_SCAN_PATHS="${SUID_SCAN_PATHS:-/}"
SCAN_TIMEOUT="${SCAN_TIMEOUT:-240}"

# Binaries that ship SUID/SGID on mainstream Debian/Ubuntu/RHEL installs. Both /bin and /usr/bin forms
# are matched because merged-/usr systems may report either.
known_safe="
sudo sudoedit su passwd chsh chfn gpasswd newgrp chage expiry mount umount fusermount fusermount3
pkexec ping ping6 crontab at wall write ssh-agent unix_chkpwd pam_timestamp_check pam_extrausers_chkpwd
mount.nfs mount.cifs mount.ecryptfs_private ntfs-3g staprun Xorg.wrap dotlockfile mlocate plocate
locate bsd-write traceroute6.iputils userhelper usernetctl grub2-set-bootflag newuidmap newgidmap
ssh-keysign polkit-agent-helper-1 dbus-daemon-launch-helper chrome-sandbox snap-confine
utempter vmware-user-suid-wrapper lxc-user-nic suexec
"
# Directories where those names are expected to live.
safe_dirs="/bin /sbin /usr/bin /usr/sbin /usr/lib /usr/lib64 /usr/libexec /usr/lib/openssh /usr/lib/dbus-1.0 /usr/lib/policykit-1 /usr/lib/polkit-1 /usr/lib/snapd /usr/lib/eject /usr/lib/xorg /usr/libexec/openssh /usr/lib/x86_64-linux-gnu/utempter /usr/lib/aarch64-linux-gnu/utempter"

read -r -a scan_paths <<< "$SUID_SCAN_PATHS"
found=$(timeout "$SCAN_TIMEOUT" find "${scan_paths[@]}" -xdev \
    \( -path /proc -o -path /sys -o -path /dev -o -path /run -o -path /snap -o -path /var/lib/docker -o -path /var/lib/containers \) -prune \
    -o -type f \( -perm -4000 -o -perm -2000 \) -print 2>/dev/null | sort -u)
rc=$?
if [ "$rc" -eq 124 ]; then
    echo "ERROR: SUID/SGID scan timed out after ${SCAN_TIMEOUT}s (raise SCAN_TIMEOUT or narrow SUID_SCAN_PATHS)"
    exit 1
fi

total=0
unknown=()
listing=""
while IFS= read -r f; do
    [ -z "$f" ] && continue
    total=$((total + 1))
    mode=$(stat -c '%A %U:%G' "$f" 2>/dev/null)
    name="${f##*/}"
    dir="${f%/*}"
    if [[ " $SUID_EXTRA_ALLOWED " == *" $f "* ]] ||
        { [[ $'\n'"$known_safe" == *[[:space:]]"$name"[[:space:]]* ]] && [[ " $safe_dirs " == *" $dir "* ]]; }; then
        listing+=$(printf 'known    %-12s %s' "${mode%% *}" "$f")$'\n'
    else
        unknown+=("$f")
        listing+=$(printf 'UNKNOWN  %-12s %s  (%s)' "${mode%% *}" "$f" "${mode#* }")$'\n'
    fi
done <<< "$found"

if [ "${#unknown[@]}" -gt 0 ]; then
    echo "WARNING: ${#unknown[@]} of $total SUID/SGID binaries are not in the known-safe list"
    status=2
else
    echo "OK: all $total SUID/SGID binaries are in the known-safe list"
    status=0
fi
printf '%s' "$listing" | sort -r
exit "$status"
