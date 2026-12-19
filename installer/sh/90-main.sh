# ══════════════════════════════════════════════════════════════════════════════
#  Main
# ══════════════════════════════════════════════════════════════════════════════
clear 2>/dev/null || true
banner

# 1 ── Git & curl/wget ─────────────────────────────────────────────────────────
section "Checking requirements" "Verificando requisitos"
ensure_cmd git
ensure_downloader
ok "$TOOLS_LINE" "$TOOLS_LINE"

# 2 ── Vencord repository ──────────────────────────────────────────────────────
case "$VENCORD_DIR" in "$HOME"/*) VENCORD_SHOW="~${VENCORD_DIR#"$HOME"}" ;; *) VENCORD_SHOW="$VENCORD_DIR" ;; esac
section "Vencord repository" "Repositório do Vencord"
if [ -d "$VENCORD_DIR/.git" ]; then
    if ask_yn "Vencord found at $VENCORD_SHOW. Update it?" "Vencord encontrado em $VENCORD_SHOW. Atualizar?" Y; then
        SPIN_DONE_EN="Vencord updated ($VENCORD_SHOW)" SPIN_DONE_PT="Vencord atualizado ($VENCORD_SHOW)" \
        spin_run "Updating Vencord..." "Atualizando o Vencord..." \
            git -C "$VENCORD_DIR" pull --ff-only \
            || die "Update failed. Resolve the issue above and try again." \
                   "Falha ao atualizar. Resolva o problema acima e tente novamente."
    else
        ok "Vencord at $VENCORD_SHOW ${DIM}(not updated)${RESET}" "Vencord em $VENCORD_SHOW ${DIM}(não atualizado)${RESET}"
    fi
elif [ -e "$VENCORD_DIR" ]; then
    die "$VENCORD_SHOW exists but is not a git repository." \
        "$VENCORD_SHOW existe, mas não é um repositório git."
else
    SPIN_DONE_EN="Vencord cloned to $VENCORD_SHOW" SPIN_DONE_PT="Vencord clonado em $VENCORD_SHOW" \
    spin_run "Cloning Vencord..." "Clonando o Vencord..." \
        git clone "$VENCORD_REPO" "$VENCORD_DIR" \
        || die "Clone failed." "Falha ao clonar."
fi
cd "$VENCORD_DIR" || die "Cannot enter $VENCORD_SHOW" "Não foi possível entrar em $VENCORD_SHOW"

# 3 ── Node & pnpm (versions from package.json) ────────────────────────────────
[ -f package.json ] || die "package.json not found." "package.json não encontrado."

REQ_NODE="$(sed -n '/"engines"/,/}/p' package.json | grep '"node"' | head -1 \
            | sed -E 's/.*"node"[^"]*"[^0-9]*([0-9]+).*/\1/')"
