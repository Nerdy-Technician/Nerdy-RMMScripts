#!/usr/bin/env bash
#
# SYNOPSIS:    Customize - Global Bashrc
# DESCRIPTION: Installs a shared bash prompt, aliases and helper functions for all users and sources it from the global bashrc.
# MODIFIES:    Yes
# TIMEOUT:     30
# ENV:         CUSTOM_FILE=/etc/bash.bashrc.custom   File that holds the customisations (overwritten on each run)
# ENV:         BACKUP_DIR=/etc/bash_backup          Where the global bashrc is backed up before it is changed
# EXIT CODES:  0 Applied or already applied | 1 Failed
#
set -uo pipefail

CUSTOM_FILE="${CUSTOM_FILE:-/etc/bash.bashrc.custom}"
BACKUP_DIR="${BACKUP_DIR:-/etc/bash_backup}"
MARKER="# rmm-managed: global bashrc customisations"

# Debian/Ubuntu read /etc/bash.bashrc; RHEL-family read /etc/bashrc.
if [ -f /etc/bash.bashrc ]; then
    GLOBAL_BASHRC="/etc/bash.bashrc"
elif [ -f /etc/bashrc ]; then
    GLOBAL_BASHRC="/etc/bashrc"
else
    echo "ERROR: no global bashrc found (/etc/bash.bashrc or /etc/bashrc)"
    exit 1
fi

# --- Customisations ---------------------------------------------------------------------
# Only applied to interactive shells. Aliases that need optional tools are only defined
# when the tool is installed, so nothing breaks on minimal servers.
new_content=$(cat <<'EOF'
# Managed by RMM (Customize - Global Bashrc). Local changes are overwritten.
# Interactive shells only.
case $- in *i*) ;; *) return 0 2>/dev/null || exit 0 ;; esac

# Prompt: user@host:dir (git branch)$  - red user name for root
parse_git_branch() {
    git branch 2>/dev/null | sed -n 's/^\* \(.*\)/ (\1)/p'
}
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    PS1='\[\e[0;31m\]\u@\h\[\e[m\]:\[\e[1;34m\]\w\[\e[0;31m\]$(parse_git_branch)\[\e[0;33m\]\$\[\e[m\] '
else
    PS1='\[\e[0;32m\]\u@\h\[\e[m\]:\[\e[1;34m\]\w\[\e[0;31m\]$(parse_git_branch)\[\e[0;33m\]\$\[\e[m\] '
fi

# Bash completion
if ! shopt -oq posix; then
    if [ -f /usr/share/bash-completion/bash_completion ]; then
        . /usr/share/bash-completion/bash_completion
    elif [ -f /etc/bash_completion ]; then
        . /etc/bash_completion
    fi
fi

# History and shell options
HISTCONTROL=ignoreboth
HISTSIZE=10000
HISTFILESIZE=20000
HISTTIMEFORMAT='%F %T  '
shopt -s histappend checkwinsize cdspell
shopt -s dirspell 2>/dev/null

# Listing and colour
alias ls='ls --color=auto'
alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'
alias grep='grep --color=auto'

# Files and disk usage
alias mkdir='mkdir -p'
alias cpv='cp -v'
alias mvv='mv -v'
alias df='df -h'
alias du='du -h'
alias dus='du -sh -- * 2>/dev/null | sort -h'

# Navigation
alias ..='cd ..'
alias ...='cd ../..'

# System and network
alias meminfo='free -m -l -t'
alias ports='ss -tulanp'
alias myip='curl -fsS https://ipecho.net/plain; echo'
command -v htop >/dev/null 2>&1 && alias top='htop'
if command -v nala >/dev/null 2>&1; then
    alias update='sudo nala upgrade -y && sudo nala autoremove -y'
elif command -v apt-get >/dev/null 2>&1; then
    alias update='sudo apt-get update && sudo apt-get upgrade -y && sudo apt-get autoremove -y'
elif command -v dnf >/dev/null 2>&1; then
    alias update='sudo dnf upgrade -y'
fi
command -v resolvectl >/dev/null 2>&1 && alias flushdns='sudo resolvectl flush-caches'

# Git
if command -v git >/dev/null 2>&1; then
    alias gst='git status'
    alias gcm='git commit -m'
    alias gp='git push'
    alias gco='git checkout'
    alias glog='git log --oneline --graph --decorate'
