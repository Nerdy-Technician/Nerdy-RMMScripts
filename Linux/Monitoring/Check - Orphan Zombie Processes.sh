#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Orphan Zombie Processes
# DESCRIPTION: Counts zombie processes and orphaned terminal processes, and lists them with their parents when above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         ZOMBIE_WARN=1   Warn when more than this many zombie processes exist
# ENV:         ZOMBIE_ALERT=20   Alert when more than this many zombie processes exist
# ENV:         ORPHAN_WARN=5   Warn when more than this many orphaned terminal processes exist
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

ZOMBIE_WARN="${ZOMBIE_WARN:-1}"
ZOMBIE_ALERT="${ZOMBIE_ALERT:-20}"
ORPHAN_WARN="${ORPHAN_WARN:-5}"

# Zombies: state Z. Show the parent, since only the parent can reap them.
zombies=$(ps -eo pid=,ppid=,stat=,comm= 2>/dev/null | awk '$3 ~ /^Z/')
# Orphans: re-parented to PID 1 but still attached to a terminal (their shell/session died).
# Plain daemons also have PPID 1 but no terminal, and getty/login own their console by design.
orphans=$(ps -eo pid=,ppid=,tty=,user=,etime=,comm= 2>/dev/null |
    awk '$2 == 1 && $3 != "?" && $6 !~ /^(a|min|s|f)?getty$|^login$|^systemd$/')

zombie_count=$(printf '%s' "$zombies" | grep -c . || true)
orphan_count=$(printf '%s' "$orphans" | grep -c . || true)

status=0
if [ "$zombie_count" -gt "$ZOMBIE_ALERT" ]; then
    status=1
elif [ "$zombie_count" -gt "$ZOMBIE_WARN" ] || [ "$orphan_count" -gt "$ORPHAN_WARN" ]; then
    status=2
fi

summary="zombies=$zombie_count orphans=$orphan_count"
case "$status" in
    1) echo "ALERT: $summary (zombie limit $ZOMBIE_ALERT)" ;;
    2) echo "WARNING: $summary (limits: zombies $ZOMBIE_WARN, orphans $ORPHAN_WARN)" ;;
    *) echo "OK: $summary" ;;
esac

if [ "$zombie_count" -gt 0 ]; then
    echo "Zombie processes (pid, parent pid, parent name, zombie name):"
    while read -r pid ppid _ comm; do
        parent=$(ps -o comm= -p "$ppid" 2>/dev/null)
        printf '  %-8s %-8s %-20s %s\n' "$pid" "$ppid" "${parent:-?}" "$comm"
    done <<< "$zombies" | head -n 25
fi
if [ "$orphan_count" -gt 0 ]; then
    echo "Orphaned terminal processes (pid, ppid, tty, user, elapsed, name):"
    printf '%s\n' "$orphans" | head -n 25
fi
exit "$status"
