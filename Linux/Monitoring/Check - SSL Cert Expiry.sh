#!/usr/bin/env bash
#
# SYNOPSIS:    Check - SSL Cert Expiry
# DESCRIPTION: Scans local certificate files (skipping CA roots) and alerts on certificates that are expired or expire soon.
# MODIFIES:    No
# TIMEOUT:     120
# ENV:         CERT_PATHS=/etc/ssl/certs,/etc/letsencrypt/live,/etc/pki/tls/certs,/etc/nginx,/etc/apache2,/etc/httpd   Folders to scan (comma separated)
# ENV:         WARN_DAYS=30   Warn when a certificate expires within this many days
# ENV:         ALERT_DAYS=7   Alert when a certificate expires within this many days (expired always alerts)
# ENV:         INCLUDE_CA=0   Set to 1 to also check CA certificates (e.g. the system trust store)
# EXIT CODES:  0 OK | 1 Alert | 2 Warning
# REQUIRES:    openssl
#
set -uo pipefail

CERT_PATHS="${CERT_PATHS:-/etc/ssl/certs,/etc/letsencrypt/live,/etc/pki/tls/certs,/etc/nginx,/etc/apache2,/etc/httpd}"
WARN_DAYS="${WARN_DAYS:-30}"
ALERT_DAYS="${ALERT_DAYS:-7}"
INCLUDE_CA="${INCLUDE_CA:-0}"

if ! command -v openssl >/dev/null 2>&1; then
    echo "SKIP: openssl is not installed"
    exit 0
fi

read -r -a dirs <<< "${CERT_PATHS//,/ }"
now=$(date +%s)
status=0
checked=0
details=""
declare -A seen=()

for dir in "${dirs[@]}"; do
    [ -d "$dir" ] || continue
    while IFS= read -r -d '' cert; do
        # The same file is often reachable through several symlinks.
        real=$(readlink -f "$cert" 2>/dev/null) || continue
        [ -n "${seen[$real]:-}" ] && continue
        seen[$real]=1

        text=$(openssl x509 -noout -subject -enddate -text -in "$real" 2>/dev/null) || continue
        if [ "$INCLUDE_CA" != "1" ] && echo "$text" | grep -q 'CA:TRUE'; then
            continue
        fi
        end=$(echo "$text" | awk -F= '/^notAfter=/ {print $2; exit}')
        end_epoch=$(date -d "$end" +%s 2>/dev/null) || continue
        subject=$(echo "$text" | sed -n 's/^subject= *//p' | head -n 1)
        checked=$((checked + 1))

        days_left=$(( (end_epoch - now) / 86400 ))
        if [ "$end_epoch" -lt "$now" ]; then
            level="ALERT"; status=1
            when="expired $(( -days_left ))d ago"
        elif [ "$days_left" -lt "$ALERT_DAYS" ]; then
            level="ALERT"; status=1
            when="expires in ${days_left}d"
        elif [ "$days_left" -lt "$WARN_DAYS" ]; then
            level="WARNING"; [ "$status" -eq 0 ] && status=2
            when="expires in ${days_left}d"
        else
            continue
        fi
        details+=$(printf '%-8s %-18s %s  [%s]' "$level" "$when" "$cert" "$subject")$'\n'
    done < <(find -L "$dir" -maxdepth 4 -type f \( -name '*.pem' -o -name '*.crt' -o -name '*.cer' \) \
                 ! -name '*key*' -print0 2>/dev/null)
done

case "$status" in
    1) echo "ALERT: certificate(s) expired or expiring within ${ALERT_DAYS} days ($checked checked)" ;;
    2) echo "WARNING: certificate(s) expiring within ${WARN_DAYS} days ($checked checked)" ;;
    *) echo "OK: $checked certificate(s) checked, none expire within ${WARN_DAYS} days" ;;
esac
printf '%s' "$details"
exit "$status"
