#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - Cron Integrity
# DESCRIPTION: Compares all system and user cron jobs against a saved baseline and alerts on any change, showing the diff.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         CRON_BASELINE=/var/lib/rmm-scripts/cron-baseline.txt   Baseline snapshot file (created on first run)
# ENV:         CRON_REFRESH=0   Set to 1 to accept the current cron jobs as the new baseline
# ENV:         CRON_DIFF_LINES=50   Maximum diff lines to print
# EXIT CODES:  0 Unchanged or baseline created | 1 Cron jobs changed | 2 Could not save baseline
#
set -uo pipefail

CRON_BASELINE="${CRON_BASELINE:-/var/lib/rmm-scripts/cron-baseline.txt}"
CRON_REFRESH="${CRON_REFRESH:-0}"
CRON_DIFF_LINES="${CRON_DIFF_LINES:-50}"

dump_file() {
    echo "### $1"
    cat "$1" 2>/dev/null
    echo
}

# Build a stable, sorted snapshot of every place cron reads jobs from.
snapshot() {
    [ -f /etc/crontab ] && dump_file /etc/crontab
    [ -f /etc/anacrontab ] && dump_file /etc/anacrontab
    for dir in /etc/cron.d /var/spool/cron/crontabs /var/spool/cron; do
        [ -d "$dir" ] || continue
        find "$dir" -maxdepth 1 -type f 2>/dev/null | LC_ALL=C sort | while IFS= read -r f; do
            dump_file "$f"
        done
    done
    # Periodic script directories: list names and checksums, not contents.
    for dir in /etc/cron.hourly /etc/cron.daily /etc/cron.weekly /etc/cron.monthly; do
        [ -d "$dir" ] || continue
        echo "### $dir"
        find "$dir" -maxdepth 1 -type f -exec sha256sum {} + 2>/dev/null | LC_ALL=C sort -k2
        echo
    done
}

current=$(snapshot)
current_hash=$(printf '%s\n' "$current" | sha256sum | awk '{print $1}')

save_baseline() {
    if mkdir -p "$(dirname "$CRON_BASELINE")" 2>/dev/null &&
       printf '%s\n' "$current" > "$CRON_BASELINE" 2>/dev/null; then
        chmod 600 "$CRON_BASELINE" 2>/dev/null
        echo "OK: $1 (hash $current_hash)"
        echo "Baseline: $CRON_BASELINE"
        exit 0
    fi
    echo "WARNING: could not write baseline to $CRON_BASELINE"
    exit 2
}

if [ "$CRON_REFRESH" = "1" ]; then
    save_baseline "cron baseline refreshed"
fi
if [ ! -f "$CRON_BASELINE" ]; then
    save_baseline "no baseline found, created one from the current cron jobs"
fi

baseline_hash=$(sha256sum "$CRON_BASELINE" | awk '{print $1}')
if [ "$baseline_hash" = "$current_hash" ]; then
    echo "OK: cron jobs unchanged since baseline (hash $current_hash)"
    exit 0
fi

echo "ALERT: cron jobs differ from the baseline (run with CRON_REFRESH=1 to accept)"
diff -u --label baseline --label current "$CRON_BASELINE" <(printf '%s\n' "$current") | head -n "$CRON_DIFF_LINES"
exit 1
