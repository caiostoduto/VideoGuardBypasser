# ── Prerequisites & download helpers ──────────────────────────────────────────
tool_version() {
    case "$1" in
        git)  git --version 2>/dev/null | awk '{print $3}' ;;
        curl) curl --version 2>/dev/null | awk 'NR==1{print $2}' ;;
        wget) wget --version 2>/dev/null | awk 'NR==1{print $3}' ;;
    esac
}

fetch_stdout() { # <url>
    if command -v curl >/dev/null 2>&1; then curl -fsSL "$1"; else wget -qO- "$1"; fi
}

fetch_to() { # <url> <file>
    if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"; else wget -qO "$2" "$1"; fi
}

# verify_sha256 <file> <expected-hex>  → verifies SHA-256 when expected is set
verify_sha256() {
    local file="$1" expected="$2" actual=""
    case "$expected" in ""|__*) return 0 ;; esac
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$file" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        actual="$(shasum -a 256 "$file" | awk '{print $1}')"
    elif command -v openssl >/dev/null 2>&1; then
        actual="$(openssl dgst -sha256 "$file" | awk '{print $NF}')"
    else
        printf 'Cannot verify SHA-256 for %s: none of sha256sum, shasum, or openssl was found\n' "$file"
        return 1
    fi
    actual="$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]')"
    expected="$(printf '%s' "$expected" | tr '[:upper:]' '[:lower:]')"
    if [ "$actual" != "$expected" ]; then
        printf 'SHA-256 mismatch for %s\n  expected: %s\n  got:      %s\n' "$file" "$expected" "$actual"
        return 1
    fi
    return 0
}

# ensure_cmd <command>  → appends "name version" to TOOLS_LINE (printed once)
TOOLS_LINE=""
ensure_cmd() {
    local cmd="$1" install_url=""
    if ! command -v "$cmd" >/dev/null 2>&1; then
        if [ "$cmd" = "git" ]; then
            case "$(uname -s)" in
                Darwin) install_url="https://git-scm.com/install/mac" ;;
                Linux)  install_url="https://git-scm.com/install/linux" ;;
                *)      install_url="https://git-scm.com/install" ;;
            esac
            die "git is required but was not found in PATH." \
                "git é necessário, mas não foi encontrado no PATH." \
                "Install git (${BLUE}${install_url}${RESET}) and run this installer again." \
                "Instale o git (${BLUE}${install_url}${RESET}) e execute este instalador novamente."
        fi
        die "$cmd is required but was not found in PATH." \
            "$cmd é necessário, mas não foi encontrado no PATH." \
            "Install $cmd using your package manager (e.g. apt, dnf, pacman, or brew) and run this installer again." \
            "Instale o $cmd pelo gerenciador de pacotes do sistema (ex: apt, dnf, pacman ou brew) e execute este instalador novamente."
    fi
    TOOLS_LINE+="${TOOLS_LINE:+ ${DIM}·${RESET} }$cmd $(tool_version "$cmd")"
}

# ensure_downloader  → accepts curl OR wget; errors if neither exists
ensure_downloader() {
    local d
    for d in curl wget; do
        if command -v "$d" >/dev/null 2>&1; then
            TOOLS_LINE+="${TOOLS_LINE:+ ${DIM}·${RESET} }$d $(tool_version "$d")"
            return 0
        fi
    done
    die "Neither curl nor wget was found in PATH." \
        "Nem curl nem wget foram encontrados no PATH." \
        "Install curl or wget using your package manager and run this installer again." \
        "Instale curl ou wget pelo gerenciador de pacotes do sistema e execute este instalador novamente."
}
