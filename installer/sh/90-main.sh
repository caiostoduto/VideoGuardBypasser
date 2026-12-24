# ══════════════════════════════════════════════════════════════════════════════
#  Main
# ══════════════════════════════════════════════════════════════════════════════
if [ "$SHOW_HELP" -eq 1 ]; then
    show_help
    exit 0
fi
if [ -n "$MISSING_VALUE" ]; then
    die "Option $MISSING_VALUE requires a value." \
        "A opção $MISSING_VALUE requer um valor." \
        "Run with --help to see the available options." \
        "Execute com --help para ver as opções disponíveis."
fi

clear 2>/dev/null || true
banner

# 1 ── Git & curl/wget ─────────────────────────────────────────────────────────
section "1/5" "Checking requirements" "Verificando requisitos"
ensure_cmd git
ensure_downloader
ok "$TOOLS_LINE" "$TOOLS_LINE"

# 2 ── Vencord repository ──────────────────────────────────────────────────────
case "$VENCORD_DIR" in "$HOME"/*) VENCORD_SHOW="~${VENCORD_DIR#"$HOME"}" ;; *) VENCORD_SHOW="$VENCORD_DIR" ;; esac
section "2/5" "Vencord repository" "Repositório do Vencord" "$VENCORD_SHOW"
if [ -d "$VENCORD_DIR/.git" ]; then
    if ask_yn "Vencord found at $VENCORD_SHOW. Update it?" "Vencord encontrado em $VENCORD_SHOW. Atualizar?" Y; then
        SPIN_DONE_EN="Vencord at $VENCORD_SHOW ${DIM}(updated)${RESET}" SPIN_DONE_PT="Vencord em $VENCORD_SHOW ${DIM}(atualizado)${RESET}" \
        spin_run "Updating Vencord..." "Atualizando o Vencord..." \
            git -C "$VENCORD_DIR" pull --ff-only \
            || die "Could not update Vencord at $VENCORD_SHOW (git pull --ff-only)." \
                   "Não foi possível atualizar o Vencord em $VENCORD_SHOW (git pull --ff-only)." \
                   "Check your internet connection to github.com, or check for local changes / diverged commits in $VENCORD_SHOW (you can also clean/remove it or pass --vencord-dir)." \
                   "Verifique sua conexão com github.com ou se há alterações locais / commits divergentes em $VENCORD_SHOW (você também pode limpar/remover a pasta ou usar --vencord-dir)."
    else
        ok "Vencord at $VENCORD_SHOW ${DIM}(not updated)${RESET}" "Vencord em $VENCORD_SHOW ${DIM}(não atualizado)${RESET}"
    fi
elif [ -e "$VENCORD_DIR" ]; then
    die "$VENCORD_SHOW already exists, but it is not a Git repository." \
        "$VENCORD_SHOW já existe, mas não é um repositório Git." \
        "Move or delete $VENCORD_SHOW, or re-run with --vencord-dir <other-path>." \
        "Mova ou apague $VENCORD_SHOW, ou execute novamente com --vencord-dir <outro-caminho>."
else
    SPIN_DONE_EN="Vencord cloned to $VENCORD_SHOW" SPIN_DONE_PT="Vencord clonado em $VENCORD_SHOW" \
    spin_run "Cloning Vencord..." "Clonando o Vencord..." \
        git clone "$VENCORD_REPO" "$VENCORD_DIR" \
        || die "Failed to clone Vencord from $VENCORD_REPO." \
               "Falha ao clonar o Vencord de $VENCORD_REPO." \
               "Check your internet connection and verify that Git can access github.com." \
               "Verifique sua conexão com a internet e se o Git consegue acessar github.com."
fi
cd "$VENCORD_DIR" \
    || die "Cannot access directory $VENCORD_SHOW." \
           "Não foi possível acessar o diretório $VENCORD_SHOW." \
           "Check folder permissions and try again." \
           "Verifique as permissões da pasta e tente novamente."

# 3 ── Node & pnpm (versions from package.json) ────────────────────────────────
[ -f package.json ] \
    || die "package.json was not found inside $VENCORD_SHOW." \
           "package.json não foi encontrado em $VENCORD_SHOW." \
           "The Vencord folder looks incomplete or corrupted. Delete it and run this installer again." \
           "A pasta do Vencord parece incompleta ou corrompida. Apague-a e execute este instalador novamente."

REQ_NODE="$(sed -n '/"engines"/,/}/p' package.json | grep '"node"' | head -1 \
            | sed -E 's/.*"node"[^"]*"[^0-9]*([0-9]+).*/\1/')"
