#!/usr/bin/env bash
#
# SYNOPSIS:    Collect - CPU Info
# DESCRIPTION: Prints the CPU model, socket/core/thread counts and architecture on one line.
# MODIFIES:    No
# TIMEOUT:     15
# EXIT CODES:  0 Collected | 1 Could not collect
#
set -uo pipefail

if [ ! -r /proc/cpuinfo ]; then
    echo "ERROR: /proc/cpuinfo is not readable"
    exit 1
fi

model=$(awk -F: '/^(model name|Hardware|Processor)[[:space:]]*:/ {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2; exit}' /proc/cpuinfo)
threads=$(nproc --all 2>/dev/null || grep -c '^processor' /proc/cpuinfo)
sockets=""
cores=""
if command -v lscpu >/dev/null 2>&1; then
    [ -z "$model" ] && model=$(LC_ALL=C lscpu | awk -F: '/^Model name/ {gsub(/^[ \t]+/, "", $2); print $2; exit}')
    sockets=$(LC_ALL=C lscpu | awk -F: '/^Socket\(s\)/ {gsub(/[ \t]/, "", $2); print $2; exit}')
    per_socket=$(LC_ALL=C lscpu | awk -F: '/^Core\(s\) per socket/ {gsub(/[ \t]/, "", $2); print $2; exit}')
    if [[ "$sockets" =~ ^[0-9]+$ ]] && [[ "$per_socket" =~ ^[0-9]+$ ]]; then
        cores=$(( sockets * per_socket ))
    fi
fi

summary="${model:-Unknown CPU}"
[ -n "$sockets" ] && summary+=" | ${sockets} socket(s)"
[ -n "$cores" ] && summary+=" | ${cores} core(s)"
summary+=" | ${threads} thread(s) | $(uname -m)"
echo "$summary"
exit 0