REQ_PNPM="$(grep '"packageManager"' package.json | head -1 \
            | sed -nE 's/.*"pnpm@([^"+]+).*/\1/p')"
REQ_NODE="${REQ_NODE:-22.0.0}"

section "Node.js & pnpm" "Node.js e pnpm" "Node ≥ $REQ_NODE · pnpm ${REQ_PNPM:-latest}"

# Node
use_local_node
CUR_NODE="$(node_version)"
if [ -n "$CUR_NODE" ] && [ "$(ver_cmp "$CUR_NODE" "$REQ_NODE")" -ge 0 ]; then
    ok "Node.js $(node -v)" "Node.js $(node -v)"
else
    install_node || exit 1
    CUR_NODE="$(node_version)"
    { [ -n "$CUR_NODE" ] && [ "$(ver_cmp "$CUR_NODE" "$REQ_NODE")" -ge 0 ]; } \
        || die "Node.js $REQ_NODE+ still not available. Open a new terminal and retry." \
               "Node.js $REQ_NODE+ ainda indisponível. Abra um novo terminal e tente novamente."
    ok "Node.js $(node -v) ${DIM}($(L "installed via" "instalado via") $CHOSEN)${RESET}" \
       "Node.js $(node -v) ${DIM}($(L "installed via" "instalado via") $CHOSEN)${RESET}"
fi

# pnpm (a newer version is fine; an older one or none triggers the installer prompt)
use_local_pnpm
PNPM_VER="$(pnpm_version)"
if [ -n "$PNPM_VER" ] && { [ -z "$REQ_PNPM" ] || [ "$(ver_cmp "$PNPM_VER" "$REQ_PNPM")" -ge 0 ]; }; then
    report_pnpm
else
    install_pnpm "$REQ_PNPM" || exit 1
    hash -r
    [ -n "$(pnpm_version)" ] \
        || die "pnpm not found after install. Open a new terminal and retry." \
               "pnpm não encontrado após a instalação. Abra um novo terminal e tente novamente."
    report_pnpm "$CHOSEN"
fi

# 4 ── Dependencies + plugin ───────────────────────────────────────────────────
section "Setting up" "Configurando"

SPIN_DONE_EN="Dependencies installed" SPIN_DONE_PT="Dependências instaladas" \
spin_run "Installing dependencies..." "Instalando dependências..." \
    pnpm install --frozen-lockfile \
    || die "Dependency installation failed." "Falha ao instalar as dependências."

download_plugin() {
    local dest="src/userplugins/$PLUGIN_NAME/index.ts"
    mkdir -p "src/userplugins/$PLUGIN_NAME" \
        && fetch_to "$PLUGIN_URL" "$dest" \
        && verify_sha256 "$dest" "$PLUGIN_SHA256"
}
SPIN_DONE_EN="VideoGuardBypasser plugin installed" SPIN_DONE_PT="Plugin VideoGuardBypasser instalado" \
spin_run "Downloading VideoGuardBypasser plugin..." "Baixando o plugin VideoGuardBypasser..." \
    download_plugin \
    || die "Plugin download or verification failed." "Falha ao baixar ou verificar o plugin."

# 5 ── Target ──────────────────────────────────────────────────────────────────
section "Build target" "Destino da build"
printf "    %s1)%s %s\n" "$CYAN" "$RESET" "$(L "Discord app" "App do Discord")"
printf "    %s2)%s %s\n" "$CYAN" "$RESET" "Vesktop"
printf "    %s3)%s %s\n" "$CYAN" "$RESET" "$(L "Web (browser)" "Web (navegador)")"
echo
printf "  %s?%s %s " "$YELLOW" "$RESET" "$(L "Choose [1/2/3]:" "Escolha [1/2/3]:")"
while true; do
    read_key || die "No terminal available for input." "Nenhum terminal disponível para entrada."
    case "$KEY" in 1|2|3) CHOICE="$KEY"; echo "$CHOICE"; break ;; esac
done
echo

show_docs_link() {
    echo
    info "To install your custom build, follow this guide:" \
         "Para instalar sua build personalizada, siga este guia:"
    printf "\n    %s%s%s\n" "$BOLD$BLUE" "$DOCS_URL" "$RESET"
    printf "    %s%s%s\n" "$DIM" "$(L "Built files: $VENCORD_DIR/dist" "Arquivos gerados: $VENCORD_DIR/dist")" "$RESET"
}

case "$CHOICE" in
    1)  # Discord app
        SPIN_DONE_EN="Vencord built" SPIN_DONE_PT="Vencord compilado" \
        spin_run "Building Vencord..." "Compilando o Vencord..." pnpm build \
            || die "Build failed." "Falha na build."

        info "Running the injector — follow the prompts below." \
             "Executando o injetor — siga as instruções abaixo."
        echo
        pnpm inject </dev/tty \
            || die "Injection failed." "Falha na injeção."
        echo
        FINAL_EN="Restart Discord to load the modification."
        FINAL_PT="Reinicie o Discord para carregar a modificação."
        ;;
    2)  # Vesktop
        SPIN_DONE_EN="Vencord built" SPIN_DONE_PT="Vencord compilado" \
        spin_run "Building Vencord..." "Compilando o Vencord..." pnpm build \
            || die "Build failed." "Falha na build."
        show_docs_link
        FINAL_EN="Follow the guide above to use your custom build in Vesktop."
        FINAL_PT="Siga o guia acima para usar sua build personalizada no Vesktop."
        ;;
    3)  # Web
        SPIN_DONE_EN="Vencord (web) built" SPIN_DONE_PT="Vencord (web) compilado" \
        spin_run "Building Vencord for Web..." "Compilando o Vencord para Web..." pnpm buildWeb \
            || die "Build failed." "Falha na build."
        show_docs_link
        FINAL_EN="Follow the guide above to load the extension in your browser."
        FINAL_PT="Siga o guia acima para carregar a extensão no seu navegador."
        ;;
esac

# 6 ── Done ────────────────────────────────────────────────────────────────────
printf "\n%s%s" "$BOLD" "$GREEN"
echo "  ╭──────────────────────────────────────────────╮"
DONE_MSG="$(L "All done! Installation complete." "Tudo pronto! Instalação concluída.")"
DONE_BYTES="$(printf '%s' "$DONE_MSG" | wc -c | tr -d ' ')"
DONE_CHARS="$(printf '%s' "$DONE_MSG" | wc -m | tr -d ' ')"
DONE_WIDTH=$((42 + DONE_BYTES - DONE_CHARS))
printf "  │  ✔ %-*s│\n" "$DONE_WIDTH" "$DONE_MSG"
echo "  ╰──────────────────────────────────────────────╯"
printf "%s\n" "$RESET"
info "$FINAL_EN" "$FINAL_PT"
if [ "$CHOICE" = "2" ] || [ "$CHOICE" = "3" ]; then
    info "If installing on Vesktop or Web, please take a look at:" \
         "Se estiver instalando no Vesktop ou na Web, consulte:"
    printf "    %s%s%s\n" "$BOLD$BLUE" "https://github.com/caiostoduto/VideoGuardBypasser/issues/1" "$RESET"
fi
echo
