#!/usr/bin/env bash
#
# SYNOPSIS:    Monitor - Active SSH Sessions
# DESCRIPTION: Counts established inbound SSH connections, lists the remote addresses and logged-in users, and alerts above the thresholds.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SSH_PORT=22   Port sshd listens on
# ENV:         SSH_SESSIONS_WARN=5   Warn when more than this many sessions are open
# ENV:         SSH_SESSIONS_ALERT=10   Alert when more than this many sessions are open
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
#
set -uo pipefail

SSH_PORT="${SSH_PORT:-22}"
SSH_SESSIONS_WARN="${SSH_SESSIONS_WARN:-5}"
SSH_SESSIONS_ALERT="${SSH_SESSIONS_ALERT:-10}"

if ! command -v ss >/dev/null 2>&1; then
    echo "SKIP: ss (iproute2) is not installed"
    exit 0
fi

# Established TCP connections whose local port is the sshd port.
connections=$(ss -Htn state established "( sport = :$SSH_PORT )" 2>/dev/null)
count=$(printf '%s' "$connections" | grep -c . || true)

if [ "$count" -gt "$SSH_SESSIONS_ALERT" ]; then
    echo "ALERT: $count active SSH sessions (limit $SSH_SESSIONS_ALERT)"
    status=1
elif [ "$count" -gt "$SSH_SESSIONS_WARN" ]; then
    echo "WARNING: $count active SSH sessions (limit $SSH_SESSIONS_WARN)"
    status=2
else
    echo "OK: $count active SSH session(s)"
    status=0
fi

if [ "$count" -gt 0 ]; then
    echo "Connections by remote address:"
    # Peer address is the last column; strip the port.
    printf '%s\n' "$connections" | awk '{p = $NF; sub(/:[0-9]+$/, "", p); print p}' |
        sort | uniq -c | sort -rn | awk '{printf "  %4s  %s\n", $1, $2}'
fi

# Remote logins show the source host in brackets; local X displays look like "(:0)".
logins=$(who 2>/dev/null | grep '(' | grep -v '(:' || true)
if [ -n "$logins" ]; then
    echo "Logged-in remote users:"
    printf '%s\n' "$logins" | sed 's/^/  /'
fi
exit "$status"
