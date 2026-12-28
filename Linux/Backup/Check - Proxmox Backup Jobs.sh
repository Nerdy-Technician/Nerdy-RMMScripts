#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Proxmox Backup Jobs
# DESCRIPTION: Reviews vzdump backup tasks on this Proxmox VE node over the lookback window and reports each VMID's result.
# MODIFIES:    No
# TIMEOUT:     120
# ENV:         PVE_BACKUP_LOOKBACK_HOURS=26   How far back to look for vzdump tasks (hours)
# ENV:         PVE_BACKUP_REQUIRE=1           1 = warn when no backup task ran in the window, 0 = OK without backups
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    Proxmox VE (pvesh); jq, python3 or perl to parse JSON
#
set -uo pipefail

PVE_BACKUP_LOOKBACK_HOURS="${PVE_BACKUP_LOOKBACK_HOURS:-26}"
PVE_BACKUP_REQUIRE="${PVE_BACKUP_REQUIRE:-1}"
CMD_TIMEOUT=30

run() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$CMD_TIMEOUT" "$@"
    else
        "$@"
    fi
}

if ! command -v pvesh >/dev/null 2>&1 || [ ! -d /etc/pve ]; then
    echo "SKIP: not a Proxmox VE node (pvesh or /etc/pve not found)"
    exit 0
fi

if command -v jq >/dev/null 2>&1; then
    parser="jq"
elif command -v python3 >/dev/null 2>&1; then
    parser="python3"
elif command -v perl >/dev/null 2>&1; then
    parser="perl"
else
    echo "ERROR: none of jq, python3 or perl is available to parse pvesh output"
    exit 1
fi

# Convert pvesh JSON to tab-separated rows.
#   tasks: upid, id (VMID or empty), status (empty while running), starttime, endtime
#   log:   one log line per row
json_rows() {
    local mode="$1"
    case "$parser" in
        jq)
            if [ "$mode" = "tasks" ]; then
                jq -r '.[]? | [.upid, (.id // ""), (.status // ""), (.starttime // 0 | tostring), (.endtime // 0 | tostring)] | @tsv'
            else
                jq -r '.[]? | .t // empty'
            fi ;;
        python3)
            python3 -c '
import json, sys
mode = sys.argv[1]
for x in json.load(sys.stdin) or []:
    if mode == "tasks":
        print("\t".join(str(x.get(k) or "") for k in ("upid", "id", "status", "starttime", "endtime")))
    elif x.get("t") is not None:
        print(x["t"])
' "$mode" ;;
        perl)
            perl -MJSON::PP -e '
local $/; my $d = JSON::PP::decode_json(<STDIN>) || [];
for my $x (@$d) {
    if ($ARGV[0] eq "tasks") { print join("\t", map { defined $x->{$_} ? $x->{$_} : "" } qw(upid id status starttime endtime)), "\n"; }
    elsif (defined $x->{t}) { print $x->{t}, "\n"; }
}' "$mode" ;;
    esac
}

# Node name: /etc/pve/local points at nodes/<name>; fall back to the short hostname.
node=$(readlink /etc/pve/local 2>/dev/null)
node="${node##*/}"
[ -n "$node" ] || node=$(hostname -s 2>/dev/null || hostname)

now=$(date +%s)
since=$(( now - PVE_BACKUP_LOOKBACK_HOURS * 3600 ))

tasks_json=$(run pvesh get "/nodes/$node/tasks" --typefilter vzdump --since "$since" --limit 1000 --output-format json 2>/dev/null)
rc=$?
if [ "$rc" -ne 0 ]; then
    echo "ERROR: 'pvesh get /nodes/$node/tasks' failed (exit $rc)"
    exit 1
fi
tasks=$(printf '%s' "$tasks_json" | json_rows tasks 2>/dev/null)

if [ -z "$tasks" ]; then
    if [ "$PVE_BACKUP_REQUIRE" = "1" ]; then
        echo "WARNING: no vzdump backup tasks on node $node in the last ${PVE_BACKUP_LOOKBACK_HOURS}h"
        exit 2
    fi
    echo "OK: no vzdump backup tasks on node $node in the last ${PVE_BACKUP_LOOKBACK_HOURS}h (not required)"
    exit 0
