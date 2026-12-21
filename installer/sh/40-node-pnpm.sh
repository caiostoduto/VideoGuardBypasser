# ── Node.js & pnpm ────────────────────────────────────────────────────────────
INSTALLER_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/vencord-installer"
PNPM_HOME="$INSTALLER_DIR/pnpm"

node_version() { node -v 2>/dev/null | sed 's/^v//'; }

# pnpm version, read OUTSIDE the project so pnpm doesn't warn about packageManager mismatches
pnpm_version() {
    command -v pnpm >/dev/null 2>&1 || return 0
    ( cd "${TMPDIR:-/tmp}" 2>/dev/null && npm_config_manage_package_manager_versions=false pnpm -v 2>/dev/null | tail -n 1 )
}

# ver_cmp A B → prints -1 (A<B), 0 (A=B) or 1 (A>B); ignores pre-release suffixes
ver_cmp() {
    awk -v a="$1" -v b="$2" 'BEGIN {
        sub(/[-+].*/, "", a); sub(/[-+].*/, "", b)
        split(a, av, /[.]/); split(b, bv, /[.]/)
        for (i = 1; i <= 3; i++) {
            x = av[i] + 0; y = bv[i] + 0
            if (x < y) { print -1; exit }
            if (x > y) { print 1; exit }
        }
        print 0
    }'
}

node_platform() {
    local os arch
    case "$(uname -s)" in Darwin) os=darwin ;; Linux) os=linux ;; *) return 1 ;; esac
    case "$(uname -m)" in
        x86_64|amd64) arch=x64 ;;
        aarch64|arm64) arch=arm64 ;;
        armv7l) [ "$os" = linux ] || return 1; arch=armv7l ;;
        *) return 1 ;;
    esac
    printf '%s-%s' "$os" "$arch"
}

use_local_node() {
    local platform node_home version best_home="" best_version=""
    platform="$(node_platform 2>/dev/null)" || return 0
    for node_home in "$INSTALLER_DIR"/node-v*-"$platform"; do
        [ -x "$node_home/bin/node" ] || continue
        version="$("$node_home/bin/node" -v 2>/dev/null | sed 's/^v//')"
        if [ -n "$version" ] && [ "$(ver_cmp "$version" "$REQ_NODE")" -ge 0 ] && \
           { [ -z "$best_version" ] || [ "$(ver_cmp "$version" "$best_version")" -gt 0 ]; }; then
            best_home="$node_home"
            best_version="$version"
        fi
    done
    if [ -n "$best_home" ]; then
        export PATH="$best_home/bin:$PATH"
        hash -r
    fi
}

use_local_pnpm() {
    local local_ver
    [ -x "$PNPM_HOME/node_modules/.bin/pnpm" ] || return 0
    local_ver="$(cd "${TMPDIR:-/tmp}" 2>/dev/null && npm_config_manage_package_manager_versions=false "$PNPM_HOME/node_modules/.bin/pnpm" -v 2>/dev/null | tail -n 1)"
    if [ -n "$local_ver" ] && { [ -z "$REQ_PNPM" ] || [ "$(ver_cmp "$local_ver" "$REQ_PNPM")" -ge 0 ]; }; then
        export PATH="$PNPM_HOME/node_modules/.bin:$PATH"
        hash -r
    fi
}

latest_lts_node() { # <minimum version>
    local versions version
    versions="$(fetch_stdout https://nodejs.org/dist/index.json \
        | sed -nE '/"lts":"[^"]+"/s/.*"version":"v([^"]+)".*/\1/p')"
    while IFS= read -r version; do
        [ -n "$version" ] || continue
        if [ "$(ver_cmp "$version" "$1")" -ge 0 ]; then
            printf '%s' "$version"
            return 0
        fi
    done <<< "$versions"
    return 1
}

