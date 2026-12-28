#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Restic Backup Age
# DESCRIPTION: Reads the newest restic snapshot and alerts when the repository is unreachable, empty, or the backup is too old.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         RESTIC_REPOSITORY=        Repository location (or set RESTIC_REPOSITORY_FILE)
# ENV:         RESTIC_PASSWORD_FILE=     File holding the repository password (or RESTIC_PASSWORD / RESTIC_PASSWORD_COMMAND)
# ENV:         RESTIC_HOST=              Only consider snapshots from this host (default: all hosts)
# ENV:         BACKUP_WARN_HOURS=26      Warning when the newest snapshot is older than this (hours)
# ENV:         BACKUP_ALERT_HOURS=50     Alert when the newest snapshot is older than this (hours)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    restic; jq or python3
#
set -uo pipefail

RESTIC_HOST="${RESTIC_HOST:-}"
BACKUP_WARN_HOURS="${BACKUP_WARN_HOURS:-26}"
BACKUP_ALERT_HOURS="${BACKUP_ALERT_HOURS:-50}"
CMD_TIMEOUT=240

# An RMM may pass unused settings as empty strings; drop them so restic falls back correctly.
for v in RESTIC_REPOSITORY RESTIC_REPOSITORY_FILE RESTIC_PASSWORD RESTIC_PASSWORD_FILE RESTIC_PASSWORD_COMMAND; do
    [ -z "${!v:-}" ] && unset "$v"
done

if ! command -v restic >/dev/null 2>&1; then
    echo "SKIP: restic is not installed"
    exit 0
fi

if [ -z "${RESTIC_REPOSITORY:-}" ] && [ -z "${RESTIC_REPOSITORY_FILE:-}" ]; then
    echo "ERROR: RESTIC_REPOSITORY (or RESTIC_REPOSITORY_FILE) is not set"
    exit 1
fi
if [ -z "${RESTIC_PASSWORD:-}" ] && [ -z "${RESTIC_PASSWORD_FILE:-}" ] && [ -z "${RESTIC_PASSWORD_COMMAND:-}" ]; then
    echo "ERROR: no repository password: set RESTIC_PASSWORD_FILE, RESTIC_PASSWORD or RESTIC_PASSWORD_COMMAND"
    exit 1
fi
if [ -n "${RESTIC_PASSWORD_FILE:-}" ] && [ ! -r "$RESTIC_PASSWORD_FILE" ]; then
    echo "ERROR: RESTIC_PASSWORD_FILE is set but the file is not readable"
    exit 1
fi

if command -v jq >/dev/null 2>&1; then
    parser="jq"
elif command -v python3 >/dev/null 2>&1; then
    parser="python3"
else
    echo "ERROR: neither jq nor python3 is available to parse restic output"
    exit 1
fi

# Remove anything that could reveal the repository location or credentials from error text.
sanitize() {
    local text="$1"
    if [ -n "${RESTIC_REPOSITORY:-}" ]; then
        text="${text//"$RESTIC_REPOSITORY"/<repository>}"
    fi
    if [ -n "${RESTIC_PASSWORD:-}" ]; then
        text="${text//"$RESTIC_PASSWORD"/<redacted>}"
    fi
    printf '%s\n' "$text" | sed -E 's#://[^/@ ]+@#://<redacted>@#g'
}

args=(snapshots --json --latest 1 --no-lock --no-cache)
[ -n "$RESTIC_HOST" ] && args+=(--host "$RESTIC_HOST")

errfile=$(mktemp)
trap 'rm -f "$errfile"' EXIT
if command -v timeout >/dev/null 2>&1; then
    json=$(timeout "$CMD_TIMEOUT" restic "${args[@]}" </dev/null 2>"$errfile")
else
    json=$(restic "${args[@]}" </dev/null 2>"$errfile")
fi
rc=$?

if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 124 ]; then
        echo "ALERT: restic repository did not respond within ${CMD_TIMEOUT}s"
    else
        echo "ALERT: restic repository unreachable or unreadable (restic exit $rc)"
    fi
    sanitize "$(tail -n 5 "$errfile")"
    exit 1
fi

# One line per snapshot: time<TAB>hostname<TAB>short id<TAB>paths
if [ "$parser" = "jq" ]; then
    rows=$(printf '%s' "$json" | jq -r '.[]? | [.time, .hostname, (.short_id // .id[0:8]), ((.paths // []) | join(","))] | @tsv' 2>/dev/null)
    prc=$?
else
    rows=$(printf '%s' "$json" | python3 -c '
import json, sys
for s in json.load(sys.stdin) or []:
    print("\t".join([s.get("time", ""), s.get("hostname", ""), s.get("short_id") or s.get("id", "")[:8], ",".join(s.get("paths") or [])]))
' 2>/dev/null)
    prc=$?
fi
if [ "$prc" -ne 0 ]; then
    echo "ERROR: could not parse restic snapshot list"
    exit 1
fi

if [ -z "$rows" ]; then
    echo "ALERT: no restic snapshots found${RESTIC_HOST:+ for host $RESTIC_HOST}"
    exit 1
fi

now=$(date +%s)
newest_ts=0
newest_line=""
details=""
while IFS=$'\t' read -r stime shost sid spaths; do
    ts=$(date -d "$stime" +%s 2>/dev/null || echo 0)
    age_h=$(( (now - ts) / 3600 ))
    details+=$(printf '  %-10s %-20s %-25s %4sh ago  %s' "$sid" "$shost" "${stime%%.*}" "$age_h" "$spaths")$'\n'
    if [ "$ts" -gt "$newest_ts" ]; then
        newest_ts="$ts"
        newest_line="$sid from $shost at ${stime%%.*}"
    fi
done <<< "$rows"

if [ "$newest_ts" -eq 0 ]; then
    echo "ERROR: could not read snapshot timestamps"
    printf '%s' "$details"
    exit 1
fi

age_h=$(( (now - newest_ts) / 3600 ))
if [ "$age_h" -ge "$BACKUP_ALERT_HOURS" ]; then
    echo "ALERT: newest restic snapshot is ${age_h}h old (alert at ${BACKUP_ALERT_HOURS}h)"
    status=1
elif [ "$age_h" -ge "$BACKUP_WARN_HOURS" ]; then
    echo "WARNING: newest restic snapshot is ${age_h}h old (warning at ${BACKUP_WARN_HOURS}h)"
    status=2
else
    echo "OK: newest restic snapshot is ${age_h}h old"
    status=0
fi
echo "Newest: $newest_line"
echo "Latest snapshot per host/path set:"
printf '%s' "$details"
exit "$status"
