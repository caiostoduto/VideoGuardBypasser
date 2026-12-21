# ── Colors & terminal lifecycle ───────────────────────────────────────────────
if [ -t 1 ] || [ -n "${FORCE_COLOR:-}" ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'
    BLUE=$'\033[34m'; MAGENTA=$'\033[35m'; CYAN=$'\033[36m'
else
    BOLD=""; DIM=""; RESET=""; RED=""; GREEN=""; YELLOW=""; BLUE=""; MAGENTA=""; CYAN=""
fi

LOG="$(mktemp -t vencord-install.XXXXXX)"
cleanup() { printf '\033[?25h'; rm -f "$LOG"; }
trap cleanup EXIT
trap 'echo; printf "  %s✖%s %s\n" "$RED" "$RESET" "$(L "Installation cancelled by user." "Instalação cancelada pelo usuário.")"; exit 130' INT TERM

# ── Output helpers ────────────────────────────────────────────────────────────
info()      { printf "  %s●%s %s\n" "$BLUE" "$RESET" "$(L "$1" "$2")"; }
ok()        { printf "  %s✔%s %s\n" "$GREEN" "$RESET" "$(L "$1" "$2")"; }
warn()      { printf "  %s!%s %s\n" "$YELLOW" "$RESET" "$(L "$1" "$2")"; }
fail()      { printf "  %s✖%s %s\n" "$RED" "$RESET" "$(L "$1" "$2")" >&2; }
hint()      { printf "    %s→%s %s\n" "$DIM" "$RESET" "$(L "$1" "$2")" >&2; }
cancelled() { printf "  %s!%s %s\n" "$RED" "$RESET" "$(L "$1" "$2")"; }

# die "en" "pt" ["hint_en" "hint_pt"]
die() {
    fail "$1" "$2"
    if [ $# -ge 4 ] && [ -n "$3" ]; then
        hint "$3" "$4"
    fi
    printf "    %s%s %s%s\n\n" "$DIM" "$(L "Need help?" "Precisa de ajuda?")" "$ISSUES_URL" "$RESET" >&2
    exit 1
}

section() { # step en pt [dim suffix]
    local step="$1" en="$2" pt="$3" suffix="${4:-}"
    printf "\n%s%s[%s]%s %s%s%s" "$BOLD" "$MAGENTA" "$step" "$RESET" "$BOLD" "$(L "$en" "$pt")" "$RESET"
    [ -n "$suffix" ] && printf "  %s%s%s" "$DIM" "$suffix" "$RESET"
    echo
}

banner() {
    local subtitle tag_str heading
    subtitle="$(L "Automatic installer" "Instalador automático")  ·  $(L "by" "por") $AUTHOR"
    tag_str=""
    case "$RELEASE_TAG" in
        ""|__*) ;;
        *) tag_str="  ${DIM}($RELEASE_TAG)${RESET}" ;;
    esac
    heading="${BOLD}${CYAN}Vencord  ×  VideoGuardBypasser${RESET}${tag_str}"

    echo
    printf "         %s✦%s\n" "$BOLD$CYAN" "$RESET"
    printf "       %s·   ·%s   %s✧%s    %s\n" "$DIM" "$RESET" "$MAGENTA" "$RESET" "$heading"
    printf "      %s✦%s  %s·%s  %s✦%s       %s%s%s\n" "$BOLD$MAGENTA" "$RESET" "$DIM" "$RESET" "$BOLD$CYAN" "$RESET" "$DIM" "$subtitle" "$RESET"
    printf "         %s·   ·%s      %s%s%s\n" "$DIM" "$RESET" "$BLUE" "$REPO_URL" "$RESET"
    printf "       %s✧%s   %s˚%s\n\n" "$YELLOW" "$RESET" "$DIM" "$RESET"
}

show_help() {
    banner
    printf "%s%s%s\n" "$BOLD" "$(L "Usage:" "Uso:")" "$RESET"
    printf "  ./install.sh [--lang en|pt] [--vencord-dir PATH] [--help]\n\n"
    printf "%s%s%s\n" "$BOLD" "$(L "Options:" "Opções:")" "$RESET"
    printf "  %s--lang en|pt%s           %s\n" "$CYAN" "$RESET" "$(L "Force installer language (auto-detected by default)" "Força o idioma do instalador (detectado automaticamente)")"
    printf "  %s--vencord-dir PATH%s     %s\n" "$CYAN" "$RESET" "$(L "Directory where Vencord is cloned/updated (default: ~/Vencord)" "Diretório onde o Vencord será clonado/atualizado (padrão: ~/Vencord)")"
    printf "  %s-h, --help%s             %s\n\n" "$CYAN" "$RESET" "$(L "Show this help message and exit" "Exibe esta mensagem de ajuda e sai")"
    printf "%s%s%s\n" "$BOLD" "$(L "Examples:" "Exemplos:")" "$RESET"
    printf "  curl -fsSL %s/releases/latest/download/install.sh | bash\n" "$REPO_URL"
    printf "  curl -fsSL %s/releases/latest/download/install.sh | bash -s -- --lang pt --vencord-dir ~/Vencord\n\n" "$REPO_URL"
}

# read_key → reads a single keypress from the terminal (no Enter needed)
# Sets KEY to the character ("" for Enter). Returns 1 if no terminal is available.
read_key() {
    KEY=""
    { IFS= read -r -s -n 1 KEY </dev/tty; } 2>/dev/null || return 1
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
    local def="${3:-Y}" prompt_hint
    if [ "$def" = "Y" ]; then prompt_hint="$(L 'Y/n' 'S/n')"; else prompt_hint="$(L 'y/N' 's/N')"; fi
    printf "  %s?%s %s %s[%s]%s " "$YELLOW" "$RESET" "$(L "$1" "$2")" "$DIM" "$prompt_hint" "$RESET" >&2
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
    local msg done_msg frames i=0 pid rc line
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
        printf "\r\033[K  %s✖%s %s %s(exit %d)%s\n" "$RED" "$RESET" "$msg" "$DIM" "$rc" "$RESET" >&2
        if [ -s "$LOG" ]; then
            printf "    %s┌─ %s%s\n" "$DIM" "$(L "Command output (last lines):" "Saída do comando (últimas linhas):")" "$RESET" >&2
            while IFS= read -r line; do
                printf "    %s│%s %s\n" "$DIM" "$RESET" "$line" >&2
            done < <(tail -n 30 "$LOG")
            printf "    %s└─%s\n" "$DIM" "$RESET" >&2
        fi
    fi
    return $rc
}