install_node() {
    local platform archive extracted
    NODE_VERSION="$(latest_lts_node "$REQ_NODE")" \
        || die "Could not find a Node.js LTS release matching version $REQ_NODE+." \
               "Não foi possível encontrar uma versão LTS do Node.js compatível com $REQ_NODE+." \
               "Check your internet connection to nodejs.org, or install Node.js $REQ_NODE+ manually and retry." \
               "Verifique sua conexão com nodejs.org ou instale o Node.js $REQ_NODE+ manualmente e tente novamente."
    if ! ask_yn "Download Node.js LTS $NODE_VERSION (~100 MB installed)?" \
                "Baixar Node.js LTS $NODE_VERSION (~100 MB instalado)?" Y; then
        cancelled "Node.js download cancelled." "Download do Node.js cancelado."
        return 1
    fi
    platform="$(node_platform)" \
        || die "Unsupported OS/architecture ($(uname -s)/$(uname -m)) for automatic Node.js download." \
               "Sistema/arquitetura ($(uname -s)/$(uname -m)) sem suporte para download automático do Node.js." \
               "Install Node.js $REQ_NODE+ manually and run this installer again." \
               "Instale o Node.js $REQ_NODE+ manualmente e execute este instalador novamente."
    archive="$INSTALLER_DIR/node-v$NODE_VERSION-$platform.tar.xz"
    extracted="$INSTALLER_DIR/node-v$NODE_VERSION-$platform"
    mkdir -p "$INSTALLER_DIR" \
        || die "Could not create installer directory: $INSTALLER_DIR" \
               "Não foi possível criar o diretório do instalador: $INSTALLER_DIR"
    SPIN_CLEAR=1 \
    spin_run "Downloading Node.js LTS $NODE_VERSION..." "Baixando Node.js LTS $NODE_VERSION..." \
        fetch_to "https://nodejs.org/dist/v$NODE_VERSION/node-v$NODE_VERSION-$platform.tar.xz" "$archive" \
        || die "Failed to download Node.js LTS $NODE_VERSION from nodejs.org." \
               "Falha ao baixar o Node.js LTS $NODE_VERSION de nodejs.org." \
               "Check your internet connection or install Node.js $REQ_NODE+ manually." \
               "Verifique sua conexão com a internet ou instale o Node.js $REQ_NODE+ manualmente."
    SPIN_CLEAR=1 \
    spin_run "Extracting Node.js..." "Extraindo Node.js..." tar -xJf "$archive" -C "$INSTALLER_DIR" \
        || die "Failed to extract the Node.js archive ($archive)." \
               "Falha ao extrair o arquivo do Node.js ($archive)." \
               "Make sure 'tar' and 'xz' are installed and that you have enough free disk space." \
               "Verifique se 'tar' e 'xz' estão instalados e se há espaço livre em disco."
    rm -f "$archive"
    NODE_HOME="$extracted"
    export PATH="$NODE_HOME/bin:$PATH"
    hash -r
    CHOSEN="local download"
}

install_pnpm() {
    local spec="pnpm@${1:-latest}"
    if ! ask_yn "Download $spec with npm (about 10 MB installed)?" \
                "Baixar $spec com npm (cerca de 10 MB instalado)?" Y; then
        cancelled "pnpm download cancelled." "Download do pnpm cancelado."
        return 1
    fi
    mkdir -p "$INSTALLER_DIR" \
        || die "Could not create installer directory: $INSTALLER_DIR" \
               "Não foi possível criar o diretório do instalador: $INSTALLER_DIR"
    SPIN_CLEAR=1 spin_run "Installing $spec locally..." "Instalando $spec localmente..." \
        npm install --prefix "$PNPM_HOME" "$spec" \
        || die "Failed to install $spec via npm." \
               "Falha ao instalar $spec via npm." \
               "Check your internet connection to registry.npmjs.org and try again." \
               "Verifique sua conexão com registry.npmjs.org e tente novamente."
    export PATH="$PNPM_HOME/node_modules/.bin:$PATH"
    hash -r
    CHOSEN="local npm install"
}

# report_pnpm [install description]  → version and newer-than-required warning
report_pnpm() {
    local v en="" pt="" newer=0 ne="" np=""
    v="$(pnpm_version)"
    if [ -n "$1" ]; then
        en="installed via $1"; pt="instalado via $1"
    fi
    if [ -n "$REQ_PNPM" ] && [ "$(ver_cmp "$v" "$REQ_PNPM")" -gt 0 ]; then
        newer=1
        en="${en:+$en, }newer than $REQ_PNPM"; pt="${pt:+$pt, }mais recente que $REQ_PNPM"
    fi
    if [ -n "$en" ]; then ne=" ${DIM}($en)${RESET}"; np=" ${DIM}($pt)${RESET}"; fi
    if [ "$newer" -eq 1 ]; then warn "pnpm $v$ne" "pnpm $v$np"; else ok "pnpm $v$ne" "pnpm $v$np"; fi
}
