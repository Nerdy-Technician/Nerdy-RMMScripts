#!/usr/bin/env bash
#
# SYNOPSIS:    Maintain - Kernel Prune
# DESCRIPTION: Removes old kernel packages, always keeping the running kernel, any newer kernel and the KEEP most recent older ones.
# MODIFIES:    Yes
# TIMEOUT:     1800
# ENV:         KEEP=2   Number of older kernels to keep in addition to the running kernel (minimum 1 on dnf)
# EXIT CODES:  0 Success or nothing to remove | 1 Failed
# REQUIRES:    apt (Debian/Ubuntu) or dnf (RHEL 8+/Fedora)
#
set -uo pipefail

KEEP="${KEEP:-2}"
export DEBIAN_FRONTEND=noninteractive

if ! [[ "$KEEP" =~ ^[0-9]+$ ]]; then
    echo "ERROR: KEEP must be a whole number, got '$KEEP'"
    exit 1
fi

RUNNING=$(uname -r)
if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --container --quiet; then
    echo "SKIP: running in a container; kernels are managed by the host"
    exit 0
fi

boot_free() { df -P -m /boot 2>/dev/null | awk 'NR == 2 {print $4}'; }

# --- Debian / Ubuntu ----------------------------------------------------------------------
prune_apt() {
    local installed versions v keep_list remove_versions pkgs pkg before after
    # Installed versioned kernel images, e.g. linux-image-6.8.0-45-generic -> 6.8.0-45-generic.
    installed=$(dpkg-query -W -f='${Package} ${Status}\n' 'linux-image-[0-9]*' 'linux-image-unsigned-[0-9]*' 2>/dev/null \
        | awk '$NF == "installed" && $(NF-1) == "ok" {print $1}')
    versions=$(sed -E 's/^linux-image-(unsigned-)?//' <<< "$installed" | sort -uV)

    if ! grep -qxF -- "$RUNNING" <<< "$versions"; then
        echo "ERROR: running kernel $RUNNING is not an installed linux-image package; refusing to prune"
        exit 1
    fi

    # Candidates: strictly older than the running kernel. Newer ones (installed but not
    # yet booted) are never touched. Keep the KEEP newest candidates.
    local older=()
    while IFS= read -r v; do
        [ -n "$v" ] || continue
        [ "$v" = "$RUNNING" ] && continue
        if [ "$(printf '%s\n%s\n' "$v" "$RUNNING" | sort -V | head -n 1)" = "$v" ]; then
            older+=("$v")
        fi
    done <<< "$versions"

    if [ "${#older[@]}" -le "$KEEP" ]; then
        echo "OK: nothing to remove (running $RUNNING, ${#older[@]} older kernel(s), keeping $KEEP)"
        exit 0
    fi

    remove_versions=("${older[@]:0:${#older[@]}-KEEP}")
    keep_list=("${older[@]:${#older[@]}-KEEP}")

    pkgs=()
    for v in "${remove_versions[@]}"; do
        # Never let a package for the running kernel slip into the list.
        [ "$v" = "$RUNNING" ] && continue
        for pkg in "linux-image-$v" "linux-image-unsigned-$v" "linux-modules-$v" "linux-modules-extra-$v" "linux-headers-$v"; do
            if dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed'; then
                pkgs+=("$pkg")
            fi
        done
    done

    before=$(boot_free)
    if ! output=$(apt-get purge -y -q -o DPkg::Lock::Timeout=300 "${pkgs[@]}" 2>&1); then
        echo "ERROR: apt-get purge failed"
        tail -n 20 <<< "$output"
        exit 1
    fi
    after=$(boot_free)

    echo "OK: removed ${#remove_versions[@]} old kernel(s); /boot free ${before:-?} MB -> ${after:-?} MB"
    echo "running: $RUNNING"
    echo "kept:    ${keep_list[*]:-none}"
    echo "removed: ${remove_versions[*]}"
    exit 0
}

# --- RHEL 8+ / Fedora ---------------------------------------------------------------------
prune_dnf() {
    local pkg count limit before after output
    # dnf itself never removes the running kernel.
    pkg="kernel-core"
    rpm -q "$pkg" >/dev/null 2>&1 || pkg="kernel"
    count=$(rpm -q "$pkg" 2>/dev/null | wc -l)
    limit=$(( KEEP + 1 ))
    [ "$limit" -lt 2 ] && limit=2

    if [ "$count" -le "$limit" ]; then
        echo "OK: nothing to remove (running $RUNNING, $count kernel(s) installed, limit $limit)"
        exit 0
    fi

    before=$(boot_free)
    if ! output=$(dnf -y -q remove --oldinstallonly --setopt "installonly_limit=$limit" kernel 2>&1); then
        echo "ERROR: dnf remove --oldinstallonly failed"
        tail -n 20 <<< "$output"
        exit 1
    fi
    after=$(boot_free)

    echo "OK: removed $(( count - $(rpm -q "$pkg" 2>/dev/null | wc -l) )) old kernel(s); /boot free ${before:-?} MB -> ${after:-?} MB"
    echo "running: $RUNNING"
    echo "installed:"
    rpm -q "$pkg" 2>/dev/null | sed 's/^/  /'
    exit 0
}

if command -v dpkg-query >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1; then
    prune_apt
elif command -v dnf >/dev/null 2>&1; then
    prune_dnf
else
    echo "SKIP: unsupported package manager (needs apt or dnf)"
    exit 0
fi
