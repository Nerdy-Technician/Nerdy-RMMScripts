#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - OS Update
# DESCRIPTION: Installs all pending OS package updates non-interactively (apt/nala or dnf/yum), logs the run and reports whether a reboot is needed.
# MODIFIES:    Yes
# TIMEOUT:     3600
# ENV:         USE_NALA=Yes                         Yes = use Nala instead of apt-get when it is installed
# ENV:         FULL_UPGRADE=No                      Yes = apt full-upgrade (may remove packages); No = upgrade with new dependencies
# ENV:         AUTOREMOVE=Yes                       Yes = remove packages that are no longer needed afterwards
# ENV:         REBOOT_IF_REQUIRED=No                Yes = schedule a reboot when updates require one
# ENV:         REBOOT_DELAY_MIN=5                   Minutes to wait before that reboot
# ENV:         LOG_FILE=/var/log/rmm-os-update.log  Full package manager output is appended here
# EXIT CODES:  0 Updated, no reboot needed (or reboot scheduled) | 1 Failed | 2 Updated, reboot required
#
set -uo pipefail

USE_NALA="${USE_NALA:-Yes}"
FULL_UPGRADE="${FULL_UPGRADE:-No}"
AUTOREMOVE="${AUTOREMOVE:-Yes}"
REBOOT_IF_REQUIRED="${REBOOT_IF_REQUIRED:-No}"
REBOOT_DELAY_MIN="${REBOOT_DELAY_MIN:-5}"
LOG_FILE="${LOG_FILE:-/var/log/rmm-os-update.log}"

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a          # Ubuntu needrestart: restart services without asking
export APT_LISTCHANGES_FRONTEND=none

if ! [[ "$REBOOT_DELAY_MIN" =~ ^[0-9]+$ ]]; then
    echo "ERROR: REBOOT_DELAY_MIN must be a whole number, got '$REBOOT_DELAY_MIN'"
    exit 1
fi

mkdir -p "$(dirname "$LOG_FILE")" || { echo "ERROR: cannot create the log directory for $LOG_FILE"; exit 1; }
{
    echo
    echo "===== OS update started $(date '+%F %T') ====="
} >> "$LOG_FILE"

# Run a command, appending its output to the log; return its exit code.
run() {
    echo "+ $*" >> "$LOG_FILE"
    "$@" >> "$LOG_FILE" 2>&1
}

# Number of pending updates, used for the summary.
pending_count() {
    case "$PM" in
        apt) LC_ALL=C apt list --upgradable 2>/dev/null | grep -c -F '[upgradable from' ;;
        dnf|yum) "$PM" -q check-update 2>/dev/null | awk 'NF == 3 && $1 ~ /\./' | wc -l ;;
    esac
}

reboot_required() {
    case "$PM" in
        apt)
            [ -f /var/run/reboot-required ]
            ;;
        dnf|yum)
            if command -v needs-restarting >/dev/null 2>&1; then
                ! needs-restarting -r >/dev/null 2>&1
            else
                # Fallback: newest installed kernel differs from the running one.
                local newest
                newest=$(rpm -q --last kernel-core kernel 2>/dev/null | head -n 1 | awk '{print $1}' | sed -E 's/^kernel(-core)?-//')
                [ -n "$newest" ] && [ "$newest" != "$(uname -r)" ]
            fi
            ;;
    esac
}

failed=""
if command -v apt-get >/dev/null 2>&1; then
    PM="apt"
    apt_opts=(-y -q -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
    # Finish any interrupted dpkg run first.
    run dpkg --configure -a || failed+="dpkg --configure; "
    if [ "${USE_NALA,,}" = "yes" ] && command -v nala >/dev/null 2>&1; then
        tool="nala"
        run nala update || failed+="nala update; "
        before=$(pending_count)
        if [ "${FULL_UPGRADE,,}" = "yes" ]; then
            run nala full-upgrade -y --no-autoremove -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold || failed+="nala full-upgrade; "
        else
            run nala upgrade -y --no-autoremove -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold || failed+="nala upgrade; "
        fi
        if [ "${AUTOREMOVE,,}" = "yes" ]; then
            run nala autoremove -y || failed+="nala autoremove; "
        fi
    else
        tool="apt-get"
        run apt-get update -q -o DPkg::Lock::Timeout=600 || failed+="apt-get update; "
        before=$(pending_count)
        if [ "${FULL_UPGRADE,,}" = "yes" ]; then
            run apt-get "${apt_opts[@]}" dist-upgrade || failed+="apt-get dist-upgrade; "
        else
            run apt-get "${apt_opts[@]}" --with-new-pkgs upgrade || failed+="apt-get upgrade; "
        fi
        if [ "${AUTOREMOVE,,}" = "yes" ]; then
            run apt-get "${apt_opts[@]}" autoremove --purge || failed+="apt-get autoremove; "
        fi
    fi
elif command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    PM=$(command -v dnf >/dev/null 2>&1 && echo dnf || echo yum)
    tool="$PM"
    run "$PM" -q makecache || failed+="$PM makecache; "
    before=$(pending_count)
    run "$PM" -y upgrade --refresh || failed+="$PM upgrade; "
    if [ "${AUTOREMOVE,,}" = "yes" ]; then
        run "$PM" -y autoremove || failed+="$PM autoremove; "
    fi
else
    echo "ERROR: no supported package manager (apt, dnf, yum)"
    exit 1
fi

after=$(pending_count)
installed=$(( ${before:-0} - ${after:-0} ))
[ "$installed" -lt 0 ] && installed=0
echo "===== OS update finished $(date '+%F %T') (failed: ${failed:-none}) =====" >> "$LOG_FILE"

if [ -n "$failed" ]; then
    echo "ERROR: OS update via $tool failed at: ${failed%; }"
    echo "pending before: ${before:-?}, still pending: ${after:-?}"
    echo "--- last lines of $LOG_FILE ---"
    tail -n 25 "$LOG_FILE"
    exit 1
fi

summary="updated $installed package(s) via $tool, ${after:-0} still pending"
if reboot_required; then
    if [ "${REBOOT_IF_REQUIRED,,}" = "yes" ]; then
        if shutdown -r "+$REBOOT_DELAY_MIN" "Rebooting to finish OS updates (RMM)" >/dev/null 2>&1; then
            echo "OK: $summary; reboot scheduled in $REBOOT_DELAY_MIN minute(s)"
            echo "log: $LOG_FILE"
            exit 0
        fi
        echo "WARNING: $summary; reboot required but could not be scheduled"
    else
        echo "WARNING: $summary; reboot required"
    fi
    [ -s /var/run/reboot-required.pkgs ] && echo "reboot requested by: $(sort -u /var/run/reboot-required.pkgs | paste -sd ' ' -)"
    echo "log: $LOG_FILE"
    exit 2
fi

echo "OK: $summary; no reboot required"
echo "log: $LOG_FILE"
exit 0
