#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Open Ports Diff
# DESCRIPTION: Compares listening TCP ports against a stored baseline and warns on newly opened ports (creates the baseline on first run).
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         KNOWN_PORTS_FILE=/var/log/known_ports.txt   Baseline file of known listening ports
# ENV:         PORTS_BASELINE_UPDATE=1   Accept new ports into the baseline after reporting them (1/0)
# ENV:         PORTS_IGNORE=   Space or comma separated ports never reported (e.g. ephemeral app ports)
# EXIT CODES:  0 OK (no new ports, or baseline created) | 1 Error | 2 Warning (new listening ports)
#
set -uo pipefail

KNOWN_PORTS_FILE="${KNOWN_PORTS_FILE:-/var/log/known_ports.txt}"
PORTS_BASELINE_UPDATE="${PORTS_BASELINE_UPDATE:-1}"
PORTS_IGNORE="${PORTS_IGNORE:-}"
ignore=" ${PORTS_IGNORE//,/ } "

if ! command -v ss >/dev/null 2>&1; then
    echo "ERROR: ss (iproute2) is not installed"
    exit 1
fi

if ! sockets=$(ss -Htln 2>&1); then
    echo "ERROR: could not list listening sockets: $sockets"
    exit 1
fi
current=$(printf '%s\n' "$sockets" | awk 'NF {print $4}' | grep -oE '[0-9]+$' | sort -n -u |
    while read -r p; do [[ "$ignore" == *" $p "* ]] || echo "$p"; done)

# Describe a port with the owning process when known.
describe() {
    local proc
    proc=$(ss -Htlnp "sport = :$1" 2>/dev/null | grep -oE 'users:\(\("[^"]+"' | head -n 1 | cut -d'"' -f2)
    printf '%s/tcp%s' "$1" "${proc:+ ($proc)}"
}

if [ ! -f "$KNOWN_PORTS_FILE" ]; then
    if ! printf '%s\n' "$current" > "$KNOWN_PORTS_FILE"; then
        echo "ERROR: could not create baseline $KNOWN_PORTS_FILE"
        exit 1
    fi
    echo "OK: baseline created in $KNOWN_PORTS_FILE with $(printf '%s\n' "$current" | grep -c . || true) port(s)"
    printf '%s\n' "$current" | paste -sd' ' -
    exit 0
fi

known=$(grep -E '^[0-9]+$' "$KNOWN_PORTS_FILE" | sort -n -u)
new=$(comm -13 <(printf '%s\n' "$known" | sort) <(printf '%s\n' "$current" | sort) | sort -n)
closed=$(comm -23 <(printf '%s\n' "$known" | sort) <(printf '%s\n' "$current" | sort) | sort -n)

if [ -n "$new" ]; then
    echo "WARNING: $(printf '%s\n' "$new" | grep -c .) new listening port(s) since the baseline"
    while read -r p; do [ -n "$p" ] && echo "NEW     $(describe "$p")"; done <<< "$new"
    status=2
    if [ "$PORTS_BASELINE_UPDATE" = "1" ]; then
        printf '%s\n' "$known" "$new" | grep . | sort -n -u > "$KNOWN_PORTS_FILE" &&
            echo "baseline updated: new ports accepted"
    fi
else
    echo "OK: no new listening ports since the baseline"
    status=0
fi
# shellcheck disable=SC2086 # closed is a newline separated list of port numbers
[ -n "$closed" ] && printf 'closed  %s/tcp (in baseline, not listening now)\n' $closed
exit "$status"