REQ_PNPM="$(grep '"packageManager"' package.json | head -1 \
            | sed -nE 's/.*"pnpm@([^"+]+).*/\1/p')"
REQ_NODE="${REQ_NODE:-22.0.0}"

section "3/5" "Node.js & pnpm" "Node.js e pnpm" "Node ≥ $REQ_NODE · pnpm ${REQ_PNPM:-latest}"

# Node
use_local_node
CUR_NODE="$(node_version)"
if [ -n "$CUR_NODE" ] && [ "$(ver_cmp "$CUR_NODE" "$REQ_NODE")" -ge 0 ]; then
    ok "Node.js $(node -v)" "Node.js $(node -v)"
else
    install_node || exit 1
    CUR_NODE="$(node_version)"
    { [ -n "$CUR_NODE" ] && [ "$(ver_cmp "$CUR_NODE" "$REQ_NODE")" -ge 0 ]; } \
        || die "Node.js $REQ_NODE+ is still not available after installation." \
               "Node.js $REQ_NODE+ ainda não está disponível após a instalação." \
               "Open a new terminal window and run this installer again." \
               "Abra uma nova janela do terminal e execute este instalador novamente."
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
        || die "pnpm was not found after installation." \
               "pnpm não foi encontrado após a instalação." \
               "Open a new terminal window and run this installer again." \
               "Abra uma nova janela do terminal e execute este instalador novamente."
    report_pnpm "$CHOSEN"
fi

# 4 ── Dependencies + plugin ───────────────────────────────────────────────────
section "4/5" "Setting up" "Configurando"

SPIN_DONE_EN="Dependencies installed" SPIN_DONE_PT="Dependências instaladas" \
spin_run "Installing Vencord dependencies..." "Instalando dependências do Vencord..." \
    pnpm install --frozen-lockfile \
    || die "Failed to install Vencord's npm dependencies (pnpm install --frozen-lockfile)." \
           "Falha ao instalar as dependências do Vencord (pnpm install --frozen-lockfile)." \
           "Check your internet connection and the output above. If Vencord's lockfile changed, try updating Vencord first." \
           "Verifique sua conexão com a internet e a saída acima. Se o lockfile do Vencord mudou, tente atualizar o Vencord primeiro."

download_plugin() {
    local dest="src/userplugins/$PLUGIN_NAME/index.ts"
    local tmp="$dest.download"
    # Only a verified file may reach $dest, where any later Vencord build would compile it
    mkdir -p "src/userplugins/$PLUGIN_NAME" \
        && fetch_to "$PLUGIN_URL" "$tmp" \
        && verify_sha256 "$tmp" "$PLUGIN_SHA256" \
        && mv -f "$tmp" "$dest" \
        && return 0
    rm -f "$tmp"
    return 1
}
SPIN_DONE_EN="VideoGuardBypasser plugin installed" SPIN_DONE_PT="Plugin VideoGuardBypasser instalado" \
spin_run "Downloading & verifying VideoGuardBypasser plugin..." "Baixando e verificando o plugin VideoGuardBypasser..." \
    download_plugin \
    || die "Failed to download or verify the VideoGuardBypasser plugin." \
           "Falha ao baixar ou verificar a integridade do plugin VideoGuardBypasser." \
           "Verify your internet connection to GitHub Releases. If a SHA-256 mismatch occurred, re-run the latest installer from ${BLUE}${REPO_URL}/releases/latest${RESET}." \
           "Verifique sua conexão com o GitHub Releases. Se houve erro de SHA-256, execute novamente o instalador mais recente em ${BLUE}${REPO_URL}/releases/latest${RESET}."

# 5 ── Target ──────────────────────────────────────────────────────────────────
section "5/5" "Build target" "Destino da build"
printf "    %s1)%s %s\n" "$CYAN" "$RESET" "$(L "Discord app" "App do Discord")"
printf "    %s2)%s %s\n" "$CYAN" "$RESET" "Vesktop"
printf "    %s3)%s %s\n" "$CYAN" "$RESET" "$(L "Web (browser)" "Web (navegador)")"
echo
printf "  %s?%s %s " "$YELLOW" "$RESET" "$(L "Choose [1/2/3]:" "Escolha [1/2/3]:")"
while true; do
    read_key \
        || die "No interactive terminal available for input." \
               "Nenhum terminal interativo disponível para leitura." \
               "Run this installer directly from an interactive terminal session." \
               "Execute este instalador diretamente em uma sessão interativa do terminal."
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
            || die "Vencord build failed (pnpm build)." \
                   "Falha ao compilar o Vencord (pnpm build)." \
                   "Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it." \
                   "Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro."

        case "$(uname -s)" in
            Darwin) INJECTOR_NAME="VencordInstallerCli-darwin" ;;
            Linux)  INJECTOR_NAME="VencordInstallerCli-linux" ;;
            *)      INJECTOR_NAME="" ;;
        esac

        if [ -n "$INJECTOR_NAME" ]; then
            INJECTOR_BIN="$VENCORD_DIR/dist/Installer/$INJECTOR_NAME"
            prepare_injector() {
                mkdir -p "$VENCORD_DIR/dist/Installer" \
                    && fetch_to "$VENCORD_INSTALLER_BASE/$INJECTOR_NAME" "$INJECTOR_BIN" \
                    && chmod +x "$INJECTOR_BIN"
            }
            SPIN_DONE_EN="Vencord injector ready" SPIN_DONE_PT="Injetor do Vencord pronto" \
            spin_run "Downloading Vencord injector..." "Baixando o injetor do Vencord..." \
                prepare_injector \
                || die "Failed to download the Vencord injector ($INJECTOR_NAME)." \
                       "Falha ao baixar o injetor do Vencord ($INJECTOR_NAME)." \
                       "Check your internet connection or run 'pnpm inject' manually inside $VENCORD_SHOW." \
                       "Verifique sua conexão com a internet ou execute 'pnpm inject' manualmente dentro de $VENCORD_SHOW."

            info "Select your Discord installation below:" \
                 "Selecione sua instalação do Discord abaixo:"
            echo
            VENCORD_USER_DATA_DIR="$VENCORD_DIR" VENCORD_DEV_INSTALL=1 "$INJECTOR_BIN" --install </dev/tty \
                || die "Vencord injection failed." \
                       "Falha ao injetar o Vencord no Discord." \
                       "Make sure Discord Desktop is installed and fully closed, then re-run 'pnpm inject' inside $VENCORD_SHOW." \
                       "Verifique se o Discord Desktop está instalado e fechado, e execute novamente 'pnpm inject' dentro de $VENCORD_SHOW."
        else
            info "Select your Discord installation below:" \
                 "Selecione sua instalação do Discord abaixo:"
            echo
            node scripts/runInstaller.mjs -- --install </dev/tty \
                || die "Vencord injection failed." \
                       "Falha ao injetar o Vencord no Discord." \
                       "Make sure Discord Desktop is installed and fully closed, then re-run 'pnpm inject' inside $VENCORD_SHOW." \
                       "Verifique se o Discord Desktop está instalado e fechado, e execute novamente 'pnpm inject' dentro de $VENCORD_SHOW."
        fi
        echo
        FINAL_EN="Restart Discord to load VideoGuardBypasser."
        FINAL_PT="Reinicie o Discord para carregar o VideoGuardBypasser."
        ;;
    2)  # Vesktop
        SPIN_DONE_EN="Vencord built" SPIN_DONE_PT="Vencord compilado" \
        spin_run "Building Vencord..." "Compilando o Vencord..." pnpm build \
            || die "Vencord build failed (pnpm build)." \
                   "Falha ao compilar o Vencord (pnpm build)." \
                   "Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it." \
                   "Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro."
        show_docs_link
        FINAL_EN="Follow the guide above to use your custom build in Vesktop."
        FINAL_PT="Siga o guia acima para usar sua build personalizada no Vesktop."
        ;;
    3)  # Web
        SPIN_DONE_EN="Vencord (web) built" SPIN_DONE_PT="Vencord (web) compilado" \
        spin_run "Building Vencord for Web..." "Compilando o Vencord para Web..." pnpm buildWeb \
            || die "Vencord web build failed (pnpm buildWeb)." \
                   "Falha ao compilar o Vencord para Web (pnpm buildWeb)." \
                   "Review the compiler output above. If VideoGuardBypasser failed to compile against a new Vencord update, please report it." \
                   "Verifique a saída do compilador acima. Se o VideoGuardBypasser falhou após uma atualização do Vencord, reporte o erro."
        show_docs_link
        FINAL_EN="Follow the guide above to load the extension in your browser."
        FINAL_PT="Siga o guia acima para carregar a extensão no seu navegador."
        ;;
esac

# 6 ── Done ────────────────────────────────────────────────────────────────────
echo
printf "  %s✦ %s%s\n" "$BOLD$GREEN" "$(L "All done! Installation complete." "Tudo pronto! Instalação concluída.")" "$RESET"
printf "    %s%s%s\n\n" "$DIM" "$REPO_URL" "$RESET"
info "$FINAL_EN" "$FINAL_PT"
if [ "$CHOICE" = "2" ] || [ "$CHOICE" = "3" ]; then
    info "If installing on Vesktop or Web, please take a look at:" \
         "Se estiver instalando no Vesktop ou na Web, consulte:"
    printf "    %s%s%s\n" "$BOLD$BLUE" "$REPO_URL/issues/1" "$RESET"
fi
echo
