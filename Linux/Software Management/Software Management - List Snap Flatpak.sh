#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - List Snap Flatpak
# DESCRIPTION: Lists installed Snap and Flatpak packages with versions.
# MODIFIES:    No
# TIMEOUT:     60
# EXIT CODES:  0 OK | 1 Error (package list could not be read)
#
set -uo pipefail

have_snap=0
have_flatpak=0
command -v snap >/dev/null 2>&1 && have_snap=1
command -v flatpak >/dev/null 2>&1 && have_flatpak=1

if [ "$have_snap" -eq 0 ] && [ "$have_flatpak" -eq 0 ]; then
    echo "SKIP: neither snap nor flatpak is installed"
    exit 0
fi

status=0
details=""
snap_count=0
flatpak_count=0

if [ "$have_snap" -eq 1 ]; then
    if snaps=$(snap list 2>&1); then
        snap_count=$(printf '%s\n' "$snaps" | awk 'NR > 1' | grep -c . || true)
        details+="--- Snap packages"$'\n'"$snaps"$'\n'
    elif printf '%s' "$snaps" | grep -qi 'no snaps'; then
        details+="--- Snap packages"$'\n'"(none)"$'\n'
    else
        details+="--- Snap: could not list packages: $snaps"$'\n'
        status=1
    fi
fi

if [ "$have_flatpak" -eq 1 ]; then
    if flatpaks=$(flatpak list --columns=application,version,branch,installation 2>&1); then
        flatpak_count=$(printf '%s\n' "$flatpaks" | grep -c . || true)
        details+="--- Flatpak packages"$'\n'"${flatpaks:-(none)}"$'\n'
    else
        details+="--- Flatpak: could not list packages: $flatpaks"$'\n'
        status=1
    fi
fi

if [ "$status" -eq 0 ]; then
    echo "OK: $snap_count snap(s), $flatpak_count flatpak(s) installed"
else
    echo "ERROR: could not read all package lists ($snap_count snap(s), $flatpak_count flatpak(s))"
fi
printf '%s' "$details"
exit "$status"
