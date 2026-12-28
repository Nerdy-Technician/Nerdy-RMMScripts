#!/usr/bin/env bash
#
# SYNOPSIS:    Software Management - Third Party Repos List
# DESCRIPTION: Lists enabled package repositories (apt or dnf) and marks those that are not official distribution sources.
# MODIFIES:    No
# TIMEOUT:     60
# ENV:         OFFICIAL_REPO_PATTERN=   Extended regex of URLs/repo IDs treated as official (empty = built-in Debian/Ubuntu/RHEL list)
# EXIT CODES:  0 OK | 1 Error (repositories could not be read)
# REQUIRES:    apt or dnf
#
set -uo pipefail

OFFICIAL_REPO_PATTERN="${OFFICIAL_REPO_PATTERN:-}"

if command -v apt-get >/dev/null 2>&1; then
    manager="apt"
    pattern="${OFFICIAL_REPO_PATTERN:-(deb|security|ftp[.a-z0-9-]*)\.debian\.org|([a-z]{2}\.)?(archive|security|ports)\.ubuntu\.com|esm\.ubuntu\.com|mirrors?\.[^/]*/(debian|ubuntu)}"
    # One line per source: "<uri> <suite> <components>", from both .list and deb822 .sources files.
    repos=$(
        {
            for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list; do
                [ -f "$f" ] || continue
                awk -v f="$f" '/^[[:space:]]*deb(-src)?[[:space:]]/ {
                    sub(/\[[^]]*\][[:space:]]*/, ""); $1 = ""; sub(/^ /, ""); print $0 "  (" f ")"
                }' "$f"
            done
            for f in /etc/apt/sources.list.d/*.sources; do
                [ -f "$f" ] || continue
                awk -v f="$f" '
                    function flush() { if (uris != "" && enabled != "no") { n = split(uris, u, " "); for (i = 1; i <= n; i++) print u[i], suites, comps "  (" f ")" } uris = ""; suites = ""; comps = ""; enabled = "" }
                    /^[[:space:]]*$/ { flush(); next }
                    /^URIs:/ { sub(/^URIs:[[:space:]]*/, ""); uris = $0 }
                    /^Suites:/ { sub(/^Suites:[[:space:]]*/, ""); suites = $0 }
                    /^Components:/ { sub(/^Components:[[:space:]]*/, ""); comps = $0 }
                    /^Enabled:/ { enabled = tolower($2) }
                    END { flush() }' "$f"
            done
        } | sort -u
    )
elif command -v dnf >/dev/null 2>&1; then
    manager="dnf"
    pattern="${OFFICIAL_REPO_PATTERN:-^(baseos|appstream|crb|powertools|extras|rhel-|ubi-|fedora|updates|ol[0-9]|rocky|almalinux|centos)}"
    repos=$(dnf -q repolist --enabled 2>/dev/null | awk 'NR > 1 {id = $1; $1 = ""; sub(/^ /, ""); print id "  " $0}')
    if [ -z "$repos" ]; then
        echo "ERROR: could not read enabled dnf repositories"
        exit 1
    fi
else
    echo "SKIP: neither apt nor dnf is available"
    exit 0
fi

total=0
third=0
lines=""
while read -r line; do
    [ -z "$line" ] && continue
    total=$((total + 1))
    if printf '%s' "$line" | grep -qiE "$pattern"; then
        lines+="official     $line"$'\n'
    else
        third=$((third + 1))
        lines+="THIRD-PARTY  $line"$'\n'
    fi
done <<< "$repos"

echo "OK: $total enabled repositories, $third third-party ($manager)"
printf '%s' "$lines" | sort -r
exit 0
