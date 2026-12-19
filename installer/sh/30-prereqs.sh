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
    [ -z "$expected" ] || [ "$expected" = "__PLUGIN_SHA256__" ] && return 0
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "$file" | awk '{print $1}')"
    elif command -v shasum >/dev/null 2>&1; then
        actual="$(shasum -a 256 "$file" | awk '{print $1}')"
    elif command -v openssl >/dev/null 2>&1; then
        actual="$(openssl dgst -sha256 "$file" | awk '{print $NF}')"
    else
        return 0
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
    local cmd="$1"
    command -v "$cmd" >/dev/null 2>&1 \
        || die "$cmd is required but not installed. Install it and run this script again." \
               "$cmd é necessário, mas não está instalado. Instale-o e execute este script novamente."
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
    die "Neither curl nor wget is installed. Install one and run this script again." \
        "curl e wget não estão instalados. Instale um deles e execute este script novamente."
}