fi

# Docker
if command -v docker >/dev/null 2>&1; then
    alias dps='docker ps'
    alias di='docker images'
fi

# Python
command -v python3 >/dev/null 2>&1 && alias py='python3'

# Helpers
alias aliaslist='alias -p'
alias reload='source ~/.bashrc'

# Show the last N commands (default 20)
hist() {
    history | tail -n "${1:-20}"
}

# Extract most archive types
extract() {
    if [ ! -f "$1" ]; then
        echo "'$1' is not a valid file"
        return 1
    fi
    case "$1" in
        *.tar.bz2|*.tbz2) tar xjf "$1" ;;
        *.tar.gz|*.tgz)   tar xzf "$1" ;;
        *.tar.xz)         tar xJf "$1" ;;
        *.tar)            tar xf "$1" ;;
        *.bz2)            bunzip2 "$1" ;;
        *.gz)             gunzip "$1" ;;
        *.xz)             unxz "$1" ;;
        *.zip)            unzip "$1" ;;
        *.rar)            unrar x "$1" ;;
        *.7z)             7z x "$1" ;;
        *.Z)              uncompress "$1" ;;
        *)                echo "'$1' cannot be extracted by extract()"; return 1 ;;
    esac
}

# Personal scripts
[ -d "$HOME/bin" ] && case ":$PATH:" in *":$HOME/bin:"*) ;; *) PATH="$PATH:$HOME/bin" ;; esac
EOF
)

changes=()

# 1. Write the customisation file when it differs.
if [ ! -f "$CUSTOM_FILE" ] || [ "$(cat "$CUSTOM_FILE")" != "$new_content" ]; then
    tmp=$(mktemp "${CUSTOM_FILE}.XXXXXX") || { echo "ERROR: cannot create a file next to $CUSTOM_FILE"; exit 1; }
    printf '%s\n' "$new_content" > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$CUSTOM_FILE" || {
        rm -f "$tmp"
        echo "ERROR: failed to write $CUSTOM_FILE"
        exit 1
    }
    changes+=("wrote $CUSTOM_FILE")
fi

# 2. Source it from the global bashrc (once, identified by the marker line).
source_line="[ -r \"$CUSTOM_FILE\" ] && . \"$CUSTOM_FILE\" $MARKER"
if ! grep -qxF -- "$source_line" "$GLOBAL_BASHRC"; then
    mkdir -p "$BACKUP_DIR" || { echo "ERROR: cannot create $BACKUP_DIR"; exit 1; }
    backup="$BACKUP_DIR/$(basename "$GLOBAL_BASHRC")_$(date +%Y%m%d_%H%M%S)"
    cp -p "$GLOBAL_BASHRC" "$backup" || { echo "ERROR: failed to back up $GLOBAL_BASHRC"; exit 1; }
    # Drop an older managed line (e.g. different CUSTOM_FILE), then append the current one.
    grep -vF -- "$MARKER" "$backup" > "$GLOBAL_BASHRC.rmmtmp" || true
    printf '\n%s\n' "$source_line" >> "$GLOBAL_BASHRC.rmmtmp"
    if ! cat "$GLOBAL_BASHRC.rmmtmp" > "$GLOBAL_BASHRC"; then
        rm -f "$GLOBAL_BASHRC.rmmtmp"
        echo "ERROR: failed to update $GLOBAL_BASHRC (backup: $backup)"
        exit 1
    fi
    rm -f "$GLOBAL_BASHRC.rmmtmp"
    changes+=("added source line to $GLOBAL_BASHRC (backup: $backup)")
fi

# 3. Make sure the result parses.
if ! bash -n "$CUSTOM_FILE" || ! bash -n "$GLOBAL_BASHRC"; then
    echo "ERROR: syntax check failed for $CUSTOM_FILE or $GLOBAL_BASHRC"
    exit 1
fi

if [ "${#changes[@]}" -eq 0 ]; then
    echo "OK: global bash customisations already applied"
else
    echo "OK: global bash customisations applied"
    printf '  %s\n' "${changes[@]}"
fi
echo "Users see the changes in new shells (or after 'source $GLOBAL_BASHRC')."
exit 0
