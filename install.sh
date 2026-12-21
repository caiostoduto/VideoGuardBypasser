#!/usr/bin/env bash

# Deprecated stub kept so old raw.githubusercontent.com links show a helpful message
# instead of failing with a 404.
# Author / Autor: Caio Stoduto
# Repository / Repositório: https://github.com/caiostoduto/VideoGuardBypasser

AUTHOR="Caio Stoduto"
REPO_URL="https://github.com/caiostoduto/VideoGuardBypasser"
NEW_CMD="curl -fsSL $REPO_URL/releases/latest/download/install.sh | bash"

if [ -t 2 ] || [ -n "${FORCE_COLOR:-}" ]; then
    BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    YELLOW=$'\033[33m'; BLUE=$'\033[34m'; MAGENTA=$'\033[35m'; CYAN=$'\033[36m'
else
    BOLD=""; DIM=""; RESET=""; YELLOW=""; BLUE=""; MAGENTA=""; CYAN=""
fi

case "${LC_ALL:-${LANG:-}}" in
    pt*|PT*)
        SUBTITLE="Instalador descontinuado  ·  por $AUTHOR"
        MSG_1="Este instalador em main/install.sh foi descontinuado."
        MSG_2="Os instaladores agora são publicados via GitHub Releases. Execute o novo comando:"
        ;;
    *)
        SUBTITLE="Deprecated installer  ·  by $AUTHOR"
        MSG_1="This installer at main/install.sh is deprecated."
        MSG_2="Installers are now published via GitHub Releases. Run the new command instead:"
        ;;
esac

{
    printf '\n'
    printf '         %s✦%s\n' "$BOLD$CYAN" "$RESET"
    printf '       %s·   ·%s   %s✧%s    %sVencord  ×  VideoGuardBypasser%s\n' "$DIM" "$RESET" "$MAGENTA" "$RESET" "$BOLD$CYAN" "$RESET"
    printf '      %s✦%s  %s·%s  %s✦%s       %s%s%s\n' "$BOLD$MAGENTA" "$RESET" "$DIM" "$RESET" "$BOLD$CYAN" "$RESET" "$DIM" "$SUBTITLE" "$RESET"
    printf '         %s·   ·%s      %s%s%s\n' "$DIM" "$RESET" "$BLUE" "$REPO_URL" "$RESET"
    printf '       %s✧%s   %s˚%s\n\n' "$YELLOW" "$RESET" "$DIM" "$RESET"
    printf '  %s!%s %s%s%s\n' "$YELLOW" "$RESET" "$BOLD" "$MSG_1" "$RESET"
    printf '    %s%s%s\n\n' "$DIM" "$MSG_2" "$RESET"
    printf '    %s%s%s\n\n' "$CYAN" "$NEW_CMD" "$RESET"
} >&2

exit 1
