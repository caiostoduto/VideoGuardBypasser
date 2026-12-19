# ── Colors & terminal lifecycle ───────────────────────────────────────────────
if [ -t 1 ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'
    BLUE=$'\033[34m'; MAGENTA=$'\033[35m'; CYAN=$'\033[36m'
else
    BOLD=""; DIM=""; RESET=""; RED=""; GREEN=""; YELLOW=""; BLUE=""; MAGENTA=""; CYAN=""
fi

LOG="$(mktemp -t vencord-install.XXXXXX)"
cleanup() { printf '\033[?25h'; rm -f "$LOG"; }
trap cleanup EXIT
trap 'echo; printf "  %s✖%s %s\n" "$RED" "$RESET" "$(L "Cancelled." "Cancelado.")"; exit 130' INT TERM

# ── Output helpers ────────────────────────────────────────────────────────────
info()      { printf "  %s●%s %s\n" "$BLUE" "$RESET" "$(L "$1" "$2")"; }
ok()        { printf "  %s✔%s %s\n" "$GREEN" "$RESET" "$(L "$1" "$2")"; }
warn()      { printf "  %s!%s %s\n" "$YELLOW" "$RESET" "$(L "$1" "$2")"; }
fail()      { printf "  %s✖%s %s\n" "$RED" "$RESET" "$(L "$1" "$2")" >&2; }
cancelled() { printf "  %s!%s %s\n" "$RED" "$RESET" "$(L "$1" "$2")"; }
die()       { fail "$1" "$2"; exit 1; }
section() { # en pt [dim suffix]
    printf "\n%s%s▸ %s%s" "$BOLD" "$MAGENTA" "$(L "$1" "$2")" "$RESET"
    [ -n "$3" ] && printf "  %s%s%s" "$DIM" "$3" "$RESET"
    echo
}

banner() {
    printf "\n%s%s" "$BOLD" "$CYAN"
    echo "  ╭──────────────────────────────────────────────╮"
    echo "  │                                              │"
    echo "  │      Vencord  ×  VideoGuardBypasser          │"
    local title title_bytes title_chars title_width
    title="$(L "Automatic installer" "Instalador automático")"
    if [ -n "$RELEASE_TAG" ] && [ "$RELEASE_TAG" != "__RELEASE_TAG__" ]; then
        title="$title ($RELEASE_TAG)"
    fi
    title_bytes="$(printf '%s' "$title" | wc -c | tr -d ' ')"
    title_chars="$(printf '%s' "$title" | wc -m | tr -d ' ')"
    title_width=$((39 + title_bytes - title_chars))
    printf "  │      %-*s │\n" "$title_width" "$title"
    echo "  │                                              │"
    echo "  ╰──────────────────────────────────────────────╯"
    printf "%s\n" "$RESET"
}

# read_key → reads a single keypress from the terminal (no Enter needed)
# Sets KEY to the character ("" for Enter). Returns 1 if no terminal is available.
read_key() {
    KEY=""
    IFS= read -r -s -n 1 KEY </dev/tty 2>/dev/null || return 1
    return 0
}

# Replaces the prompt line with the next output (tty) or echoes the answer (non-tty)
_answered() { # yes|no
    if [ -t 2 ]; then printf '\r\033[K' >&2
    elif [ "$1" = "yes" ]; then printf '%s\n' "$(L yes sim)" >&2
    else printf '%s\n' "$(L no não)" >&2; fi
}

# ask_yn "en" "pt" [Y|N]  → returns 0 for yes, 1 for no (single keypress; Enter = default)
ask_yn() {
    local def="${3:-Y}" hint
    if [ "$def" = "Y" ]; then hint="$(L 'Y/n' 'S/n')"; else hint="$(L 'y/N' 's/N')"; fi
    printf "  %s?%s %s %s[%s]%s " "$YELLOW" "$RESET" "$(L "$1" "$2")" "$DIM" "$hint" "$RESET" >&2
    while true; do
        if ! read_key; then echo >&2; [ "$def" = "Y" ]; return; fi
        case "$KEY" in
            "")      if [ "$def" = "Y" ]; then _answered yes; return 0; else _answered no; return 1; fi ;;
            [YySs])  _answered yes; return 0 ;;
            [Nn])    _answered no; return 1 ;;
        esac
    done
}

# spin_run "en" "pt" command args...  → runs hidden, with spinner
#   SPIN_CLEAR=1           erase the line on success (caller prints its own result)
#   SPIN_DONE_EN/PT="..."  message shown on the ✔ line instead of the progress text
spin_run() {
    local msg done_msg frames i=0 pid rc
    msg="$(L "$1" "$2")"; shift 2
    done_msg="$msg"; [ -n "$SPIN_DONE_EN" ] && done_msg="$(L "$SPIN_DONE_EN" "$SPIN_DONE_PT")"
    frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
    : > "$LOG"
    "$@" >>"$LOG" 2>&1 </dev/null &
    pid=$!
    if [ -t 1 ]; then
        printf '\033[?25l'
        while kill -0 "$pid" 2>/dev/null; do
            printf "\r  %s%s%s %s" "$CYAN" "${frames[i % 10]}" "$RESET" "$msg"
            i=$((i + 1))
            sleep 0.1
        done
        printf '\033[?25h'
    fi
    wait "$pid"; rc=$?
    if [ $rc -eq 0 ]; then
        if [ -n "$SPIN_CLEAR" ]; then
            if [ -t 1 ]; then printf "\r\033[K"; fi
        else
            printf "\r\033[K  %s✔%s %s\n" "$GREEN" "$RESET" "$done_msg"
        fi
    else
        printf "\r\033[K  %s✖%s %s\n" "$RED" "$RESET" "$msg"
        printf "\n%s" "$DIM"; tail -n 25 "$LOG"; printf "%s\n" "$RESET"
    fi
    return $rc
}
