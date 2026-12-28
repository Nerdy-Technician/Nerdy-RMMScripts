#!/usr/bin/env bats
#
# Runs every Linux script whose header says "MODIFIES: No" and checks that it keeps the
# exit-code contract from NAMING-CONVENTION.md. Scripts that change the system are only
# syntax-checked. Run as root in CI (sudo bats tests/linux) so checks see the real system.

ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
# Each script runs within the TIMEOUT its header declares; SCRIPT_TIMEOUT is only a fallback.
SCRIPT_TIMEOUT="${SCRIPT_TIMEOUT:-180}"

# Slow or network-heavy scripts that are syntax-checked but not executed in CI.
SKIP_RUN=(
    "Monitor - Internet Speed.sh"
    "Network - Port Scan.sh"
    "Network - Traceroute Default GW.sh"
)

header_value() {
    sed -n "1,40s/^#[[:space:]]*$2:[[:space:]]*//p" "$1" | head -n 1
}

syntax_ok() {
    run bash -n "$1"
    [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}

runs_cleanly() {
    local script="$1" name category first limit
    name="$(basename "$script")"
    for s in "${SKIP_RUN[@]}"; do
        [ "$s" = "$name" ] && skip "slow or network-heavy; syntax-checked only"
    done

    limit="$(header_value "$script" TIMEOUT)"
    [[ "$limit" =~ ^[0-9]+$ ]] || limit="$SCRIPT_TIMEOUT"

    run timeout "$limit" bash "$script"
    echo "exit=$status"
    echo "$output" | head -n 20

    [ "$status" -ne 124 ] || { echo "exceeded its declared TIMEOUT of ${limit}s"; return 1; }
    [ "$status" -le 2 ] || { echo "exit code must be 0, 1 or 2"; return 1; }
    [ -n "$output" ] || { echo "script printed nothing"; return 1; }

    category="${name%% - *}"
    if [ "$category" != "Collect" ]; then
        first="$(printf '%s\n' "$output" | sed -n '1p')"
        [[ "$first" =~ ^(OK|WARNING|ALERT|ERROR|SKIP|INFO): ]] \
            || { echo "first line must start with OK:/WARNING:/ALERT:/ERROR:/SKIP:"; return 1; }
    fi
}

while IFS= read -r -d '' script; do
    rel="${script#"$ROOT"/}"
    bats_test_function --description "syntax: $rel" -- syntax_ok "$script"
    if [ "$(header_value "$script" MODIFIES)" = "No" ]; then
        bats_test_function --description "runs: $rel" -- runs_cleanly "$script"
    fi
done < <(find "$ROOT/Linux" -type f -name '*.sh' -print0 | sort -z)