fi

status=0
failed=0
warned=0
ok=0
details=""

while IFS=$'\t' read -r upid vmid tstatus tstart _; do
    [ -n "$upid" ] || continue
    when=$(date -d "@${tstart:-0}" '+%Y-%m-%d %H:%M' 2>/dev/null)

    # Per-VM results live in the task log, since one job can back up many guests.
    log=$(run pvesh get "/nodes/$node/tasks/$upid/log" --limit 50000 --output-format json 2>/dev/null | json_rows log 2>/dev/null)
    vm_lines=$(printf '%s\n' "$log" | awk '
        /Starting Backup of VM [0-9]+/ { match($0, /VM [0-9]+/); id = substr($0, RSTART + 3, RLENGTH - 3); if (!(id in st)) { order[++n] = id; st[id] = "started" } }
        /Finished Backup of VM [0-9]+/ { match($0, /VM [0-9]+/); id = substr($0, RSTART + 3, RLENGTH - 3); st[id] = "OK" }
        /Backup of VM [0-9]+ failed/   { match($0, /VM [0-9]+/); id = substr($0, RSTART + 3, RLENGTH - 3); if (!(id in st)) order[++n] = id; st[id] = "FAILED"; m = $0; sub(/^.*failed - */, "", m); msg[id] = m }
        END { for (i = 1; i <= n; i++) { id = order[i]; printf "%s\t%s\t%s\n", id, st[id], msg[id] } }')

    case "$tstatus" in
        OK)          tlevel="ok" ;;
        WARNINGS*)   tlevel="WARNING" ;;
        "")          tlevel="running" ;;
        *)           tlevel="ALERT" ;;
    esac

    if [ -n "$vm_lines" ]; then
        while IFS=$'\t' read -r id vstatus vmsg; do
            case "$vstatus" in
                OK)      level="ok"; ok=$((ok + 1)) ;;
                FAILED)  level="ALERT"; failed=$((failed + 1)) ;;
                *)
                    if [ "$tlevel" = "running" ]; then level="running"
                    else level="ALERT"; failed=$((failed + 1)); vmsg="no 'Finished' line in task log"; fi ;;
            esac
            details+=$(printf '%-8s VMID %-6s %-8s %s  %s' "$level" "$id" "$vstatus" "$when" "$vmsg")$'\n'
        done <<< "$vm_lines"
        if [ "$tlevel" = "WARNING" ]; then
            warned=$((warned + 1))
            details+=$(printf '%-8s task     %s  %s' "WARNING" "$tstatus" "$when")$'\n'
        elif [ "$tlevel" = "ALERT" ] && ! printf '%s\n' "$vm_lines" | grep -q $'\tFAILED'; then
            failed=$((failed + 1))
            details+=$(printf '%-8s task     %s  %s' "ALERT" "$tstatus" "$when")$'\n'
        fi
    else
        # Log unreadable or no per-VM lines: judge by the task status alone.
        case "$tlevel" in
            ok)      ok=$((ok + 1)) ;;
            WARNING) warned=$((warned + 1)) ;;
            ALERT)   failed=$((failed + 1)) ;;
        esac
        details+=$(printf '%-8s VMID %-6s %-8s %s' "$tlevel" "${vmid:-all}" "${tstatus:-running}" "$when")$'\n'
    fi
done <<< "$tasks"

if [ "$failed" -gt 0 ]; then
    status=1
    echo "ALERT: $failed failed backup(s) on node $node in the last ${PVE_BACKUP_LOOKBACK_HOURS}h ($ok OK)"
elif [ "$warned" -gt 0 ]; then
    status=2
    echo "WARNING: $warned backup task(s) finished with warnings on node $node ($ok OK)"
elif [ "$ok" -eq 0 ] && [ "$PVE_BACKUP_REQUIRE" = "1" ]; then
    status=2
    echo "WARNING: no completed backups on node $node in the last ${PVE_BACKUP_LOOKBACK_HOURS}h (tasks still running?)"
else
    echo "OK: $ok backup(s) succeeded on node $node in the last ${PVE_BACKUP_LOOKBACK_HOURS}h"
fi
printf '%s' "$details"
exit "$status"
