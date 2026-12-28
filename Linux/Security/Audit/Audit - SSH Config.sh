#!/usr/bin/env bash
#
# SYNOPSIS:    Audit - SSH Config
# DESCRIPTION: Checks the effective sshd configuration (sshd -T, falling back to the config files) for insecure settings.
# MODIFIES:    No
# TIMEOUT:     30
# ENV:         SSH_MAX_AUTH_TRIES=6   Warn when MaxAuthTries is above this
# ENV:         SSH_ALLOW_PASSWORD=0   Do not flag PasswordAuthentication yes (1/0)
# EXIT CODES:  0 OK | 1 Alert (root password login or empty passwords allowed) | 2 Warning (other insecure settings)
# REQUIRES:    OpenSSH server
#
set -uo pipefail

SSH_MAX_AUTH_TRIES="${SSH_MAX_AUTH_TRIES:-6}"
SSH_ALLOW_PASSWORD="${SSH_ALLOW_PASSWORD:-0}"

sshd_bin=$(command -v sshd 2>/dev/null || echo /usr/sbin/sshd)
if [ ! -x "$sshd_bin" ]; then
    echo "SKIP: OpenSSH server (sshd) is not installed"
    exit 0
fi

source="sshd -T"
cfg=$("$sshd_bin" -T 2>/dev/null)
if [ -z "$cfg" ]; then
    # sshd -T needs root and valid host keys; otherwise parse the files (first value wins, Match blocks ignored).
    source="config files"
    cfg=$(cat /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config 2>/dev/null |
        awk '/^[[:space:]]*[Mm]atch[[:space:]]/ {exit} /^[[:space:]]*[A-Za-z]/ {k = tolower($1); if (!(k in seen)) {seen[k] = 1; print k, $2}}')
    if [ -z "$cfg" ]; then
        echo "ERROR: could not read the sshd configuration"
        exit 1
    fi
fi

# value KEY DEFAULT -> effective lowercase value (defaults match current OpenSSH when only files are parsed)
value() {
    local v
    v=$(printf '%s\n' "$cfg" | awk -v k="$1" '$1 == k {print tolower($2); exit}')
    printf '%s' "${v:-$2}"
}

alerts=()
warnings=()

root=$(value permitrootlogin prohibit-password)
pass=$(value passwordauthentication yes)
empty=$(value permitemptypasswords no)
x11=$(value x11forwarding no)
tries=$(value maxauthtries 6)
kbd=$(value kbdinteractiveauthentication yes)
[ "$kbd" = "yes" ] && [ "$(value challengeresponseauthentication "$kbd")" = "no" ] && kbd="no"

[ "$empty" = "yes" ] && alerts+=("PermitEmptyPasswords yes - accounts without a password can log in")
if [ "$root" = "yes" ]; then
    if [ "$pass" = "yes" ]; then
        alerts+=("PermitRootLogin yes with PasswordAuthentication yes - root can log in with a password")
    else
        warnings+=("PermitRootLogin yes (use prohibit-password or no)")
    fi
fi
if [ "$SSH_ALLOW_PASSWORD" != "1" ] && [ "$pass" = "yes" ]; then
    warnings+=("PasswordAuthentication yes (key-only authentication recommended)")
fi
[ "$x11" = "yes" ] && warnings+=("X11Forwarding yes")
[[ "$tries" =~ ^[0-9]+$ ]] && [ "$tries" -gt "$SSH_MAX_AUTH_TRIES" ] && warnings+=("MaxAuthTries $tries (above $SSH_MAX_AUTH_TRIES)")

summary="PermitRootLogin=$root PasswordAuthentication=$pass KbdInteractive=$kbd X11Forwarding=$x11 MaxAuthTries=$tries (from $source)"
if [ "${#alerts[@]}" -gt 0 ]; then
    echo "ALERT: ${#alerts[@]} serious and ${#warnings[@]} other SSH configuration issue(s)"
    status=1
elif [ "${#warnings[@]}" -gt 0 ]; then
    echo "WARNING: ${#warnings[@]} SSH configuration issue(s)"
    status=2
else
    echo "OK: SSH configuration looks secure"
    status=0
fi
[ "${#alerts[@]}" -gt 0 ] && printf 'ALERT    %s\n' "${alerts[@]}"
[ "${#warnings[@]}" -gt 0 ] && printf 'WARNING  %s\n' "${warnings[@]}"
echo "$summary"
exit "$status"
