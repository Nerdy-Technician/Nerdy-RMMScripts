#!/usr/bin/env bash
#
# SYNOPSIS:    Check - Borg Backup Age
# DESCRIPTION: Reads the newest BorgBackup archive and alerts when the repository is unreachable, empty, or the backup is too old.
# MODIFIES:    No
# TIMEOUT:     300
# ENV:         BORG_REPO=               Repository location, e.g. ssh://user@host/./repo or /srv/borg/repo
# ENV:         BORG_PASSPHRASE=         Repository passphrase (or use BORG_PASSCOMMAND; omit for unencrypted repos)
# ENV:         BORG_PASSCOMMAND=        Command that prints the passphrase, e.g. 'cat /root/.borg-pass'
# ENV:         BACKUP_WARN_HOURS=26     Warning when the newest archive is older than this (hours)
# ENV:         BACKUP_ALERT_HOURS=50    Alert when the newest archive is older than this (hours)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    borg; jq or python3
#
set -uo pipefail

BACKUP_WARN_HOURS="${BACKUP_WARN_HOURS:-26}"
BACKUP_ALERT_HOURS="${BACKUP_ALERT_HOURS:-50}"
CMD_TIMEOUT=240

# An RMM may pass unused settings as empty strings. borg treats an empty BORG_PASSPHRASE as
# the passphrase (and then ignores BORG_PASSCOMMAND), so drop empty ones.
for v in BORG_REPO BORG_PASSPHRASE BORG_PASSCOMMAND; do
    [ -z "${!v:-}" ] && unset "$v"
done

if ! command -v borg >/dev/null 2>&1; then
    echo "SKIP: borg is not installed"
    exit 0
fi

if [ -z "${BORG_REPO:-}" ]; then
    echo "ERROR: BORG_REPO is not set"
    exit 1
fi

if command -v jq >/dev/null 2>&1; then
    parser="jq"
elif command -v python3 >/dev/null 2>&1; then
    parser="python3"
else
    echo "ERROR: neither jq nor python3 is available to parse borg output"
    exit 1
fi

# Never let ssh stop for a password or host-key prompt.
export BORG_RSH="${BORG_RSH:-ssh -o BatchMode=yes -o ConnectTimeout=20}"

# Remove anything that could reveal the repository location or credentials from error text.
sanitize() {
    local text="$1"
    text="${text//"$BORG_REPO"/<repository>}"
    if [ -n "${BORG_PASSPHRASE:-}" ]; then
        text="${text//"$BORG_PASSPHRASE"/<redacted>}"
    fi
    printf '%s\n' "$text" | sed -E 's#://[^/@ ]+@#://<redacted>@#g'
}

# --bypass-lock (borg >= 1.1) lets the check read while a backup holds the repository lock.
args=(list --last 1 --json)
borg_ver=$(borg --version 2>/dev/null | awk '{print $2}')
case "$borg_ver" in
    1.0*|"") ;;
    1.*) args=(--bypass-lock "${args[@]}") ;;
esac

errfile=$(mktemp)
trap 'rm -f "$errfile"' EXIT
if command -v timeout >/dev/null 2>&1; then
    json=$(timeout "$CMD_TIMEOUT" borg "${args[@]}" </dev/null 2>"$errfile")
else
    json=$(borg "${args[@]}" </dev/null 2>"$errfile")
fi
rc=$?

# borg 1.2+: 0 = success, 1 = warning (still valid output), 2+ = error.
if [ "$rc" -ne 0 ] && { [ "$rc" -ne 1 ] || [ -z "$json" ]; }; then
    if [ "$rc" -eq 124 ]; then
        echo "ALERT: borg repository did not respond within ${CMD_TIMEOUT}s"
    else
        echo "ALERT: borg repository unreachable or unreadable (borg exit $rc)"
    fi
    sanitize "$(tail -n 5 "$errfile")"
    exit 1
fi

# name<TAB>start time
if [ "$parser" = "jq" ]; then
    row=$(printf '%s' "$json" | jq -r '(.archives // [])[-1] // empty | [.name, (.start // .time)] | @tsv' 2>/dev/null)
    prc=$?
else
    row=$(printf '%s' "$json" | python3 -c '
import json, sys
a = json.load(sys.stdin).get("archives") or []
if a:
    print("\t".join([a[-1].get("name", ""), a[-1].get("start") or a[-1].get("time", "")]))
' 2>/dev/null)
    prc=$?
fi
if [ "$prc" -ne 0 ]; then
    echo "ERROR: could not parse borg archive list"
    exit 1
fi
if [ -z "$row" ]; then
    echo "ALERT: borg repository contains no archives"
    exit 1
fi

IFS=$'\t' read -r aname astart <<< "$row"
# borg 1.x reports local time without a zone, which date -d also treats as local time.
ts=$(date -d "$astart" +%s 2>/dev/null || echo 0)
if [ "$ts" -eq 0 ]; then
    echo "ERROR: could not read the archive timestamp '$astart'"
    exit 1
fi

now=$(date +%s)
age_h=$(( (now - ts) / 3600 ))
if [ "$age_h" -ge "$BACKUP_ALERT_HOURS" ]; then
    echo "ALERT: newest borg archive is ${age_h}h old (alert at ${BACKUP_ALERT_HOURS}h)"
    status=1
elif [ "$age_h" -ge "$BACKUP_WARN_HOURS" ]; then
    echo "WARNING: newest borg archive is ${age_h}h old (warning at ${BACKUP_WARN_HOURS}h)"
    status=2
else
    echo "OK: newest borg archive is ${age_h}h old"
    status=0
fi
echo "Newest archive: $aname (started ${astart%%.*})"
exit "$status"
